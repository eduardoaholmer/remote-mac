import Foundation

package struct SystemStatus: Codable, Equatable, Sendable {
    package struct Battery: Codable, Equatable, Sendable {
        package var level: Int
        package var charging: Bool
    }

    package enum WiFi: String, Codable, Sendable { case connected, disconnected, off, unavailable }

    package struct Permissions: Codable, Equatable, Sendable {
        package var accessibility: Bool
        package var screenRecording: Bool
    }

    package var macName: String
    package var battery: Battery?
    package var wifi: WiFi
    package var uptimeSeconds: Int
    package var permissions: Permissions

    private enum CodingKeys: String, CodingKey { case macName, battery, wifi, uptimeSeconds, permissions }

    /// `battery` sai como null em vez de sumir: a PWA distingue "sem bateria" de mensagem incompleta.
    package func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(macName, forKey: .macName)
        try container.encode(battery, forKey: .battery)
        try container.encode(wifi, forKey: .wifi)
        try container.encode(uptimeSeconds, forKey: .uptimeSeconds)
        try container.encode(permissions, forKey: .permissions)
    }
}

/// Situação do controle para um aparelho. Os desafios valem para uma conexão e uma tentativa.
package enum ControlState: Equatable, Sendable {
    /// Falta cadastrar o Face ID, o que só o menu do Mac autoriza.
    case unconfigured
    case enrolling(challenge: Data)
    case locked(challenge: Data, credentialID: Data)
    case unlocked(grant: Data)
}

package enum ServerMessage: Equatable, Sendable {
    case challenge(nonce: Data)
    case paired(deviceID: UUID, token: Data)
    case authenticated(macName: String, capabilities: Set<Capability>)
    case status(SystemStatus)
    case control(ControlState)
    case capabilities(Set<Capability>)
    case screenFormat(VideoFormat)
    case screenStats(ScreenStats)
    /// Este e `terminalOutput` não são JSON.
    case screenFrame(VideoFrame)
    /// Os primeiros `historyBytes` de saída são o que já tinha aparecido antes.
    case terminalOpened(isResumed: Bool, historyBytes: Int)
    case terminalOutput(Data)
    case terminalEnded(TerminalEnd)
    case sound(SoundState)
    case runningApps(RunningApps)
    case installedApps([AppInfo])
    case appIcon(Data)
    case folders([SharedFolder])
    case files(FileListing)
    /// Os pedaços vêm em seguida, em `fileChunk`, até somar `size`.
    case fileOpened(id: UInt32, name: String, size: Int, type: String)
    case fileChunk(id: UInt32, Data)
    /// O pedido com este `requestId` foi cumprido.
    case done
    case pong
    case error(ErrorCode)

    private struct Envelope<Payload: Encodable>: Encodable {
        var version = protocolVersion
        let type: String
        let requestId: String
        let payload: Payload
    }
    private struct Challenge: Encodable { let nonce: String }
    private struct Paired: Encodable { let deviceId: UUID; let token: String }
    private struct Authenticated: Encodable { let macName: String; let capabilities: [String] }
    private struct Control: Encodable {
        let state: String
        var challenge: String?
        var credentialId: String?
        var grant: String?

        init(_ control: ControlState) {
            switch control {
            case .unconfigured: state = "unconfigured"
            case .enrolling(let challenge):
                state = "enrolling"
                self.challenge = challenge.base64URL
            case .locked(let challenge, let credentialID):
                state = "locked"
                self.challenge = challenge.base64URL
                credentialId = credentialID.base64URL
            case .unlocked(let grant):
                state = "unlocked"
                self.grant = grant.base64URL
            }
        }
    }
    private struct Capabilities: Encodable { let capabilities: [String] }
    private struct Format: Encodable { let codec: String; let description: String; let width: Int; let height: Int; let displayWidth: Int }
    private struct Opened: Encodable { let resumed: Bool; let historyBytes: Int }
    private struct Ended: Encodable { let reason: TerminalEnd }
    private struct Installed: Encodable { let apps: [AppInfo] }
    private struct Icon: Encodable { let png: String }
    private struct Folders: Encodable {
        struct Folder: Encodable { let id: String; let name: String }
        let folders: [Folder]
    }
    private struct Download: Encodable { let id: UInt32; let name: String; let size: Int; let type: String }
    private struct Failure: Encodable { let code: ErrorCode; let message: String }
    private struct Empty: Encodable {}

    private static let terminalMarker: UInt8 = 2
    private static let fileMarker: UInt8 = 3

    var isBinary: Bool {
        switch self {
        case .screenFrame, .terminalOutput, .fileChunk: true
        default: false
        }
    }

    package func encoded(requestId: String) -> Data {
        func json<P: Encodable>(_ type: String, _ payload: P) -> Data {
            do {
                return try JSONEncoder().encode(Envelope(type: type, requestId: requestId, payload: payload))
            } catch {
                preconditionFailure("Mensagem do servidor não codificável: \(type)")
            }
        }
        return switch self {
        case .challenge(let nonce): json("auth.challenge", Challenge(nonce: nonce.base64URL))
        case .paired(let id, let token): json("pair.accepted", Paired(deviceId: id, token: token.base64URL))
        case .authenticated(let name, let capabilities):
            json("auth.accepted", Authenticated(macName: name, capabilities: capabilities.map(\.rawValue).sorted()))
        case .status(let status): json("system.status", status)
        case .control(let control): json("control.state", Control(control))
        case .capabilities(let all): json("device.capabilities", Capabilities(capabilities: all.map(\.rawValue).sorted()))
        case .screenFormat(let format):
            json("screen.format", Format(
                codec: format.codec, description: format.description.base64URL, width: format.width, height: format.height,
                displayWidth: format.displayWidth
            ))
        case .screenStats(let stats): json("screen.stats", stats)
        case .screenFrame(let frame): frame.encoded
        case .terminalOpened(let isResumed, let historyBytes):
            json("terminal.opened", Opened(resumed: isResumed, historyBytes: historyBytes))
        case .terminalOutput(let data): Data([Self.terminalMarker]) + data
        case .terminalEnded(let reason): json("terminal.ended", Ended(reason: reason))
        case .sound(let state): json("sound.state", state)
        case .runningApps(let running): json("apps.running", running)
        case .installedApps(let apps): json("apps.installed", Installed(apps: apps))
        case .appIcon(let png): json("apps.icon", Icon(png: png.base64EncodedString()))
        case .folders(let folders):
            json("files.folders", Folders(folders: folders.map { .init(id: $0.id, name: $0.name) }))
        case .files(let listing): json("files.entries", listing)
        case .fileOpened(let id, let name, let size, let type):
            json("files.opened", Download(id: id, name: name, size: size, type: type))
        case .fileChunk(let id, let data):
            Data([Self.fileMarker]) + withUnsafeBytes(of: id.bigEndian) { Data($0) } + data
        case .done: json("done", Empty())
        case .pong: json("heartbeat.pong", Empty())
        case .error(let code): json("error", Failure(code: code, message: code.message))
        }
    }
}
