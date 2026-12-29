import Foundation
import Network
import Observation

/// Entrega os arquivos da PWA. Só responde GET e HEAD de uma lista montada na partida,
/// então nenhum caminho pedido chega ao disco.
@MainActor
@Observable
package final class WebAppServer {
    package nonisolated static let defaultPort: UInt16 = 8765

    struct Asset: Sendable, Equatable {
        let type: String
        let body: Data
    }

    package private(set) var state = ServerState.stopped
    @ObservationIgnored private let assets: [String: Asset]
    @ObservationIgnored private var listener: NWListener?

    package init(root: URL?) {
        assets = root.map(Self.loadAssets) ?? [:]
    }

    package func start(port: UInt16 = defaultPort) {
        guard assets["/"] != nil else {
            state = .failed("A interface web não está no pacote do app.")
            return
        }
        do {
            let listener = try Loopback.listener(port: port)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                MainActor.assumeIsolated {
                    if let next = ServerState(state, port: listener?.port?.rawValue) { self?.state = next }
                }
            }
            listener.newConnectionHandler = { [assets] in Self.serve($0, assets: assets) }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    package func stop() {
        listener?.cancel()
        listener = nil
    }

    private nonisolated static func serve(_ connection: NWConnection, assets: [String: Asset]) {
        connection.start(queue: .main)
        let timeout = DispatchWorkItem { connection.cancel() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)

        @Sendable func read(_ buffer: Data) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, done, error in
                let request = buffer + (data ?? Data())
                if request.range(of: Data("\r\n\r\n".utf8)) != nil {
                    connection.send(
                        content: response(to: request, assets: assets),
                        completion: .contentProcessed { _ in connection.cancel() }
                    )
                } else if done || error != nil || request.count > 8192 {
                    connection.cancel()
                } else {
                    read(request)
                }
            }
        }
        read(Data())
    }

    nonisolated static func response(to request: Data, assets: [String: Asset]) -> Data {
        let line = request.prefix { $0 != 13 }
        let parts = String(decoding: line, as: UTF8.self).split(separator: " ")
        guard parts.count == 3, parts[0] == "GET" || parts[0] == "HEAD" else {
            return render(status: "405 Method Not Allowed", asset: nil, path: "", head: false)
        }
        let path = String(parts[1].prefix { $0 != "?" })
        let asset = assets[path]
        return render(status: asset == nil ? "404 Not Found" : "200 OK", asset: asset, path: path, head: parts[0] == "HEAD")
    }

    private nonisolated static func render(status: String, asset: Asset?, path: String, head: Bool) -> Data {
        // Arquivos em /assets têm hash no nome e nunca mudam. O resto precisa ser revalidado.
        let cache = path.hasPrefix("/assets/") ? "public, max-age=31536000, immutable" : "no-cache"
        let headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(asset?.type ?? "text/plain; charset=utf-8")",
            "Content-Length: \(asset?.body.count ?? 0)",
            "Cache-Control: \(cache)",
            // O terminal desenha as cores com estilos embutidos. Ícones e arquivos abertos vêm pela conexão. Scripts continuam só os do próprio app.
            "Content-Security-Policy: default-src 'self'; style-src 'self' 'unsafe-inline'; "
                + "img-src 'self' data: blob:; media-src blob:; connect-src 'self' ws://127.0.0.1:\(WebSocketServer.defaultPort) "
                + "ws://localhost:\(WebSocketServer.defaultPort); object-src 'none'; base-uri 'none'; frame-ancestors 'none'",
            "X-Content-Type-Options: nosniff",
            "Referrer-Policy: no-referrer",
            "Connection: close",
        ]
        return Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8) + (head ? Data() : asset?.body ?? Data())
    }

    nonisolated static func loadAssets(from root: URL) -> [String: Asset] {
        let types = [
            "html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8",
            "css": "text/css; charset=utf-8", "svg": "image/svg+xml", "png": "image/png",
            "webmanifest": "application/manifest+json",
        ]
        let base = root.resolvingSymlinksInPath().path
        var assets: [String: Asset] = [:]
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        while let file = files?.nextObject() as? URL {
            guard let type = types[file.pathExtension], let body = try? Data(contentsOf: file) else { continue }
            let path = file.resolvingSymlinksInPath().path
            guard path.hasPrefix(base + "/") else { continue }
            assets[String(path.dropFirst(base.count))] = Asset(type: type, body: body)
        }
        assets["/"] = assets["/index.html"]
        return assets
    }
}
