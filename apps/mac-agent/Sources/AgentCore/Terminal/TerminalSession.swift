import Foundation

package enum TerminalEnd: String, Codable, Sendable {
    /// O próprio shell terminou, por exemplo com `exit`.
    case exited
    /// Encerrado pelo iPhone ou pelo menu do Mac.
    case closed
    case idle
    /// Aberto em outra conexão do mesmo aparelho. O shell continua.
    case moved
}

enum TerminalEvent {
    case opened(isResumed: Bool, history: Data)
    case output(Data)
    case ended(TerminalEnd)
}

/// Um shell e o que ele mostrou por último. Pertence ao aparelho, não à conexão: se o iPhone cair,
/// o comando em andamento continua, e quem voltar recebe o histórico.
@MainActor
final class TerminalSession {
    /// Sem ninguém digitar ou abrir a aba por este tempo, o shell é encerrado.
    static let idleLimit: TimeInterval = 30 * 60
    static let historyLimit = 128 * 1024
    /// Quanto pode estar a caminho do iPhone. Mais que isso, numa rede ruim, o Ctrl+C pareceria não funcionar.
    static let window = 128 * 1024

    private var process: (any ShellProcess)?
    private var viewer: (id: UUID, onEvent: (TerminalEvent) -> Void)?
    private var history = Data()
    private var unconfirmed = 0
    private var isHolding = false
    private var hasEnded = false
    private(set) var lastUsed: Date
    private let onEnd: (TerminalEnd) -> Void

    init?(_ size: TerminalSize, launcher: any ShellLaunching, now: Date, onEnd: @escaping (TerminalEnd) -> Void) {
        lastUsed = now
        self.onEnd = onEnd
        guard let process = launcher.launch(size, onEvent: { [weak self] in self?.receive($0) }) else { return nil }
        self.process = process
    }

    func attach(_ id: UUID, isResumed: Bool, size: TerminalSize, now: Date, onEvent: @escaping (TerminalEvent) -> Void) {
        if let viewer, viewer.id != id { viewer.onEvent(.ended(.moved)) }
        lastUsed = now
        viewer = (id, onEvent)
        unconfirmed = history.count
        onEvent(.opened(isResumed: isResumed, history: history))
        guard isResumed else { return }
        process?.resize(size)
        process?.redraw()
    }

    /// O shell continua, sem ninguém olhando.
    func detach(_ id: UUID) {
        guard viewer?.id == id else { return }
        viewer = nil
        unconfirmed = 0
        release()
    }

    func isViewed(by id: UUID) -> Bool { viewer?.id == id }

    func write(_ text: String, now: Date) {
        lastUsed = now
        process?.write(Data(text.utf8))
    }

    func resize(_ size: TerminalSize) { process?.resize(size) }

    /// O iPhone já mostrou estes bytes.
    func confirm(_ count: Int, from id: UUID) {
        guard viewer?.id == id else { return }
        unconfirmed = max(0, unconfirmed - count)
        if unconfirmed < Self.window { release() }
    }

    func end(_ reason: TerminalEnd) {
        guard !hasEnded else { return }
        hasEnded = true
        process?.terminate()
        process = nil
        viewer?.onEvent(.ended(reason))
        viewer = nil
        history = Data()
        onEnd(reason)
    }

    private func receive(_ event: ShellEvent) {
        guard !hasEnded else { return }
        switch event {
        case .exited: end(.exited)
        case .output(let data):
            remember(data)
            isHolding = true
            if let viewer {
                unconfirmed += data.count
                viewer.onEvent(.output(data))
            }
            if unconfirmed < Self.window { release() }
        }
    }

    private func release() {
        guard isHolding else { return }
        isHolding = false
        process?.resume()
    }

    private func remember(_ data: Data) {
        history.append(data)
        guard history.count > Self.historyLimit * 2 else { return }
        let recent = history.suffix(Self.historyLimit)
        // Começa numa linha inteira, para não cortar uma cor ou um acento ao meio.
        let start = recent.firstIndex(of: 10).map { $0 + 1 } ?? recent.startIndex
        history = Data(recent[start...])
    }
}
