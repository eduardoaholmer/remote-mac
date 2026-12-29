import Foundation
import Testing
@testable import AgentCore

@MainActor
struct TerminalTests {
    private let size = ["columns": 54, "rows": 30]

    private func user() -> (f: Fixture, client: Client, device: PairedDevice, authenticator: FakeAuthenticator) {
        let f = Fixture()
        let (client, device, authenticator) = f.unlockedClient()
        f.agent.setCapability(.terminal, enabled: true, for: device.id)
        client.received.removeAll()
        return (f, client, device, authenticator)
    }

    private func output(_ text: String) -> ShellEvent { .output(Data(text.utf8)) }

    @Test func isOffUntilTheOwnerTurnsItOn() {
        let f = Fixture()
        let client = f.unlockedClient().client
        client.send("terminal.open", size)
        #expect(client.received == [.error(.permissionDenied)])
        #expect(f.shell.processes.isEmpty)
    }

    @Test func requiresFaceID() {
        let f = Fixture()
        let (client, device) = f.pairedClient()
        f.agent.setCapability(.terminal, enabled: true, for: device.id)
        client.send("terminal.open", size)
        #expect(client.received.last == .error(.controlLocked))
        #expect(f.shell.processes.isEmpty)
    }

    @Test func worksWithoutAccessibility() {
        let (f, client, _, _) = user()
        f.mouse.isTrusted = false
        client.send("terminal.open", size)
        client.send("terminal.input", ["text": "ls\r"])
        client.send("terminal.resize", ["columns": 100, "rows": 14])
        f.shell.emit[0](output("a.txt"))
        #expect(f.shell.processes[0].actions == ["ls\r", "100x14", "continuar"])
        #expect(client.received == [.terminalOpened(isResumed: false, historyBytes: 0), .terminalOutput(Data("a.txt".utf8))])
    }

    @Test func typingWithoutOpeningDoesNothing() {
        let (f, client, _, _) = user()
        client.send("terminal.input", ["text": "ls\r"])
        #expect(f.shell.processes.isEmpty)
    }

    @Test func reportsAFailedStart() {
        let (f, client, device, _) = user()
        f.shell.isAvailable = false
        client.send("terminal.open", size)
        #expect(client.received == [.error(.terminalUnavailable)])
        #expect(!f.agent.terminalDeviceIDs.contains(device.id))
    }

    @Test func survivesADropAndReplaysWhatWasMissed() {
        let (f, client, device, _) = user()
        let grant = f.agent.isAllowed(.terminal, for: device.id) ? client.session.isUnlocked : false
        #expect(grant)
        client.send("terminal.open", size)
        f.shell.emit[0](output("antes "))
        f.agent.remove(client.session)
        f.shell.emit[0](output("durante"))
        #expect(f.shell.processes[0].actions == ["continuar", "continuar"])

        let back = f.connect()
        back.authenticate(device)
        back.send("terminal.open", size)
        #expect(back.received.last == .error(.controlLocked))
        #expect(!back.received.contains(.terminalOutput(Data("antes durante".utf8))))
    }

    @Test func resumesAfterUnlockingAgain() {
        let (f, client, device, authenticator) = user()
        client.send("terminal.open", size)
        f.shell.emit[0](output("antes "))
        f.agent.lock(device.id)
        f.shell.emit[0](output("durante"))
        client.send("terminal.input", ["text": "x"])
        #expect(!client.received.contains(.terminalOutput(Data("durante".utf8))))

        client.unlock(authenticator)
        client.received.removeAll()
        client.send("terminal.open", ["columns": 80, "rows": 20])
        #expect(client.received == [
            .terminalOpened(isResumed: true, historyBytes: 13), .terminalOutput(Data("antes durante".utf8)),
        ])
        #expect(f.shell.processes.count == 1)
        #expect(f.shell.processes[0].actions == ["continuar", "continuar", "80x20", "redesenhar"])
    }

    @Test(arguments: ["permissão", "remoção", "menu", "iPhone", "inatividade"])
    func endsTheShell(_ reason: String) {
        let (f, client, device, _) = user()
        client.send("terminal.open", size)
        switch reason {
        case "permissão": f.agent.setCapability(.terminal, enabled: false, for: device.id)
        case "remoção": f.agent.revoke(device.id)
        case "menu": f.agent.endTerminal(of: device.id)
        case "iPhone": client.send("terminal.close")
        default:
            f.agent.remove(client.session)
            f.clock.advance(TerminalSession.idleLimit - 1)
            f.agent.tick()
            #expect(f.shell.processes[0].actions.isEmpty)
            f.clock.advance(1)
            f.agent.tick()
        }
        #expect(f.shell.processes[0].actions == ["encerrar"])
        #expect(f.agent.terminalDeviceIDs.isEmpty)
        client.received.removeAll()
        f.shell.emit[0](output("tarde demais"))
        #expect(client.received.isEmpty)
    }

    @Test func aFinishedShellGivesWayToANewOne() {
        let (f, client, _, _) = user()
        client.send("terminal.open", size)
        f.shell.emit[0](.exited)
        #expect(client.received.last == .terminalEnded(.exited))
        client.send("terminal.open", size)
        #expect(client.received.last == .terminalOpened(isResumed: false, historyBytes: 0))
        #expect(f.shell.processes.count == 2)
    }

    @Test func holdsACommandThatPrintsTooMuch() {
        let (f, client, _, _) = user()
        client.send("terminal.open", size)
        f.shell.emit[0](.output(Data(count: TerminalSession.window)))
        #expect(f.shell.processes[0].actions.isEmpty)
        client.send("terminal.shown", ["bytes": 1])
        #expect(f.shell.processes[0].actions == ["continuar"])
    }

    @Test func leavingReleasesAHeldCommand() {
        let (f, client, _, _) = user()
        client.send("terminal.open", size)
        f.shell.emit[0](.output(Data(count: TerminalSession.window)))
        client.send("terminal.leave")
        #expect(f.shell.processes[0].actions == ["continuar"])
    }

    @Test func historyIsLimitedAndStartsOnAWholeLine() {
        let (f, client, _, _) = user()
        client.send("terminal.open", size)
        client.send("terminal.leave")
        let line = String(repeating: "x", count: 99) + "\n"
        for _ in 0..<40 { f.shell.emit[0](output(String(repeating: line, count: 100))) }
        client.received.removeAll()
        client.send("terminal.open", size)
        guard case .terminalOutput(let history) = client.received.last else { Issue.record("sem histórico"); return }
        #expect(history.count <= TerminalSession.historyLimit * 2)
        #expect(history.count.isMultiple(of: 100))
    }

    @Test func anotherConnectionTakesOver() {
        let (f, client, device, authenticator) = user()
        client.send("terminal.open", size)
        let other = f.connect()
        other.authenticate(device)
        other.unlock(authenticator)
        other.send("terminal.open", size)
        #expect(client.received.contains(.terminalEnded(.moved)))
        client.send("terminal.input", ["text": "x"])
        client.send("terminal.leave")
        f.shell.emit[0](output("oi"))
        #expect(!f.shell.processes[0].actions.contains("x"))
        #expect(other.received.last == .terminalOutput(Data("oi".utf8)))
    }

    @Test func outputPacketLayout() {
        let packet = ServerMessage.terminalOutput(Data([104, 105]))
        #expect(packet.isBinary)
        #expect(packet.encoded(requestId: "") == Data([2, 104, 105]))
    }
}

/// Com um shell de verdade.
@MainActor
struct PseudoTerminalTests {
    @MainActor
    final class Shell {
        /// O programa compilado junto com os testes.
        private static let helper: URL = {
            var folder = URL(filePath: CommandLine.arguments.first { $0.contains(".xctest") }!)
            while folder.path.contains(".xctest") { folder.deleteLastPathComponent() }
            return folder.appending(path: "RemoteMacTerminal")
        }()

        private(set) var text = ""
        private(set) var hasExited = false
        private(set) var process: PseudoTerminal!
        var isPaused = false

        init(columns: Int = 90, rows: Int = 30) {
            process = PseudoTerminal(
                helper: Self.helper, shell: "/bin/sh", environment: ["PATH": "/usr/bin:/bin", "TERM": "xterm-256color", "HOME": NSTemporaryDirectory()],
                size: TerminalSize(columns: columns, rows: rows)
            ) { [weak self] event in
                guard let self else { return }
                switch event {
                case .output(let data):
                    text += String(decoding: data, as: UTF8.self)
                    if !isPaused { process.resume() }
                case .exited: hasExited = true
                }
            }
        }

        func type(_ line: String) { process.write(Data(line.utf8)) }

        func wait(_ condition: (Shell) -> Bool) async -> Bool {
            for _ in 0..<500 {
                if condition(self) { return true }
                try? await Task.sleep(for: .milliseconds(10))
            }
            return false
        }
    }

    @Test func hasASizeAndFollowsChanges() async {
        let shell = Shell()
        shell.type("stty size\n")
        #expect(await shell.wait { $0.text.contains("30 90") })
        shell.process.resize(TerminalSize(columns: 50, rows: 12))
        shell.type("stty size\n")
        #expect(await shell.wait { $0.text.contains("12 50") })
        shell.process.terminate()
        #expect(await shell.wait(\.hasExited))
    }

    @Test func controlCInterruptsTheCommand() async {
        let shell = Shell()
        shell.type("echo pron''to; sleep 60\n")
        #expect(await shell.wait { $0.text.contains("pronto") })
        try? await Task.sleep(for: .milliseconds(200))
        shell.type("\u{3}")
        shell.type("echo codigo $?\n")
        #expect(await shell.wait { $0.text.contains("codigo 130") })
        shell.type("exit\n")
        #expect(await shell.wait(\.hasExited))
    }

    @Test func deliversLongOutputWhole() async {
        let shell = Shell()
        shell.type("seq 1 60000; echo fi''m\n")
        #expect(await shell.wait { $0.text.contains("60000\r\nfim") })
        shell.process.terminate()
        #expect(await shell.wait(\.hasExited))
    }

    /// Bem mais do que cabe no terminal de uma vez. Em modo direto, como nos editores e no zsh.
    @Test func deliversLongInputWhole() async {
        let shell = Shell()
        shell.type("stty raw -echo; echo pron''to; head -c 200000 | cksum; stty sane\n")
        #expect(await shell.wait { $0.text.contains("pronto") })
        shell.type(String(repeating: "abcdefghi ", count: 20_000))
        #expect(await shell.wait { $0.text.contains("2539949062 200000") })
        shell.process.terminate()
        #expect(await shell.wait(\.hasExited))
    }

    @Test func aPausedReaderHoldsTheCommand() async {
        let shell = Shell()
        #expect(await shell.wait { !$0.text.isEmpty })
        shell.isPaused = true
        shell.type("yes\n")
        #expect(await shell.wait { $0.text.contains("y\r\ny") || $0.text.contains("yes") })
        let before = shell.text.count
        try? await Task.sleep(for: .milliseconds(200))
        #expect(shell.text.count == before)
        shell.process.terminate()
        #expect(await shell.wait(\.hasExited))
    }

    /// Fechar não pode deixar comandos órfãos, nem os que ignoram o aviso.
    @Test func terminatingStopsAStubbornCommand() async {
        let shell = Shell()
        shell.type("sh -c 'trap \"\" HUP TERM; echo pid=$$=; while :; do sleep 1; done'\n")
        #expect(await shell.wait { $0.text.contains(/pid=[0-9]+=/) })
        guard let match = shell.text.firstMatch(of: /pid=([0-9]+)=/), let pid = pid_t(match.1) else { return }
        shell.process.terminate()
        #expect(await shell.wait(\.hasExited))
        #expect(await shell.wait { _ in kill(pid, 0) != 0 })
    }
}
