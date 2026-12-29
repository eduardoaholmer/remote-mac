import Darwin
import Foundation

package struct TerminalSize: Equatable, Sendable {
    package let columns: Int
    package let rows: Int
}

package enum ShellEvent: Sendable {
    /// Depois de cada um, nada mais é lido até `resume()`. É o que segura um comando que imprime demais.
    case output(Data)
    case exited
}

package protocol ShellProcess: AnyObject, Sendable {
    func write(_ data: Data)
    func resize(_ size: TerminalSize)
    /// Pede que um programa de tela cheia se redesenhe.
    func redraw()
    func resume()
    func terminate()
}

@MainActor
package protocol ShellLaunching {
    func launch(_ size: TerminalSize, onEvent: @escaping @MainActor (ShellEvent) -> Void) -> (any ShellProcess)?
}

/// Abre o shell da conta num pseudoterminal, como faz o app Terminal.
package struct LoginShell: ShellLaunching {
    /// O programa que abre o shell e dá nome aos pedidos de acesso às pastas.
    private let helper: URL

    package init(helper: URL) { self.helper = helper }

    package func launch(
        _ size: TerminalSize, onEvent: @escaping @MainActor (ShellEvent) -> Void
    ) -> (any ShellProcess)? {
        PseudoTerminal(helper: helper, shell: Self.path, environment: Self.environment, size: size, onEvent: onEvent)
    }

    private static var path: String {
        guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell else { return "/bin/zsh" }
        let path = String(cString: shell)
        return FileManager.default.isExecutableFile(atPath: path) ? path : "/bin/zsh"
    }

    /// Só o que uma sessão nova teria. As variáveis do agente não passam para o shell.
    private static var environment: [String: String] {
        let own = ProcessInfo.processInfo.environment
        var result = [
            "HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TERM": "xterm-256color", "COLORTERM": "truecolor",
            "TERM_PROGRAM": "RemoteMac", "LANG": language,
        ]
        for name in ["TMPDIR", "SSH_AUTH_SOCK"] { result[name] = own[name] }
        return result
    }

    private static var language: String {
        let locale = Locale.current
        let name = "\(locale.language.languageCode?.identifier ?? "en")_\(locale.region?.identifier ?? "US").UTF-8"
        return FileManager.default.fileExists(atPath: "/usr/share/locale/\(name)") ? name : "en_US.UTF-8"
    }
}

/// Leitura, escrita e término correm numa fila própria. Os eventos chegam na principal.
final class PseudoTerminal: ShellProcess, @unchecked Sendable {
    private static let maxChunk = 64 * 1024
    private static let maxPendingInput = 1024 * 1024
    /// O sistema entrega cerca de 1 KB por vez. Espera um pouco pelo resto, sem atraso perceptível.
    private static let gatherLimit = Duration.milliseconds(10)
    private static let gatherPause: Int32 = 1

    private let queue = DispatchQueue(label: "app.remotemac.terminal")
    private let onEvent: @MainActor (ShellEvent) -> Void
    /// O programa auxiliar, que termina junto com o shell.
    private let pid: pid_t
    private let descriptor: Int32
    private let reader: any DispatchSourceRead
    private let watcher: any DispatchSourceProcess
    private var size: TerminalSize
    private var pendingInput = Data()
    private var isWriting = false
    private var isReading = true
    private var isTerminating = false
    private var hasExited = false

    init?(
        helper: URL, shell: String, environment: [String: String], size: TerminalSize,
        onEvent: @escaping @MainActor (ShellEvent) -> Void
    ) {
        guard let (pid, descriptor) = Self.spawn(helper, shell, environment, size) else { return nil }
        self.pid = pid
        self.descriptor = descriptor
        self.size = size
        self.onEvent = onEvent
        reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        watcher = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        // As fontes seguram o objeto até o shell terminar: ninguém mais recolheria o processo.
        reader.setEventHandler { self.gatherOutput() }
        reader.setCancelHandler { close(descriptor) }
        watcher.setEventHandler { self.reap() }
        reader.activate()
        watcher.activate()
        // Se ele terminou antes de o vigia existir, o aviso não viria.
        queue.async { self.reap() }
    }

    func write(_ data: Data) {
        queue.async { [self] in
            guard !hasExited, pendingInput.count + data.count <= Self.maxPendingInput else { return }
            pendingInput.append(data)
            if !isWriting { flushInput() }
        }
    }

    func resize(_ size: TerminalSize) {
        queue.async { [self] in
            guard !hasExited, size != self.size else { return }
            self.size = size
            Self.apply(size, to: descriptor)
        }
    }

    func redraw() {
        queue.async { [self] in
            // No próprio shell não é preciso, e ele repetiria o prompt.
            guard !hasExited, command != nil else { return }
            // Muitos programas só se redesenham se o tamanho mudar de fato.
            Self.apply(TerminalSize(columns: size.columns, rows: size.rows - 1), to: descriptor)
            queue.asyncAfter(deadline: .now() + .milliseconds(80)) { [self] in
                if !hasExited { Self.apply(size, to: descriptor) }
            }
        }
    }

    func resume() {
        queue.async { self.continueReading() }
    }

    /// Avisa o shell e o comando em andamento, como ao fechar uma janela. Quem ignorar é forçado.
    func terminate() {
        queue.async { [self] in
            guard !hasExited, !isTerminating else { return }
            isTerminating = true
            let command = command, shell = shell
            if let command { killpg(command, SIGHUP) }
            if let shell { killpg(shell, SIGHUP) }
            // Com saída por ler, o sistema não deixa o processo terminar.
            continueReading()
            queue.asyncAfter(deadline: .now() + 2) { [self] in
                // O comando pode sobreviver ao shell.
                if let command { killpg(command, SIGKILL) }
                guard !hasExited else { return }
                if let shell = self.shell ?? shell { killpg(shell, SIGKILL) }
                kill(pid, SIGKILL)
            }
        }
    }

    // MARK: Na fila própria

    /// O shell, que é o dono do terminal. nil enquanto ele não abre.
    private var shell: pid_t? {
        let leader = tcgetsid(descriptor)
        return leader > 0 ? leader : nil
    }

    /// O que está rodando no shell, se houver.
    private var command: pid_t? {
        let foreground = tcgetpgrp(descriptor)
        return foreground > 0 && foreground != shell ? foreground : nil
    }

    private func gatherOutput() {
        guard !hasExited, isReading else { return }
        isReading = false
        reader.suspend()
        let (data, isClosed) = readAvailable(gathering: true)
        if !data.isEmpty, !isTerminating { return emit(.output(data)) }
        // Se todos os programas largaram o terminal, o vigia do processo dá o desfecho.
        if !isClosed { continueReading() }
    }

    private func continueReading() {
        guard !hasExited, !isReading else { return }
        isReading = true
        reader.resume()
    }

    private func readAvailable(gathering: Bool) -> (data: Data, isClosed: Bool) {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        let start = ContinuousClock.now
        while data.count < Self.maxChunk {
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            if count < 0, errno == EAGAIN, gathering, !data.isEmpty, ContinuousClock.now - start < Self.gatherLimit {
                var state = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
                if poll(&state, 1, Self.gatherPause) > 0 { continue }
                return (data, false)
            }
            guard count > 0 else { return (data, count == 0 || errno != EAGAIN) }
            data.append(contentsOf: buffer[0..<count])
        }
        return (data, false)
    }

    private func flushInput() {
        isWriting = false
        while !hasExited, !pendingInput.isEmpty {
            let count = pendingInput.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
            if count > 0 {
                pendingInput = Data(pendingInput.dropFirst(count))
            } else if count < 0, errno == EINTR {
                continue
            } else if count < 0, errno == EAGAIN {
                // O programa ainda não leu o que já chegou.
                isWriting = true
                queue.asyncAfter(deadline: .now() + .milliseconds(10)) { self.flushInput() }
                return
            } else {
                pendingInput = Data()
            }
        }
    }

    private func reap() {
        var status: Int32 = 0
        guard !hasExited, waitpid(pid, &status, WNOHANG) == pid else { return }
        let rest = readAvailable(gathering: false).data
        hasExited = true
        watcher.cancel()
        reader.cancel()
        // Uma fonte suspensa não executa o cancelamento.
        if !isReading { reader.resume() }
        if !rest.isEmpty, !isTerminating { emit(.output(rest)) }
        emit(.exited)
    }

    private func emit(_ event: ShellEvent) {
        DispatchQueue.main.async { [onEvent] in MainActor.assumeIsolated { onEvent(event) } }
    }

    // MARK: Abertura

    private static func apply(_ size: TerminalSize, to descriptor: Int32) {
        var value = winsize(ws_row: UInt16(size.rows), ws_col: UInt16(size.columns), ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(descriptor, TIOCSWINSZ, &value)
    }

    private static func spawn(
        _ helper: URL, _ shell: String, _ environment: [String: String], _ size: TerminalSize
    ) -> (pid_t, Int32)? {
        let main = posix_openpt(O_RDWR | O_NOCTTY)
        guard main >= 0 else { return nil }
        _ = fcntl(main, F_SETFD, FD_CLOEXEC)
        guard grantpt(main) == 0, unlockpt(main) == 0, let name = ptsname(main) else {
            close(main)
            return nil
        }
        let device = String(cString: name)
        // O tamanho só vale com o outro lado aberto.
        let other = open(device, O_RDWR | O_NOCTTY | O_CLOEXEC)
        apply(size, to: main)

        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        for target in Int32(0)...2 { posix_spawn_file_actions_addopen(&actions, target, "/dev/null", O_RDWR, 0) }

        var attributes: posix_spawnattr_t?
        posix_spawnattr_init(&attributes)
        defer { posix_spawnattr_destroy(&attributes) }
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))

        var pid: pid_t = 0
        let arguments = [helper.lastPathComponent, device, shell]
        let started = disclaim(&attributes) && withCStrings(arguments) { arguments in
            withCStrings(environment.map { "\($0)=\($1)" }) { environment in
                posix_spawn(&pid, helper.path, &actions, &attributes, arguments, environment) == 0
            }
        }
        guard started else {
            close(other)
            close(main)
            return nil
        }
        _ = fcntl(main, F_SETFL, O_NONBLOCK)
        // Segura o outro lado até o shell abrir o dele, ou o tamanho se perderia.
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { close(other) }
        return (pid, main)
    }

    /// Sem isto, todo comando herdaria a Acessibilidade e a Gravação de Tela do Remote Mac.
    /// A função não é documentada pela Apple. Se um dia sumir, o terminal não abre.
    private static func disclaim(_ attributes: inout posix_spawnattr_t?) -> Bool {
        typealias SetDisclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
        let anyImage = UnsafeMutableRawPointer(bitPattern: -2)
        guard let symbol = dlsym(anyImage, "responsibility_spawnattrs_setdisclaim") else { return false }
        return unsafeBitCast(symbol, to: SetDisclaim.self)(&attributes, 1) == 0
    }

    private static func withCStrings(
        _ values: [String], _ body: ([UnsafeMutablePointer<CChar>?]) -> Bool
    ) -> Bool {
        let copies = values.map { $0.withCString { strdup($0) } }
        defer { copies.forEach { free($0) } }
        return body(copies + [nil])
    }
}
