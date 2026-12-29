import CoreGraphics
import CryptoKit
import Foundation
@testable import AgentCore

final class MemoryStore: SecretStore, @unchecked Sendable {
    var data: Data?
    func load() throws -> Data? { data }
    func save(_ data: Data) throws { self.data = data }
}

@MainActor
final class FakeMouse: MouseControlling {
    var isTrusted = true
    var moves: [CGVector] = []
    var actions: [String] = []
    func move(dx: Double, dy: Double) { moves.append(CGVector(dx: dx, dy: dy)) }
    func point(x: Double, y: Double) { actions.append("ir \(x) \(y)") }
    func click(_ button: MouseButton, count: Int) { actions.append("\(button) \(count)") }
    func scroll(dx: Double, dy: Double) { actions.append("rolar \(dx) \(dy)") }
    func beginDrag() { actions.append("segurar") }
    func endDrag() { actions.append("soltar") }
}

@MainActor
final class FakeKeyboard: KeyboardControlling {
    var actions: [String] = []
    func type(_ text: String) { actions.append(text) }
    func press(_ key: Key, modifiers: Set<KeyModifier>) -> Bool {
        if key == .character("ł") { return false }
        actions.append((modifiers.map(\.rawValue).sorted() + ["\(key)"]).joined(separator: "+"))
        return true
    }
}

@MainActor
final class FakeScreen: ScreenSharing {
    final class Stream: ScreenStream, @unchecked Sendable {
        var actions: [String] = []
        func acknowledge(_ sequence: UInt32) { actions.append("mostrou \(sequence)") }
        func stop() { actions.append("parou") }
    }
    var isPermitted = true
    var qualities: [ScreenQuality] = []
    var streams: [Stream] = []
    var emit: [@MainActor (ScreenEvent) -> Void] = []
    func start(_ quality: ScreenQuality, onEvent: @escaping @MainActor (ScreenEvent) -> Void) -> any ScreenStream {
        qualities.append(quality)
        streams.append(Stream())
        emit.append(onEvent)
        return streams.last!
    }
}

@MainActor
final class FakeShell: ShellLaunching {
    final class Process: ShellProcess, @unchecked Sendable {
        var actions: [String] = []
        func write(_ data: Data) { actions.append(String(decoding: data, as: UTF8.self)) }
        func resize(_ size: TerminalSize) { actions.append("\(size.columns)x\(size.rows)") }
        func redraw() { actions.append("redesenhar") }
        func resume() { actions.append("continuar") }
        func terminate() { actions.append("encerrar") }
    }
    var isAvailable = true
    var processes: [Process] = []
    var emit: [@MainActor (ShellEvent) -> Void] = []
    func launch(_ size: TerminalSize, onEvent: @escaping @MainActor (ShellEvent) -> Void) -> (any ShellProcess)? {
        guard isAvailable else { return nil }
        processes.append(Process())
        emit.append(onEvent)
        return processes.last!
    }
}

@MainActor
final class FakeSound: SoundControlling {
    var state = SoundState(volume: 0.5, isMuted: false, output: "Alto-falantes") { didSet { onChange?() } }
    var onChange: (() -> Void)?
    var keys: [MediaKey] = []
    func setVolume(_ level: Double) { state.volume = level }
    func setMuted(_ muted: Bool) { state.isMuted = muted }
    func press(_ key: MediaKey) { keys.append(key) }
}

@MainActor
final class FakeSystem: SystemActing {
    var actions: [SystemAction] = []
    var works = true
    func perform(_ action: SystemAction) -> Bool { actions.append(action); return works }
}

@MainActor
final class FakeApps: AppControlling {
    var running = RunningApps(apps: [AppInfo(id: "notas", name: "Notas")], activeId: "notas") { didSet { onChange?() } }
    var onChange: (() -> Void)?
    var actions: [String] = []
    /// Roda no meio de um pedido demorado.
    var meanwhile: (() -> Void)?
    func installed() async -> [AppInfo] { [AppInfo(id: "notas", name: "Notas")] }
    func icon(of id: String) -> Data? { id == "notas" ? Data("png".utf8) : nil }
    func open(_ id: String) async -> Bool { actions.append("abrir \(id)"); meanwhile?(); return id == "notas" }
    func quit(_ id: String) async -> Bool { actions.append("fechar \(id)"); return id == "notas" }
}

@MainActor
final class FakeStatus: StatusProviding {
    var value = SystemStatus(
        macName: "Mac de teste", battery: .init(level: 80, charging: false), wifi: .connected,
        uptimeSeconds: 60, permissions: .init(accessibility: true, screenRecording: false)
    )
    func current() -> SystemStatus { value }
}

@MainActor
final class Clock {
    var now = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { now += seconds }
}

@MainActor
struct Fixture {
    let store = MemoryStore()
    let mouse = FakeMouse()
    let keyboard = FakeKeyboard()
    let screen = FakeScreen()
    let shell = FakeShell()
    let sound = FakeSound()
    let apps = FakeApps()
    let system = FakeSystem()
    let folder = FileManager.default.temporaryDirectory.appending(path: "remote-mac-\(UUID().uuidString)")
    let mac: MacServices
    let status = FakeStatus()
    let clock = Clock()
    let agent: Agent

    init() {
        let clock = clock
        let folders = SharedFolders(defaults: UserDefaults(suiteName: "remote-mac-tests-\(UUID().uuidString)")!, home: folder)
        mac = MacServices(
            mouse: mouse, keyboard: keyboard, screen: screen, shell: shell, sound: sound, apps: apps, folders: folders,
            system: system
        )
        agent = Agent(
            store: store, mac: mac, statusProvider: status, allowedOrigins: [FakeAuthenticator.origin],
            now: { clock.now }
        )
    }

    func connect() -> Client { Client(agent: agent) }

    /// Conexão já pareada, com o histórico limpo.
    func pairedClient() -> (client: Client, device: PairedDevice) {
        agent.startPairing()
        let client = connect()
        client.send("pair.request", ["code": agent.pairingCode!.digits, "deviceName": "iPhone"])
        client.received.removeAll()
        return (client, agent.devices.last!)
    }

    /// Conexão pareada, com Face ID cadastrado e controle liberado.
    func unlockedClient() -> (client: Client, device: PairedDevice, authenticator: FakeAuthenticator) {
        let (client, device) = pairedClient()
        let authenticator = FakeAuthenticator()
        agent.startEnrollment(for: device.id)
        client.enroll(authenticator)
        client.unlock(authenticator)
        client.received.removeAll()
        return (client, agent.devices.last!, authenticator)
    }
}

@MainActor
final class Client {
    var received: [ServerMessage] = []
    var isClosed = false
    private(set) var session: ClientSession!
    /// A sessão não segura o agente. No app ele vive o tempo todo; aqui, enquanto houver um cliente.
    private let agent: Agent

    init(agent: Agent) {
        self.agent = agent
        session = ClientSession(
            agent: agent,
            send: { [weak self] message, _ in self?.received.append(message) },
            close: { [weak self] in self?.isClosed = true }
        )
        agent.add(session)
    }

    var nonce: Data? {
        received.compactMap { if case .challenge(let nonce) = $0 { nonce } else { nil } }.first
    }

    func send(_ type: String, _ payload: [String: Any] = [:]) {
        let envelope: [String: Any] = ["version": 1, "type": type, "requestId": "r", "payload": payload]
        session.receive(try! JSONSerialization.data(withJSONObject: envelope))
    }

    /// Espera a resposta de um pedido demorado.
    func wait(_ condition: (ServerMessage) -> Bool) async -> Bool {
        for _ in 0..<300 {
            if received.contains(where: condition) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    var control: ControlState? {
        received.compactMap { if case .control(let state) = $0 { state } else { nil } }.last
    }

    var grant: Data? { if case .unlocked(let grant) = control { grant } else { nil } }

    var challenge: Data? {
        switch control {
        case .enrolling(let challenge), .locked(let challenge, _): challenge
        default: nil
        }
    }

    func enroll(_ authenticator: FakeAuthenticator) {
        send("control.enroll", authenticator.create(challenge: challenge!))
    }

    func unlock(_ authenticator: FakeAuthenticator, challenge: Data? = nil) {
        send("control.unlock", authenticator.get(challenge: challenge ?? self.challenge!))
    }

    func authenticate(_ device: PairedDevice, proof: Data? = nil, grant: Data? = nil) {
        let proof = proof ?? Authenticator.proof(token: device.token, nonce: nonce!)
        var payload = ["deviceId": device.id.uuidString, "proof": proof.map { String(format: "%02x", $0) }.joined()]
        payload["grant"] = grant?.base64URL
        send("auth.response", payload)
    }
}

/// Faz o papel do iPhone: gera a chave e assina como manda o WebAuthn.
struct FakeAuthenticator {
    static let origin = "https://mac.exemplo.ts.net"
    let key = P256.Signing.PrivateKey()
    let credentialID = Data((0..<20).map { UInt8($0) })
    var origin = Self.origin
    var host = "mac.exemplo.ts.net"
    var flags: UInt8 = 0x05

    private func clientData(_ type: String, _ challenge: Data) -> Data {
        Data(#"{"type":"\#(type)","challenge":"\#(challenge.base64URL)","origin":"\#(origin)","crossOrigin":false}"#.utf8)
    }

    private func header(_ flags: UInt8) -> Data {
        Data(SHA256.hash(data: Data(host.utf8))) + Data([flags, 0, 0, 0, 0])
    }

    func create(challenge: Data) -> [String: String] {
        let point = key.publicKey.x963Representation.dropFirst()
        var cose = Data([0xa5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20])
        cose += point.prefix(32)
        cose += Data([0x22, 0x58, 0x20])
        cose += point.suffix(32)

        var data = header(flags | 0x40)
        data += Data(count: 16)
        data += Data([0, UInt8(credentialID.count)])
        data += credentialID
        data += cose

        var attestation = Data([0xa3, 0x63]) + Data("fmt".utf8)
        attestation += Data([0x64]) + Data("none".utf8)
        attestation += Data([0x67]) + Data("attStmt".utf8)
        attestation += Data([0xa0, 0x68]) + Data("authData".utf8)
        attestation += Data([0x58, UInt8(data.count)])
        attestation += data
        return ["clientData": clientData("webauthn.create", challenge).base64URL, "attestation": attestation.base64URL]
    }

    func get(challenge: Data) -> [String: String] {
        let client = clientData("webauthn.get", challenge), data = header(flags)
        let signature = try! key.signature(for: data + Data(SHA256.hash(data: client)))
        return [
            "clientData": client.base64URL, "authenticatorData": data.base64URL,
            "signature": signature.derRepresentation.base64URL,
        ]
    }
}
