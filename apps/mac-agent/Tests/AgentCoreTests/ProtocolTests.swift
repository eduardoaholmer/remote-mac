import Foundation
import Testing
@testable import AgentCore

/// Lê os mesmos exemplos que os testes da PWA. Se um lado mudar o contrato, o outro quebra.
struct ProtocolTests {
    private static func fixtures(_ name: String) throws -> [String: [[String: Any]]] {
        let url = URL(filePath: #filePath).appending(path: "../../../../../packages/protocol/fixtures/\(name).json").standardized
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: [[String: Any]]]
    }

    @Test func acceptsEveryValidClientMessage() throws {
        let decoded = try Self.fixtures("client")["valid"]!.map {
            try IncomingMessage.decode(JSONSerialization.data(withJSONObject: $0)).message
        }
        let expected: [ClientMessage] = [
            .pair(code: "042917", deviceName: "iPhone"),
            .authenticate(
                deviceID: UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301")!, proof: Data(count: 31) + Data([0xff]), grant: nil
            ),
            .ping, .getStatus, .moveMouse(dx: 10, dy: -5.5),
            .authenticate(
                deviceID: UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301")!, proof: Data(count: 32), grant: Data(0..<32)
            ),
            .enrollPasskey(clientData: Data("cd".utf8), attestation: Data("at".utf8)),
            .unlock(clientData: Data("cd".utf8), authenticatorData: Data("ad".utf8), signature: Data("sg".utf8)),
            .lock, .click(.right, count: 1), .click(.left, count: 2), .scroll(dx: 0, dy: -12.5),
            .drag(start: true), .drag(start: false), .typeText("Olá, 🙂\n"),
            .pressKey(.special(.up), modifiers: [.control]), .pressKey(.character("ç"), modifiers: []),
            .startScreen(.balanced), .acknowledgeFrame(1_048_577), .stopScreen, .pointMouse(x: 0.25, y: 1),
            .openTerminal(TerminalSize(columns: 54, rows: 30)), .resizeTerminal(TerminalSize(columns: 100, rows: 14)),
            .typeInTerminal("é\u{3}\u{1B}[A"), .acknowledgeTerminal(32768), .leaveTerminal, .closeTerminal,
            .watchSound(true), .setVolume(0.35), .setMuted(true), .pressMedia(.playPause),
            .watchApps(false), .listApps, .getAppIcon("com.apple.Notes"), .openApp("com.apple.Notes"), .quitApp("com.apple.Notes"),
            .listFolders, .listFiles(folder: "documents", path: "Notas/2026"),
            .openFile(folder: "documents", path: "Notas/olá.txt"), .acknowledgeFile(id: 7, bytes: 65536), .cancelFile, .act(.sleep),
        ]
        #expect(decoded == expected)
    }

    @Test func rejectsEveryInvalidClientMessage() throws {
        for entry in try Self.fixtures("client")["invalid"]! {
            let data = try JSONSerialization.data(withJSONObject: entry["message"]!)
            let expected = ErrorCode(rawValue: entry["code"] as! String)
            #expect("\(entry["why"]!)") { try IncomingMessage.decode(data) } throws: { ($0 as? ProtocolError)?.code == expected }
        }
    }

    @Test(arguments: ["", "nada", "[]", "null", "{\"version\":\"1\"}"])
    func rejectsGarbage(_ raw: String) {
        #expect(throws: ProtocolError(code: .invalidMessage, requestId: nil)) { try IncomingMessage.decode(Data(raw.utf8)) }
    }

    @Test func producesExactlyWhatThePWAExpects() throws {
        let device = UUID(uuidString: "3F2504E0-4F89-41D3-9A0C-0305E82C3301")!
        let status = SystemStatus(
            macName: "Mac", battery: .init(level: 80, charging: true), wifi: .connected, uptimeSeconds: 3600,
            permissions: .init(accessibility: false, screenRecording: false)
        )
        let messages: [ServerMessage] = [
            .challenge(nonce: Data("nonce".utf8)), .paired(deviceID: device, token: Data("token".utf8)),
            .authenticated(macName: "Mac", capabilities: [.mouse]), .status(status), .pong,
            .error(.rateLimited), .control(.unconfigured), .control(.enrolling(challenge: Data("nonce".utf8))),
            .control(.locked(challenge: Data("nonce".utf8), credentialID: Data("id".utf8))),
            .control(.unlocked(grant: Data("token".utf8))), .capabilities([.mouse, .keyboard]),
            .screenFormat(VideoFormat(codec: "avc1.640028", description: Data("avcC".utf8), width: 1920, height: 1248, displayWidth: 1470)),
            .screenStats(ScreenStats(framesPerSecond: 30, kilobitsPerSecond: 2100, delayMs: 64, worstDelayMs: 120)),
            .terminalOpened(isResumed: true, historyBytes: 4096), .terminalEnded(.idle),
            .sound(SoundState(
                volume: 0.5, isMuted: false, output: "Alto-falantes",
                media: .init(app: "Música", title: "Canção", artist: "Alguém", isPlaying: true)
            )),
            .sound(SoundState()),
            .runningApps(RunningApps(apps: [AppInfo(id: "com.apple.Notes", name: "Notas")], activeId: "com.apple.Notes")),
            .installedApps([AppInfo(id: "com.apple.Notes", name: "Notas")]), .appIcon(Data("png".utf8)),
            .files(FileListing(
                entries: [FileEntry(name: "olá.txt", kind: .file, size: 12, modified: 1_798_000_000, inCloud: false)], isPartial: false
            )),
            .fileOpened(id: 7, name: "olá.txt", size: 12, type: "text/plain"), .done,
        ]
        #expect(try Self.fixtures("server")["valid"]!.count == messages.count)
        for (message, expected) in zip(messages, try Self.fixtures("server")["valid"]!) {
            let data = message.encoded(requestId: expected["requestId"] as! String)
            #expect(try JSONSerialization.jsonObject(with: data) as! NSDictionary == expected as NSDictionary)
        }
    }

    @Test func proofMatchesThePWA() throws {
        let url = URL(filePath: #filePath).appending(path: "../../../../../packages/protocol/fixtures/auth.json").standardized
        let vector = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
        let token = Data(0..<32), nonce = Data(100..<132)
        #expect(token.base64URL == vector["token"])
        #expect(nonce.base64URL == vector["nonce"])
        #expect(Authenticator.proof(token: token, nonce: nonce) == Data(hex: vector["proof"]!))
    }

    @Test func missingBatteryIsSentAsNull() throws {
        var status = SystemStatus(
            macName: "Mac", battery: nil, wifi: .off, uptimeSeconds: 0,
            permissions: .init(accessibility: false, screenRecording: false)
        )
        #expect(String(decoding: ServerMessage.status(status).encoded(requestId: "r"), as: UTF8.self).contains("\"battery\":null"))
        status.battery = .init(level: 1, charging: false)
        #expect(!String(decoding: ServerMessage.status(status).encoded(requestId: "r"), as: UTF8.self).contains("null"))
    }
}
