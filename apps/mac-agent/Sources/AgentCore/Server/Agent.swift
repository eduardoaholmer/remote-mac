import Foundation
import Observation
import os

/// Estado central do agente: dispositivos, pareamento e sessões abertas.
@MainActor
@Observable
package final class Agent {
    private static let statusInterval: TimeInterval = 30
    private static let maxSessions = 8
    package static let enrollmentLifetime: TimeInterval = 120

    package private(set) var devices: [PairedDevice] = []
    package private(set) var connectedDeviceIDs: Set<UUID> = []
    package private(set) var status: SystemStatus
    package private(set) var storageError: String?
    package var pairingCode: PairingManager.Code? { pairing.current }
    /// Aparelho que pode cadastrar o Face ID agora, autorizado no menu do Mac.
    package private(set) var enrollment: (deviceID: UUID, expiresAt: Date)?
    package var unlockedDeviceIDs: Set<UUID> { grants.devices }
    /// Aparelhos com um shell aberto agora, mesmo sem ninguém olhando.
    package var terminalDeviceIDs: Set<UUID> { Set(terminals.keys) }

    /// Páginas autorizadas a abrir conexão e a usar passkeys. Impede que outro site aberto no
    /// navegador fale com o agente.
    @ObservationIgnored package var allowedOrigins: Set<String>

    @ObservationIgnored let mac: MacServices
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored private let statusProvider: any StatusProviding
    @ObservationIgnored private let store: any SecretStore
    @ObservationIgnored private var sessions: [UUID: ClientSession] = [:]
    @ObservationIgnored private var lastBroadcast = Date.distantPast
    @ObservationIgnored private let logger = Logger(subsystem: "app.remotemac.agent", category: "security")
    private var terminals: [UUID: TerminalSession] = [:]
    private var pairing = PairingManager()
    private var grants = ControlGrants()

    package init(
        store: any SecretStore,
        mac: MacServices,
        statusProvider: any StatusProviding,
        allowedOrigins: Set<String> = [],
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.mac = mac
        self.statusProvider = statusProvider
        self.allowedOrigins = allowedOrigins
        self.now = now
        status = statusProvider.current()
        do {
            if let data = try store.load() {
                devices = try JSONDecoder().decode([PairedDevice].self, from: data)
            }
        } catch {
            storageError = "Não consegui ler os dispositivos do Keychain. \(error)"
            log("Falha ao ler o Keychain")
        }
        mac.sound.onChange = { [weak self] in self?.sessions.values.forEach { $0.soundChanged() } }
        mac.apps.onChange = { [weak self] in self?.sessions.values.forEach { $0.appsChanged() } }
    }

    // MARK: Ações do dono do Mac

    package func startPairing() { _ = pairing.generate(now: now()) }
    package func cancelPairing() { pairing.cancel() }

    package func revoke(_ id: UUID) {
        endTerminal(of: id)
        devices.removeAll { $0.id == id }
        grants.remove(id)
        if enrollment?.deviceID == id { enrollment = nil }
        save()
        log("Dispositivo removido")
        for session in sessions.values where session.deviceID == id { session.finish(.revoked) }
    }

    package func setCapability(_ capability: Capability, enabled: Bool, for id: UUID) {
        guard let index = devices.firstIndex(where: { $0.id == id }) else { return }
        if enabled { devices[index].capabilities.insert(capability) } else { devices[index].capabilities.remove(capability) }
        save()
        if capability == .terminal, !enabled { endTerminal(of: id) }
        log("Permissão \(capability.rawValue) \(enabled ? "ligada" : "desligada")")
        for session in sessions.values where session.deviceID == id { session.capabilitiesChanged() }
    }

    package func startEnrollment(for id: UUID) {
        guard devices.contains(where: { $0.id == id }) else { return }
        enrollment = (id, now().addingTimeInterval(Self.enrollmentLifetime))
        log("Cadastro de Face ID autorizado")
        refreshControl()
    }

    package func cancelEnrollment() {
        enrollment = nil
        refreshControl()
    }

    /// Volta a exigir o Face ID.
    package func lock(_ id: UUID) {
        grants.remove(id)
        log("Controle bloqueado")
        refreshControl()
    }

    package func isAllowed(_ capability: Capability, for id: UUID) -> Bool {
        capabilities(of: id).contains(capability)
    }

    func capabilities(of id: UUID) -> Set<Capability> {
        devices.first { $0.id == id }?.capabilities ?? []
    }

    // MARK: Terminal

    /// Um shell por aparelho. Devolve nil se o Mac não conseguiu abrir.
    func openTerminal(
        for device: UUID, viewer: UUID, size: TerminalSize, onEvent: @escaping (TerminalEvent) -> Void
    ) -> TerminalSession? {
        if let open = terminals[device] {
            log("Terminal retomado")
            open.attach(viewer, isResumed: true, size: size, now: now(), onEvent: onEvent)
            return open
        }
        let session = TerminalSession(size, launcher: mac.shell, now: now()) { [weak self] reason in
            self?.terminals[device] = nil
            self?.log("Terminal encerrado: \(reason.rawValue)")
        }
        guard let session else {
            log("Terminal não abriu")
            return nil
        }
        terminals[device] = session
        log("Terminal aberto")
        session.attach(viewer, isResumed: false, size: size, now: now(), onEvent: onEvent)
        return session
    }

    package func endTerminal(of device: UUID) { terminals[device]?.end(.closed) }

    // MARK: Sessões

    func add(_ session: ClientSession) {
        sessions[session.id] = session
        session.start()
    }

    func remove(_ session: ClientSession) {
        sessions[session.id] = nil
        let deviceID = session.deviceID
        let heldControl = session.isUnlocked
        session.transportClosed()
        if let deviceID, heldControl, !sessions.values.contains(where: { $0.deviceID == deviceID && $0.isUnlocked }) {
            grants.detach(deviceID, now: now())
        }
        refreshConnected()
    }

    func sessionAuthenticated() {
        status = statusProvider.current()
        // A sessão muda de fase antes de avisar, então já conta como conectada.
        refreshConnected()
    }

    /// Chamado a cada poucos segundos: prazos vencidos e mudanças de estado do Mac.
    package func tick() {
        let time = now()
        if let code = pairing.current, time >= code.expiresAt { pairing.cancel() }
        if let enrollment, time >= enrollment.expiresAt { self.enrollment = nil }
        grants.removeExpired(now: time)
        for terminal in terminals.values where time.timeIntervalSince(terminal.lastUsed) >= TerminalSession.idleLimit {
            terminal.end(.idle)
        }
        sessions.values.forEach { $0.checkTimeouts() }
        refreshControl()

        var fresh = statusProvider.current()
        let uptime = fresh.uptimeSeconds
        fresh.uptimeSeconds = status.uptimeSeconds
        let changed = fresh != status
        guard changed || time.timeIntervalSince(lastBroadcast) >= Self.statusInterval else { return }
        fresh.uptimeSeconds = uptime
        status = fresh
        lastBroadcast = time
        sessions.values.forEach { $0.push(status) }
    }

    // MARK: Autenticação

    func pair(code: String, deviceName: String) -> Result<PairedDevice, ProtocolError> {
        switch pairing.verify(code, now: now()) {
        case .unavailable:
            log("Pareamento recusado: nenhum código ativo")
            return .failure(ProtocolError(code: .pairingUnavailable, requestId: nil))
        case .wrongCode:
            log("Pareamento recusado: código incorreto")
            return .failure(ProtocolError(code: .pairingCodeInvalid, requestId: nil))
        case .accepted:
            let device = PairedDevice(
                id: UUID(), name: deviceName, token: Authenticator.randomBytes(32),
                pairedAt: now(), lastSeenAt: now(), capabilities: Capability.granted
            )
            devices.append(device)
            save()
            log("Dispositivo pareado")
            return .success(device)
        }
    }

    func authenticate(deviceID: UUID, proof: Data, nonce: Data) -> Bool {
        guard let index = devices.firstIndex(where: { $0.id == deviceID }),
              Authenticator.isValid(proof, token: devices[index].token, nonce: nonce)
        else {
            log("Autenticação recusada")
            return false
        }
        devices[index].lastSeenAt = now()
        save()
        log("Dispositivo autenticado")
        return true
    }

    // MARK: Face ID

    func isEnrolling(_ id: UUID) -> Bool {
        enrollment.map { $0.deviceID == id && now() < $0.expiresAt } ?? false
    }

    func passkey(of id: UUID) -> Passkey? { devices.first { $0.id == id }?.passkey }

    func enroll(_ id: UUID, clientData: Data, attestation: Data, challenge: Data) -> Bool {
        guard isEnrolling(id), let index = devices.firstIndex(where: { $0.id == id }) else { return false }
        do throws(PasskeyVerifier.Failure) {
            devices[index].passkey = try PasskeyVerifier.register(
                clientData: clientData, attestation: attestation, challenge: challenge, origins: allowedOrigins
            )
        } catch {
            log("Cadastro de Face ID recusado: \(error)")
            return false
        }
        enrollment = nil
        grants.remove(id)
        save()
        log("Face ID cadastrado")
        return true
    }

    /// Devolve o segredo da liberação, ou nil se a resposta não for válida.
    func unlock(_ id: UUID, clientData: Data, authenticatorData: Data, signature: Data, challenge: Data) -> Data? {
        guard let passkey = passkey(of: id) else { return nil }
        do throws(PasskeyVerifier.Failure) {
            try PasskeyVerifier.verify(
                clientData: clientData, authenticatorData: authenticatorData, signature: signature,
                passkey: passkey, challenge: challenge, origins: allowedOrigins
            )
        } catch {
            log("Face ID recusado: \(error)")
            return nil
        }
        log("Controle liberado")
        return grants.issue(for: id, now: now())
    }

    func holdsControl(_ id: UUID, grant: Data?) -> Bool { grants.isValid(grant, for: id, now: now()) }
    func controlResumed(_ id: UUID) { grants.attach(id) }
    func controlUsed(_ id: UUID) { grants.use(for: id, now: now()) }

    private func refreshControl() { sessions.values.forEach { $0.refreshControl() } }

    var acceptsConnections: Bool { sessions.count < Self.maxSessions }

    /// Textos fixos, sem nomes, códigos ou tokens.
    package func log(_ event: String) { logger.notice("\(event, privacy: .public)") }

    private func refreshConnected() {
        connectedDeviceIDs = Set(sessions.values.compactMap(\.deviceID))
    }

    private func save() {
        do {
            try store.save(JSONEncoder().encode(devices))
            storageError = nil
        } catch {
            storageError = "Não consegui gravar no Keychain. \(error)"
            log("Falha ao gravar no Keychain")
        }
    }
}
