import Foundation
import Testing
@testable import AgentCore

/// Servidores de verdade em portas livres, com cliente de verdade.
@MainActor
struct ServerTests {
    private func port(of state: () -> ServerState) async throws -> UInt16 {
        for _ in 0..<200 {
            if case .running(let port) = state() { return port }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw CancellationError()
    }

    private func open(_ port: UInt16, origin: String?) -> URLSessionWebSocketTask {
        var request = URLRequest(url: URL(string: "ws://127.0.0.1:\(port)/")!)
        request.setValue(origin, forHTTPHeaderField: "Origin")
        let task = URLSession.shared.webSocketTask(with: request)
        task.resume()
        return task
    }

    private func next(_ task: URLSessionWebSocketTask) async throws -> [String: Any] {
        guard case .string(let text) = try await task.receive() else { throw CancellationError() }
        return try JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
    }

    @Test(.timeLimit(.minutes(1))) func pairsAndMovesOverARealSocket() async throws {
        let f = Fixture()
        let server = WebSocketServer(agent: f.agent)
        server.start(port: 0)
        defer { server.stop() }
        let task = open(try await port { server.state }, origin: FakeAuthenticator.origin)
        #expect(try await next(task)["type"] as? String == "auth.challenge")

        f.agent.startPairing()
        try await task.send(.string(#"{"version":1,"type":"pair.request","requestId":"p","payload":{"code":"\#(f.agent.pairingCode!.digits)","deviceName":"iPhone"}}"#))
        #expect(try await next(task)["type"] as? String == "pair.accepted")
        #expect(try await next(task)["type"] as? String == "auth.accepted")
        #expect(try await next(task)["type"] as? String == "system.status")
        #expect(try await next(task)["type"] as? String == "control.state")

        func ask(_ type: String, _ payload: [String: String]) async throws {
            let message: [String: Any] = ["version": 1, "type": type, "requestId": "k", "payload": payload]
            try await task.send(.string(String(decoding: JSONSerialization.data(withJSONObject: message), as: UTF8.self)))
        }
        func control() async throws -> (state: String?, challenge: Data?) {
            let payload = try await next(task)["payload"] as? [String: String]
            return (payload?["state"], payload?["challenge"].flatMap { Data(base64URL: $0) })
        }
        let authenticator = FakeAuthenticator()
        f.agent.startEnrollment(for: f.agent.devices[0].id)
        try await ask("control.enroll", authenticator.create(challenge: try #require(try await control().challenge)))
        try await ask("control.unlock", authenticator.get(challenge: try #require(try await control().challenge)))
        #expect(try await control().state == "unlocked")

        try await task.send(.string(#"{"version":1,"type":"input.mouse.move","requestId":"m","payload":{"deltaX":7,"deltaY":2}}"#))
        try await task.send(.string(#"{"version":1,"type":"heartbeat.ping","requestId":"h","payload":{}}"#))
        let pong = try await next(task)
        #expect(pong["type"] as? String == "heartbeat.pong")
        #expect(pong["requestId"] as? String == "h")
        #expect(f.mouse.moves == [CGVector(dx: 7, dy: 2)])

        task.cancel(with: .normalClosure, reason: nil)
        for _ in 0..<200 where !f.agent.connectedDeviceIDs.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(f.agent.connectedDeviceIDs.isEmpty)
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["https://mal.test", nil]) func refusesOtherOrigins(_ origin: String?) async throws {
        let server = WebSocketServer(agent: Fixture().agent)
        server.start(port: 0)
        defer { server.stop() }
        let task = open(try await port { server.state }, origin: origin)
        await #expect(throws: (any Error).self) { _ = try await task.receive() }
    }

    @Test func webAppServesOnlyListedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("oi".utf8).write(to: root.appending(path: "index.html"))
        try Data("x".utf8).write(to: root.appending(path: "segredo.env"))
        let assets = WebAppServer.loadAssets(from: root)
        func get(_ line: String) -> String {
            String(decoding: WebAppServer.response(to: Data("\(line)\r\n\r\n".utf8), assets: assets), as: UTF8.self)
        }
        #expect(get("GET / HTTP/1.1").hasPrefix("HTTP/1.1 200"))
        #expect(get("GET /?a=1 HTTP/1.1").hasSuffix("oi"))
        #expect(!get("HEAD / HTTP/1.1").hasSuffix("oi"))
        for path in ["/segredo.env", "/../index.html", "/%2e%2e/etc/passwd", "//etc/passwd"] {
            #expect(get("GET \(path) HTTP/1.1").hasPrefix("HTTP/1.1 404"))
        }
        #expect(get("POST / HTTP/1.1").hasPrefix("HTTP/1.1 405"))
    }
}
