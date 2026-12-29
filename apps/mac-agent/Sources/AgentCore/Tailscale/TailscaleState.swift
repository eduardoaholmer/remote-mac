import Foundation

package enum TailscaleState: Equatable, Sendable {
    case checking
    case notInstalled
    case signedOut
    /// Instalado e com conta, mas desligado.
    case stopped
    /// O certificado HTTPS precisa ser ligado uma vez no painel da conta.
    case httpsDisabled
    /// Já existe outra coisa publicada neste endereço. Não sobrescrevemos.
    case occupied(host: String)
    /// Funnel ligado: o endereço estaria aberto para a internet inteira.
    case exposed(host: String)
    case available(host: String)
    case serving(host: String)
    case failed(String)

    package var host: String? {
        switch self {
        case .occupied(let host), .exposed(let host), .available(let host), .serving(let host): host
        default: nil
        }
    }
}

/// Interpretação do que a CLI responde. Separada da execução para ser testável.
enum TailscaleParser {
    static let webTarget = "http://127.0.0.1:\(WebAppServer.defaultPort)"
    static let socketTarget = "http://127.0.0.1:\(WebSocketServer.defaultPort)"

    private struct Status: Decodable {
        struct Node: Decodable { let DNSName: String? }
        let BackendState: String
        let `Self`: Node?
        let CertDomains: [String]?
    }

    private struct Serve: Decodable {
        struct Site: Decodable { let Handlers: [String: Handler]? }
        struct Handler: Decodable { let Proxy: String? }
        let Web: [String: Site]?
        let AllowFunnel: [String: Bool]?
    }

    static func state(status: Data, serve: Data) -> TailscaleState {
        guard let status = try? JSONDecoder().decode(Status.self, from: status) else {
            return .failed("Resposta inesperada do Tailscale.")
        }
        if status.BackendState == "Stopped" { return .stopped }
        guard status.BackendState == "Running", let name = status.`Self`?.DNSName, !name.isEmpty else {
            return .signedOut
        }
        let host = name.hasSuffix(".") ? String(name.dropLast()) : name
        guard status.CertDomains?.contains(host) == true else { return .httpsDisabled }

        // Sem nada publicado, a CLI responde "{}".
        guard let config = try? JSONDecoder().decode(Serve.self, from: serve) else {
            return .failed("Não consegui ler a configuração do Tailscale Serve.")
        }
        let site = "\(host):443"
        if config.AllowFunnel?[site] == true { return .exposed(host: host) }
        let handlers = config.Web?[site]?.Handlers ?? [:]
        if handlers.isEmpty { return .available(host: host) }
        let ours = ["/": webTarget, "/ws": socketTarget]
        if handlers.contains(where: { ours[$0.key] == nil || ours[$0.key] != $0.value.Proxy }) {
            return .occupied(host: host)
        }
        return handlers.count == ours.count ? .serving(host: host) : .available(host: host)
    }
}
