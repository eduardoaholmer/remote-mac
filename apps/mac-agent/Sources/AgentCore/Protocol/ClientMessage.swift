import Foundation

package let protocolVersion = 1

/// Comandos que a PWA pode enviar. Só existe o que está aqui: tudo o mais é recusado.
package enum ClientMessage: Equatable, Sendable {
    case pair(code: String, deviceName: String)
    /// `grant` retoma um controle já liberado por Face ID depois de uma queda.
    case authenticate(deviceID: UUID, proof: Data, grant: Data?)
    case ping
    case getStatus
    case enrollPasskey(clientData: Data, attestation: Data)
    case unlock(clientData: Data, authenticatorData: Data, signature: Data)
    case lock
    case moveMouse(dx: Double, dy: Double)
    case click(MouseButton, count: Int)
    case scroll(dx: Double, dy: Double)
    case drag(start: Bool)
    case typeText(String)
    case pressKey(Key, modifiers: Set<KeyModifier>)
    case startScreen(ScreenQuality)
    case acknowledgeFrame(UInt32)
    case stopScreen
    case pointMouse(x: Double, y: Double)
    /// Abre um shell ou volta ao que já estava aberto.
    case openTerminal(TerminalSize)
    case typeInTerminal(String)
    case resizeTerminal(TerminalSize)
    case acknowledgeTerminal(Int)
    /// Deixa de olhar. O shell continua.
    case leaveTerminal
    case closeTerminal
    case watchSound(Bool)
    case setVolume(Double)
    case setMuted(Bool)
    case pressMedia(MediaKey)
    case watchApps(Bool)
    case listApps
    case getAppIcon(String)
    case openApp(String)
    case quitApp(String)
    case listFolders
    case listFiles(folder: String, path: String)
    case openFile(folder: String, path: String)
    case acknowledgeFile(id: UInt32, bytes: Int)
    case cancelFile
    case act(SystemAction)
}

package struct IncomingMessage: Equatable, Sendable {
    package let requestId: String
    package let message: ClientMessage
}

extension IncomingMessage {
    private static let maxDelta = 4000.0
    private static let maxText = 2000

    private struct Version: Decodable { let version: Int }
    private struct Header: Decodable { let type: String; let requestId: String }
    private struct Body<Payload: Decodable>: Decodable { let payload: Payload }
    private struct PairPayload: Decodable { let code: String; let deviceName: String }
    private struct AuthPayload: Decodable { let deviceId: UUID; let proof: String; let grant: String? }
    private struct EnrollPayload: Decodable { let clientData: String; let attestation: String }
    private struct UnlockPayload: Decodable { let clientData: String; let authenticatorData: String; let signature: String }
    private struct MovePayload: Decodable { let deltaX: Double; let deltaY: Double }
    private struct ClickPayload: Decodable { let button: MouseButton; let count: Int }
    private struct DragPayload: Decodable {
        enum Phase: String, Decodable { case start, end }
        let phase: Phase
    }
    private struct TextPayload: Decodable { let text: String }
    private struct KeyPayload: Decodable { let key: String; let modifiers: [KeyModifier] }
    private struct PointPayload: Decodable { let x: Double; let y: Double }
    private struct ScreenPayload: Decodable { let quality: ScreenQuality }
    private struct FramePayload: Decodable { let sequence: UInt32 }
    private struct SizePayload: Decodable {
        let columns: Int
        let rows: Int
        var size: TerminalSize? {
            (10...500).contains(columns) && (3...300).contains(rows) ? TerminalSize(columns: columns, rows: rows) : nil
        }
    }
    private struct BytesPayload: Decodable { let bytes: Int }
    private struct WatchPayload: Decodable { let active: Bool }
    private struct VolumePayload: Decodable { let level: Double }
    private struct MutePayload: Decodable { let muted: Bool }
    private struct MediaPayload: Decodable { let key: MediaKey }
    private struct ActionPayload: Decodable { let action: SystemAction }
    private struct AppPayload: Decodable { let id: String }
    private struct PathPayload: Decodable { let folder: String; let path: String }
    private struct ReceivedPayload: Decodable { let id: UInt32; let bytes: Int }
    private struct EmptyPayload: Decodable {}

    package static func decode(_ data: Data) throws(ProtocolError) -> IncomingMessage {
        let decoder = JSONDecoder()
        guard let version = try? decoder.decode(Version.self, from: data).version else {
            throw ProtocolError(code: .invalidMessage, requestId: nil)
        }
        guard version == protocolVersion else {
            throw ProtocolError(code: .unsupportedVersion, requestId: nil)
        }
        guard let header = try? decoder.decode(Header.self, from: data),
              (1...64).contains(header.requestId.utf8.count)
        else { throw ProtocolError(code: .invalidMessage, requestId: nil) }

        let invalid = ProtocolError(code: .invalidMessage, requestId: header.requestId)
        func payload<P: Decodable>(_ type: P.Type) throws(ProtocolError) -> P {
            guard let body = try? decoder.decode(Body<P>.self, from: data) else { throw invalid }
            return body.payload
        }

        let message: ClientMessage
        switch header.type {
        case "pair.request":
            let body = try payload(PairPayload.self)
            let name = body.deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard body.code.utf8.count == PairingManager.codeLength,
                  body.code.utf8.allSatisfy({ (48...57).contains($0) }),
                  (1...40).contains(name.count),
                  !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
            else { throw invalid }
            message = .pair(code: body.code, deviceName: name)
        case "auth.response":
            let body = try payload(AuthPayload.self)
            guard let proof = Data(hex: body.proof), proof.count == 32 else { throw invalid }
            let grant = body.grant.flatMap { Data(base64URL: $0) }
            guard body.grant == nil || grant?.count == 32 else { throw invalid }
            message = .authenticate(deviceID: body.deviceId, proof: proof, grant: grant)
        case "control.enroll":
            let body = try payload(EnrollPayload.self)
            guard let clientData = Data(base64URL: body.clientData), let attestation = Data(base64URL: body.attestation)
            else { throw invalid }
            message = .enrollPasskey(clientData: clientData, attestation: attestation)
        case "control.unlock":
            let body = try payload(UnlockPayload.self)
            guard let clientData = Data(base64URL: body.clientData),
                  let authenticatorData = Data(base64URL: body.authenticatorData),
                  let signature = Data(base64URL: body.signature)
            else { throw invalid }
            message = .unlock(clientData: clientData, authenticatorData: authenticatorData, signature: signature)
        case "control.lock":
            _ = try payload(EmptyPayload.self)
            message = .lock
        case "heartbeat.ping":
            _ = try payload(EmptyPayload.self)
            message = .ping
        case "system.status.get":
            _ = try payload(EmptyPayload.self)
            message = .getStatus
        case "input.mouse.move", "input.mouse.scroll":
            let body = try payload(MovePayload.self)
            guard body.deltaX.isFinite, body.deltaY.isFinite,
                  abs(body.deltaX) <= maxDelta, abs(body.deltaY) <= maxDelta
            else { throw invalid }
            message = header.type == "input.mouse.move"
                ? .moveMouse(dx: body.deltaX, dy: body.deltaY) : .scroll(dx: body.deltaX, dy: body.deltaY)
        case "input.mouse.click":
            let body = try payload(ClickPayload.self)
            guard (1...2).contains(body.count) else { throw invalid }
            message = .click(body.button, count: body.count)
        case "input.mouse.drag":
            message = .drag(start: try payload(DragPayload.self).phase == .start)
        case "input.keyboard.text":
            let text = try payload(TextPayload.self).text
            guard (1...maxText).contains(text.utf16.count), !text.unicodeScalars.contains(where: {
                $0.properties.generalCategory == .control && $0 != "\n" && $0 != "\t"
            }) else { throw invalid }
            message = .typeText(text)
        case "input.keyboard.key":
            let body = try payload(KeyPayload.self)
            guard let key = Key(body.key), body.modifiers.count <= KeyModifier.allCases.count else { throw invalid }
            message = .pressKey(key, modifiers: Set(body.modifiers))
        case "input.mouse.point":
            let body = try payload(PointPayload.self)
            guard (0...1).contains(body.x), (0...1).contains(body.y) else { throw invalid }
            message = .pointMouse(x: body.x, y: body.y)
        case "screen.start":
            message = .startScreen(try payload(ScreenPayload.self).quality)
        case "screen.shown":
            message = .acknowledgeFrame(try payload(FramePayload.self).sequence)
        case "screen.stop":
            _ = try payload(EmptyPayload.self)
            message = .stopScreen
        case "terminal.open", "terminal.resize":
            guard let size = try payload(SizePayload.self).size else { throw invalid }
            message = header.type == "terminal.open" ? .openTerminal(size) : .resizeTerminal(size)
        case "terminal.input":
            // Diferente do teclado, aqui passam teclas de controle: são elas que fazem o Ctrl+C.
            let text = try payload(TextPayload.self).text
            guard (1...maxText).contains(text.utf16.count) else { throw invalid }
            message = .typeInTerminal(text)
        case "terminal.shown":
            let bytes = try payload(BytesPayload.self).bytes
            guard bytes > 0 else { throw invalid }
            message = .acknowledgeTerminal(bytes)
        case "terminal.leave":
            _ = try payload(EmptyPayload.self)
            message = .leaveTerminal
        case "terminal.close":
            _ = try payload(EmptyPayload.self)
            message = .closeTerminal
        case "sound.watch":
            message = .watchSound(try payload(WatchPayload.self).active)
        case "sound.volume":
            let level = try payload(VolumePayload.self).level
            guard (0...1).contains(level) else { throw invalid }
            message = .setVolume(level)
        case "sound.mute":
            message = .setMuted(try payload(MutePayload.self).muted)
        case "sound.media":
            message = .pressMedia(try payload(MediaPayload.self).key)
        case "apps.watch":
            message = .watchApps(try payload(WatchPayload.self).active)
        case "apps.list":
            _ = try payload(EmptyPayload.self)
            message = .listApps
        case "apps.icon", "apps.open", "apps.quit":
            let id = try payload(AppPayload.self).id
            guard (1...255).contains(id.utf8.count) else { throw invalid }
            message = switch header.type {
            case "apps.icon": .getAppIcon(id)
            case "apps.open": .openApp(id)
            default: .quitApp(id)
            }
        case "files.folders":
            _ = try payload(EmptyPayload.self)
            message = .listFolders
        case "files.list", "files.open":
            let body = try payload(PathPayload.self)
            guard (1...64).contains(body.folder.utf8.count), body.path.utf8.count <= 1024 else { throw invalid }
            message = header.type == "files.list"
                ? .listFiles(folder: body.folder, path: body.path) : .openFile(folder: body.folder, path: body.path)
        case "files.received":
            let body = try payload(ReceivedPayload.self)
            guard body.bytes > 0 else { throw invalid }
            message = .acknowledgeFile(id: body.id, bytes: body.bytes)
        case "files.cancel":
            _ = try payload(EmptyPayload.self)
            message = .cancelFile
        case "system.act":
            message = .act(try payload(ActionPayload.self).action)
        default:
            throw ProtocolError(code: .unknownType, requestId: header.requestId)
        }
        return IncomingMessage(requestId: header.requestId, message: message)
    }
}

extension Data {
    init?(hex: String) {
        let digits = Array(hex.utf8)
        guard digits.count.isMultiple(of: 2) else { return nil }
        self.init(capacity: digits.count / 2)
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = Self.nibble(digits[index]), let low = Self.nibble(digits[index + 1]) else { return nil }
            append(high << 4 | low)
        }
    }

    private static func nibble(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 48...57: byte - 48
        case 97...102: byte - 87
        case 65...70: byte - 55
        default: nil
        }
    }

    /// Recusa texto vazio ou fora do alfabeto base64url.
    init?(base64URL text: String) {
        guard !text.isEmpty, !text.contains(where: { "+/=".contains($0) }) else { return nil }
        let base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.utf8.count % 4) % 4))
    }

    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
