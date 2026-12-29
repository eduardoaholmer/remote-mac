import Foundation
import Network
import Observation

@MainActor
@Observable
package final class WebSocketServer {
    package nonisolated static let defaultPort: UInt16 = 8766
    private static let maxMessageSize = 16 * 1024
    private nonisolated static let acceptedHeader = "X-Remote-Mac-Protocol"

    package private(set) var state = ServerState.stopped
    @ObservationIgnored private let agent: Agent
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connections: [ObjectIdentifier: NWConnection] = [:]

    package init(agent: Agent) { self.agent = agent }

    package func start(port: UInt16 = defaultPort) {
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        options.maximumMessageSize = Self.maxMessageSize
        options.setClientRequestHandler(.main) { [weak self] _, headers in
            let origin = headers.first { $0.name.lowercased() == "origin" }?.value
            // O Tailscale marca assim o que chega da internet aberta, pelo Funnel.
            let isPublic = headers.contains { $0.name.lowercased() == "tailscale-funnel-request" }
            let accepted = MainActor.assumeIsolated { self?.accepts(origin: origin, isPublic: isPublic) ?? false }
            return NWProtocolWebSocket.Response(
                status: accepted ? .accept : .reject, subprotocol: nil,
                additionalHeaders: accepted ? [(name: Self.acceptedHeader, value: "\(protocolVersion)")] : nil
            )
        }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        do {
            let listener = try Loopback.listener(tcp: tcp, port: port, webSocket: options)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                MainActor.assumeIsolated {
                    if let next = ServerState(state, port: listener?.port?.rawValue) { self?.state = next }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    package func stop() {
        listener?.cancel()
        listener = nil
        connections.values.forEach { $0.cancel() }
    }

    private func accepts(origin: String?, isPublic: Bool) -> Bool {
        guard !isPublic else {
            agent.log("Conexão recusada: veio da internet aberta")
            return false
        }
        guard let origin, agent.allowedOrigins.contains(origin) else {
            agent.log("Conexão recusada: origem não autorizada")
            return false
        }
        return true
    }

    private func accept(_ connection: NWConnection) {
        guard agent.acceptsConnections else {
            agent.log("Conexão recusada: limite de conexões")
            return connection.cancel()
        }
        let session = ClientSession(
            agent: agent,
            send: { message, requestId in
                let context = NWConnection.ContentContext(
                    identifier: "message", metadata: [NWProtocolWebSocket.Metadata(opcode: message.isBinary ? .binary : .text)]
                )
                connection.send(
                    content: message.encoded(requestId: requestId), contentContext: context,
                    completion: .contentProcessed { _ in }
                )
            },
            close: {
                let metadata = NWProtocolWebSocket.Metadata(opcode: .close)
                metadata.closeCode = .protocolCode(.policyViolation)
                connection.send(
                    content: nil,
                    contentContext: NWConnection.ContentContext(identifier: "close", metadata: [metadata]),
                    completion: .contentProcessed { _ in connection.cancel() }
                )
            }
        )
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready:
                    // O sistema marca como pronta até a conexão que recusamos. Só segue quem
                    // recebeu o nosso cabeçalho de aceite.
                    if Self.wasAccepted(connection) { self?.agent.add(session) } else { connection.cancel() }
                case .failed: connection.cancel()
                case .cancelled:
                    self?.connections[ObjectIdentifier(connection)] = nil
                    self?.agent.remove(session)
                    connection.stateUpdateHandler = nil
                default: break
                }
            }
        }
        connections[ObjectIdentifier(connection)] = connection
        receive(on: connection, session: session)
        connection.start(queue: .main)
    }

    private static func wasAccepted(_ connection: NWConnection) -> Bool {
        let metadata = connection.metadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
        return metadata?.additionalServerHeaders?.contains { $0.0 == acceptedHeader } ?? false
    }

    private func receive(on connection: NWConnection, session: ClientSession) {
        connection.receiveMessage { [weak self] data, context, _, error in
            MainActor.assumeIsolated {
                let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                    as? NWProtocolWebSocket.Metadata
                if error != nil || metadata?.opcode == .close || (data == nil && metadata == nil) {
                    return connection.cancel()
                }
                if let data, metadata?.opcode == .text { session.receive(data) }
                self?.receive(on: connection, session: session)
            }
        }
    }
}
