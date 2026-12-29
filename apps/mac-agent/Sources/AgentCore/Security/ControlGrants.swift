import Foundation

/// Liberações de controle dadas por Face ID. Vivem só na memória: reiniciar o agente bloqueia tudo.
struct ControlGrants {
    /// Sem mover, clicar ou digitar por este tempo, o controle bloqueia.
    static let idleLimit: TimeInterval = 10 * 60
    /// Por quanto tempo uma queda de conexão não pede o Face ID de novo.
    static let detachedLimit: TimeInterval = 2 * 60

    private struct Grant {
        let secret: Data
        var lastUsed: Date
        var detachedAt: Date?

        func isValid(at now: Date) -> Bool {
            now.timeIntervalSince(lastUsed) < ControlGrants.idleLimit
                && detachedAt.map { now.timeIntervalSince($0) < ControlGrants.detachedLimit } ?? true
        }
    }

    private var grants: [UUID: Grant] = [:]

    var devices: Set<UUID> { Set(grants.keys) }

    /// O segredo fica na memória do app. Ter só o token do pareamento não basta para retomar.
    mutating func issue(for device: UUID, now: Date) -> Data {
        let secret = Authenticator.randomBytes(32)
        grants[device] = Grant(secret: secret, lastUsed: now)
        return secret
    }

    func isValid(_ secret: Data?, for device: UUID, now: Date) -> Bool {
        guard let secret, let grant = grants[device], grant.isValid(at: now) else { return false }
        return constantTimeEquals(secret, grant.secret)
    }

    mutating func use(for device: UUID, now: Date) { grants[device]?.lastUsed = now }
    mutating func attach(_ device: UUID) { grants[device]?.detachedAt = nil }
    mutating func detach(_ device: UUID, now: Date) { grants[device]?.detachedAt = now }
    mutating func remove(_ device: UUID) { grants[device] = nil }
    mutating func removeExpired(now: Date) { grants = grants.filter { $0.value.isValid(at: now) } }
}
