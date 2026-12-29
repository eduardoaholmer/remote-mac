import AgentCore
import SwiftUI

@main
struct RemoteMacApp: App {
    @State private var host = AgentHost()

    var body: some Scene {
        MenuBarExtra {
            MenuView(host: host)
        } label: {
            Image(systemName: host.agent.connectedDeviceIDs.isEmpty ? "cursorarrow" : "cursorarrow.rays")
                .accessibilityLabel("Remote Mac")
        }
        .menuBarExtraStyle(.window)
    }
}

/// Monta as peças e as mantém vivas enquanto o app roda.
@MainActor
final class AgentHost {
    let agent: Agent
    let mouse = MouseController()
    let screen = ScreenSharer()
    let socket: WebSocketServer
    let web: WebAppServer
    let tailscale = TailscaleController()
    let keepAwake = KeepAwake()
    let folders = SharedFolders()

    /// Instalado à parte: dentro deste app, os comandos herdariam a Gravação de Tela.
    private static let terminalHelper = URL.applicationSupportDirectory
        .appending(path: "Remote Mac/Remote Mac Terminal.app/Contents/MacOS/RemoteMacTerminal")

    init() {
        var origins: Set = ["http://127.0.0.1:\(WebAppServer.defaultPort)", "http://localhost:\(WebAppServer.defaultPort)"]
        if ProcessInfo.processInfo.environment["REMOTE_MAC_DEV"] == "1" { origins.insert("http://localhost:5173") }
        let keyboard = KeyboardController()
        agent = Agent(
            store: KeychainStore(),
            mac: MacServices(
                mouse: mouse, keyboard: keyboard, screen: screen, shell: LoginShell(helper: Self.terminalHelper),
                sound: SoundController(), apps: AppCatalog(), folders: folders,
                system: SystemActions(keyboard: keyboard)
            ),
            statusProvider: StatusProvider(), allowedOrigins: origins
        )
        socket = WebSocketServer(agent: agent)
        web = WebAppServer(root: Bundle.main.resourceURL?.appending(path: "web"))
        socket.start()
        web.start()

        Task { [agent, keepAwake] in
            while true {
                try? await Task.sleep(for: .seconds(3))
                agent.tick()
                keepAwake.update()
            }
        }
        // O Tailscale pode abrir depois do Remote Mac, ou ser desligado e religado. Sem conferir de
        // novo, o endereço não seria autorizado e o iPhone ficaria de fora.
        Task {
            while true {
                await refreshTailscale()
                let isServing = if case .serving = tailscale.state { true } else { false }
                try? await Task.sleep(for: .seconds(isServing ? 60 : 10))
            }
        }
    }

    func refreshTailscale() async {
        await tailscale.refresh()
        authorizeHost()
    }

    func enableTailscale() async {
        await tailscale.enable()
        authorizeHost()
    }

    private func authorizeHost() {
        guard case .serving(let host) = tailscale.state,
              agent.allowedOrigins.insert("https://\(host)").inserted else { return }
        agent.log("Endereço do Tailscale autorizado")
    }
}
