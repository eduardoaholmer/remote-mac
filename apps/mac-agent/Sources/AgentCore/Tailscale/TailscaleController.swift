import Foundation
import Observation

/// Publica o agente na rede privada do Tailscale. Usa só comandos fixos da CLI.
@MainActor
@Observable
package final class TailscaleController {
    private static let candidates = [
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale",
        "/opt/homebrew/bin/tailscale",
        "/usr/local/bin/tailscale",
    ]

    package private(set) var state = TailscaleState.checking
    package private(set) var isWorking = false
    @ObservationIgnored private let findCLI: @MainActor () -> URL?

    package init(findCLI: @escaping @MainActor () -> URL? = TailscaleController.installedCLI) {
        self.findCLI = findCLI
    }

    package static func installedCLI() -> URL? {
        candidates.first(where: FileManager.default.isExecutableFile).map(URL.init(fileURLWithPath:))
    }

    package func refresh() async {
        guard let cli = findCLI() else {
            state = .notInstalled
            return
        }
        let status = await Self.run(cli, ["status", "--json"])
        let serve = await Self.run(cli, ["serve", "status", "--json"])
        state = TailscaleParser.state(status: status.output, serve: serve.output)
    }

    /// Só age em `.available`: nunca substitui uma publicação que já existia.
    package func enable() async {
        await refresh()
        guard case .available = state, let cli = findCLI() else { return }
        isWorking = true
        defer { isWorking = false }
        for (path, target) in [("/", TailscaleParser.webTarget), ("/ws", TailscaleParser.socketTarget)] {
            let result = await Self.run(cli, ["serve", "--bg", "--yes", "--https=443", "--set-path=\(path)", target])
            guard result.succeeded else {
                let detail = String(decoding: result.output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                state = .failed(detail.isEmpty ? "O Tailscale não respondeu a tempo." : String(detail.prefix(300)))
                return
            }
        }
        await refresh()
    }

    private struct Output: Sendable {
        let succeeded: Bool
        let output: Data
    }

    @concurrent
    private static func run(_ cli: URL, _ arguments: [String]) async -> Output {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = cli
        process.arguments = arguments
        // Sem isto, o binário do app abriria a interface em vez de agir como CLI.
        process.environment = ProcessInfo.processInfo.environment.merging(["TAILSCALE_BE_CLI": "1"]) { $1 }
        process.standardOutput = pipe
        process.standardError = arguments.contains("--json") ? FileHandle.nullDevice : pipe
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return Output(succeeded: false, output: Data()) }
        let pid = process.processIdentifier
        let timeout = DispatchWorkItem { kill(pid, SIGTERM) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: timeout)
        let output = (try? pipe.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        timeout.cancel()
        return Output(succeeded: process.terminationStatus == 0, output: output)
    }
}
