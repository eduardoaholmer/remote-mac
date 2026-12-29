import Network

/// Os servidores só existem em 127.0.0.1. Quem está na rede não os alcança: o único
/// caminho de fora é o Tailscale Serve, que já entrega a conexão criptografada.
enum Loopback {
    static func listener(tcp: NWProtocolTCP.Options = .init(), port: UInt16, webSocket: NWProtocolWebSocket.Options? = nil) throws -> NWListener {
        let parameters = NWParameters(tls: nil, tcp: tcp)
        if let webSocket { parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0) }
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port) ?? .any)
        parameters.allowLocalEndpointReuse = true
        return try NWListener(using: parameters)
    }
}

package enum ServerState: Equatable, Sendable {
    case stopped
    case running(port: UInt16)
    case failed(String)

    init?(_ state: NWListener.State, port: UInt16?) {
        switch state {
        case .ready: self = .running(port: port ?? 0)
        case .failed(let error), .waiting(let error): self = .failed(error.localizedDescription)
        case .cancelled: self = .stopped
        default: return nil
        }
    }
}
