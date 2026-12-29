import Darwin
import Foundation

/// Regras de uma conexão, sem rede: recebe bytes, devolve mensagens. Nada é executado antes
/// da autenticação, e cada comando confere a permissão do dispositivo no momento do uso.
/// Controlar o Mac exige também uma liberação por Face ID ainda válida.
@MainActor
final class ClientSession {
    static let authenticationTimeout: TimeInterval = 10
    static let idleTimeout: TimeInterval = 20

    private enum Phase { case waiting(nonce: Data), authenticated(UUID), closed }

    let id = UUID()
    private unowned let agent: Agent
    private let send: (ServerMessage, String) -> Void
    private let close: () -> Void
    private var phase: Phase
    private var control: ControlState?
    private var grant: Data?
    private var isDragging = false
    private var screen: (id: UUID, stream: any ScreenStream)?
    /// O shell pertence ao agente. Aqui fica só o acesso desta conexão a ele.
    private weak var terminal: TerminalSession?
    private var isWatchingSound = false
    private var isWatchingApps = false
    private var transfer: FileTransfer?
    private var transferCount: UInt32 = 0
    private var limiter = RateLimiter(perSecond: 200, burst: 400)
    private let openedAt: Date
    private var lastActivity: Date

    init(agent: Agent, send: @escaping (ServerMessage, String) -> Void, close: @escaping () -> Void) {
        self.agent = agent
        self.send = send
        self.close = close
        openedAt = agent.now()
        lastActivity = openedAt
        phase = .waiting(nonce: Authenticator.randomBytes(32))
    }

    var deviceID: UUID? {
        if case .authenticated(let id) = phase { id } else { nil }
    }

    var isUnlocked: Bool {
        guard let deviceID else { return false }
        return agent.holdsControl(deviceID, grant: grant)
    }

    func start() {
        guard case .waiting(let nonce) = phase else { return }
        send(.challenge(nonce: nonce), UUID().uuidString)
    }

    func receive(_ data: Data) {
        if case .closed = phase { return }
        lastActivity = agent.now()
        guard limiter.allow(now: lastActivity) else {
            agent.log("Conexão encerrada por excesso de mensagens")
            return finish(.rateLimited)
        }
        do throws(ProtocolError) {
            try handle(IncomingMessage.decode(data))
        } catch {
            send(.error(error.code), error.requestId ?? UUID().uuidString)
        }
    }

    /// Encerra conexões mudas: sem autenticar a tempo ou sem heartbeat.
    func checkTimeouts() {
        let now = agent.now()
        switch phase {
        case .waiting where now.timeIntervalSince(openedAt) > Self.authenticationTimeout: end()
        case .authenticated where now.timeIntervalSince(lastActivity) > Self.idleTimeout: end()
        default: break
        }
    }

    func push(_ status: SystemStatus) {
        guard deviceID != nil else { return }
        send(.status(status), UUID().uuidString)
    }

    /// Avisa o iPhone quando a situação do controle muda. O desafio só é trocado depois de usado.
    func refreshControl() {
        guard let deviceID else { return }
        if !isUnlocked { releaseEverything() }
        let next: ControlState
        if agent.isEnrolling(deviceID) {
            if case .enrolling = control { return }
            next = .enrolling(challenge: Authenticator.randomBytes(32))
        } else if let passkey = agent.passkey(of: deviceID) {
            if let grant, isUnlocked {
                next = .unlocked(grant: grant)
            } else {
                if case .locked(_, passkey.credentialID) = control { return }
                next = .locked(challenge: Authenticator.randomBytes(32), credentialID: passkey.credentialID)
            }
        } else {
            next = .unconfigured
        }
        guard next != control else { return }
        control = next
        send(.control(next), UUID().uuidString)
    }

    func finish(_ code: ErrorCode, requestId: String = UUID().uuidString) {
        send(.error(code), requestId)
        end()
    }

    func capabilitiesChanged() {
        guard let deviceID else { return }
        if !agent.isAllowed(.mouse, for: deviceID) { releaseDrag() }
        if !agent.isAllowed(.screen, for: deviceID) { stopScreen() }
        if !agent.isAllowed(.sound, for: deviceID) { isWatchingSound = false }
        if !agent.isAllowed(.apps, for: deviceID) { isWatchingApps = false }
        if !agent.isAllowed(.files, for: deviceID) { stopTransfer() }
        send(.capabilities(agent.capabilities(of: deviceID)), UUID().uuidString)
    }

    func soundChanged() {
        if isWatchingSound, canUse(.sound) { send(.sound(agent.mac.sound.state), UUID().uuidString) }
    }

    func appsChanged() {
        if isWatchingApps, canUse(.apps) { send(.runningApps(agent.mac.apps.running), UUID().uuidString) }
    }

    func transportClosed() {
        releaseEverything()
        phase = .closed
    }

    private func end() {
        releaseEverything()
        phase = .closed
        close()
    }

    private func handle(_ incoming: IncomingMessage) throws(ProtocolError) {
        let requestId = incoming.requestId
        func fail(_ code: ErrorCode) -> ProtocolError { ProtocolError(code: code, requestId: requestId) }

        switch phase {
        case .closed:
            return
        case .waiting(let nonce):
            switch incoming.message {
            case .pair(let code, let name):
                switch agent.pair(code: code, deviceName: name) {
                case .success(let device):
                    send(.paired(deviceID: device.id, token: device.token), requestId)
                    welcome(device.id, requestId: requestId)
                case .failure(let error):
                    throw fail(error.code)
                }
            case .authenticate(let deviceID, let proof, let grant):
                guard agent.authenticate(deviceID: deviceID, proof: proof, nonce: nonce) else {
                    return finish(.authFailed, requestId: requestId)
                }
                if agent.holdsControl(deviceID, grant: grant) {
                    self.grant = grant
                    agent.controlResumed(deviceID)
                }
                welcome(deviceID, requestId: requestId)
            case .ping, .getStatus, .enrollPasskey, .unlock, .lock, .moveMouse, .click, .scroll, .drag, .typeText,
                 .pressKey, .startScreen, .acknowledgeFrame, .stopScreen, .pointMouse,
                 .openTerminal, .typeInTerminal, .resizeTerminal, .acknowledgeTerminal, .leaveTerminal, .closeTerminal,
                 .watchSound, .setVolume, .setMuted, .pressMedia, .watchApps, .listApps, .getAppIcon, .openApp, .quitApp,
                 .listFolders, .listFiles, .openFile, .acknowledgeFile, .cancelFile, .act:
                throw fail(.notAuthenticated)
            }
        case .authenticated(let deviceID):
            switch incoming.message {
            case .pair, .authenticate:
                throw fail(.invalidMessage)
            case .ping:
                send(.pong, requestId)
            case .getStatus:
                send(.status(agent.status), requestId)
            case .enrollPasskey(let clientData, let attestation):
                guard case .enrolling(let challenge) = control else { throw fail(.controlDenied) }
                control = nil
                let accepted = agent.enroll(deviceID, clientData: clientData, attestation: attestation, challenge: challenge)
                if !accepted { send(.error(.controlDenied), requestId) }
                refreshControl()
            case .unlock(let clientData, let authenticatorData, let signature):
                guard case .locked(let challenge, _) = control else { throw fail(.controlDenied) }
                control = nil
                grant = agent.unlock(
                    deviceID, clientData: clientData, authenticatorData: authenticatorData,
                    signature: signature, challenge: challenge
                )
                if grant == nil { send(.error(.controlDenied), requestId) }
                refreshControl()
            case .lock:
                agent.lock(deviceID)
            case .moveMouse(let dx, let dy):
                try authorize(.mouse)
                agent.mac.mouse.move(dx: dx, dy: dy)
            case .pointMouse(let x, let y):
                try authorize(.mouse)
                agent.mac.mouse.point(x: x, y: y)
            case .click(let button, let count):
                try authorize(.mouse)
                agent.mac.mouse.click(button, count: count)
            case .scroll(let dx, let dy):
                try authorize(.mouse)
                agent.mac.mouse.scroll(dx: dx, dy: dy)
            case .drag(start: true):
                try authorize(.mouse)
                isDragging = true
                agent.mac.mouse.beginDrag()
            case .drag(start: false):
                // Soltar é sempre permitido: o contrário deixaria o botão preso.
                releaseDrag()
            case .typeText(let text):
                try authorize(.keyboard)
                agent.mac.keyboard.type(text)
            case .pressKey(let key, let modifiers):
                try authorize(.keyboard)
                guard agent.mac.keyboard.press(key, modifiers: modifiers) else { throw fail(.keyUnavailable) }
            case .startScreen(let quality):
                try authorizeAccess(.screen)
                guard agent.mac.screen.isPermitted else { throw fail(.screenRecordingRequired) }
                startScreen(quality)
            case .acknowledgeFrame(let sequence):
                screen?.stream.acknowledge(sequence)
            case .stopScreen:
                stopScreen()
            case .openTerminal(let size):
                try authorizeAccess(.terminal)
                guard openTerminal(size, for: deviceID) else { throw fail(.terminalUnavailable) }
            case .typeInTerminal(let text):
                try authorizeAccess(.terminal)
                if let terminal, terminal.isViewed(by: id) { terminal.write(text, now: agent.now()) }
            case .resizeTerminal(let size):
                try authorizeAccess(.terminal)
                if let terminal, terminal.isViewed(by: id) { terminal.resize(size) }
            case .acknowledgeTerminal(let bytes):
                terminal?.confirm(bytes, from: id)
            case .leaveTerminal:
                leaveTerminal()
            case .closeTerminal:
                try authorizeAccess(.terminal)
                agent.endTerminal(of: deviceID)
            case .watchSound(let active):
                if active { try authorizeAccess(.sound) }
                isWatchingSound = active
                soundChanged()
            case .setVolume(let level):
                try authorizeAccess(.sound)
                agent.mac.sound.setVolume(level)
            case .setMuted(let muted):
                try authorizeAccess(.sound)
                agent.mac.sound.setMuted(muted)
            case .pressMedia(let key):
                try authorize(.sound)
                agent.mac.sound.press(key)
            case .watchApps(let active):
                if active { try authorizeAccess(.apps) }
                isWatchingApps = active
                appsChanged()
            case .listApps:
                try authorizeAccess(.apps)
                answer(requestId, .apps) { [apps = agent.mac.apps] in .installedApps(await apps.installed()) }
            case .getAppIcon(let id):
                try authorizeAccess(.apps)
                guard let png = agent.mac.apps.icon(of: id) else { throw fail(.appUnavailable) }
                send(.appIcon(png), requestId)
            case .openApp(let id):
                try authorizeAccess(.apps)
                answer(requestId, .apps) { [apps = agent.mac.apps] in await apps.open(id) ? .done : .error(.appUnavailable) }
            case .quitApp(let id):
                try authorizeAccess(.apps)
                answer(requestId, .apps) { [apps = agent.mac.apps] in await apps.quit(id) ? .done : .error(.appStillOpen) }
            case .listFolders:
                try authorizeAccess(.files)
                send(.folders(agent.mac.folders.folders), requestId)
            case .listFiles(let folder, let path):
                try authorizeAccess(.files)
                guard let root = agent.mac.folders.root(folder) else { throw fail(.fileUnavailable) }
                answer(requestId, .files) {
                    do throws(ErrorCode) { return .files(try await FileReader.list(path, in: root)) } catch { return .error(error) }
                }
            case .openFile(let folder, let path):
                try authorizeAccess(.files)
                guard let root = agent.mac.folders.root(folder) else { throw fail(.fileUnavailable) }
                openFile(path, in: root, requestId: requestId)
            case .acknowledgeFile(let id, let bytes):
                guard let transfer, transfer.id == id else { return }
                // Uma transferência longa conta como uso, ou o bloqueio a cortaria no meio.
                try authorizeAccess(.files)
                transfer.confirm(bytes)
            case .cancelFile:
                stopTransfer()
            case .act(let action):
                // Quem tem o teclado já faz tudo isto por atalhos: não é um poder novo.
                try authorize(.keyboard)
                guard agent.mac.system.perform(action) else { throw fail(.actionFailed) }
                if action == .lock || action == .sleep { agent.log("Ação no Mac: \(action.rawValue)") }
                send(.done, requestId)
            }
        }

        func authorize(_ capability: Capability) throws(ProtocolError) {
            try authorizeAccess(capability)
            guard agent.mac.mouse.isTrusted else { throw fail(.accessibilityRequired) }
        }

        func authorizeAccess(_ capability: Capability) throws(ProtocolError) {
            guard let deviceID, agent.isAllowed(capability, for: deviceID) else { throw fail(.permissionDenied) }
            guard isUnlocked else {
                refreshControl()
                throw fail(.controlLocked)
            }
            agent.controlUsed(deviceID)
        }
    }

    /// O botão nunca pode ficar preso: solta se a conexão cair, o controle bloquear ou a permissão sair.
    private func releaseDrag() {
        guard isDragging else { return }
        isDragging = false
        agent.mac.mouse.endDrag()
    }

    private func startScreen(_ quality: ScreenQuality) {
        stopScreen()
        let id = UUID()
        let stream = agent.mac.screen.start(quality) { [weak self] event in
            // Eventos ainda na fila de uma transmissão já encerrada são ignorados.
            guard let self, screen?.id == id else { return }
            switch event {
            case .format(let format): send(.screenFormat(format), UUID().uuidString)
            case .frame(let frame): send(.screenFrame(frame), "")
            case .stats(let stats): send(.screenStats(stats), UUID().uuidString)
            case .failed:
                screen = nil
                send(.error(.screenUnavailable), UUID().uuidString)
            }
        }
        screen = (id, stream)
        agent.log("Tela aberta: \(quality.rawValue)")
    }

    private func stopScreen() {
        screen?.stream.stop()
        screen = nil
    }

    private func openTerminal(_ size: TerminalSize, for deviceID: UUID) -> Bool {
        terminal = agent.openTerminal(for: deviceID, viewer: id, size: size) { [weak self] event in
            guard let self else { return }
            switch event {
            case .opened(let isResumed, let history):
                send(.terminalOpened(isResumed: isResumed, historyBytes: history.count), UUID().uuidString)
                if !history.isEmpty { send(.terminalOutput(history), "") }
            case .output(let data): send(.terminalOutput(data), "")
            case .ended(let reason): send(.terminalEnded(reason), UUID().uuidString)
            }
        }
        return terminal != nil
    }

    private func leaveTerminal() {
        terminal?.detach(id)
        terminal = nil
    }

    private func canUse(_ capability: Capability) -> Bool {
        guard let deviceID else { return false }
        return agent.isAllowed(capability, for: deviceID) && isUnlocked
    }

    /// Para o que demora. A resposta só sai se o acesso ainda valer quando ela ficar pronta.
    private func answer(
        _ requestId: String, _ capability: Capability, _ work: @escaping @Sendable @MainActor () async -> ServerMessage
    ) {
        Task { [weak self] in
            let message = await work()
            guard let self else { return }
            send(canUse(capability) ? message : .error(.controlLocked), requestId)
        }
    }

    /// Um arquivo por vez: um pedido novo substitui o anterior.
    private func openFile(_ path: String, in root: FileRoot, requestId: String) {
        stopTransfer()
        transferCount += 1
        let id = transferCount
        Task { [weak self] in
            let file: OpenFile
            do throws(ErrorCode) { file = try await FileReader.open(path, in: root) } catch {
                self?.send(.error(error), requestId)
                return
            }
            guard let self, id == transferCount, canUse(.files) else {
                Darwin.close(file.descriptor)
                self?.send(.error(.fileUnavailable), requestId)
                return
            }
            agent.log("Arquivo enviado ao iPhone")
            send(.fileOpened(id: id, name: file.name, size: file.size, type: file.type), requestId)
            transfer = FileTransfer(id: id, file: file) { [weak self] event in
                guard let self, transfer?.id == id else { return }
                switch event {
                case .chunk(let data): send(.fileChunk(id: id, data), "")
                case .finished: transfer = nil
                case .failed:
                    transfer = nil
                    send(.error(.fileUnavailable), requestId)
                }
            }
        }
    }

    private func stopTransfer() {
        transferCount += 1
        transfer?.cancel()
        transfer = nil
    }

    private func releaseEverything() {
        isWatchingSound = false
        isWatchingApps = false
        stopTransfer()
        releaseDrag()
        stopScreen()
        leaveTerminal()
    }

    private func welcome(_ deviceID: UUID, requestId: String) {
        phase = .authenticated(deviceID)
        agent.sessionAuthenticated()
        let status = agent.status
        send(.authenticated(macName: status.macName, capabilities: agent.capabilities(of: deviceID)), requestId)
        send(.status(status), requestId)
        refreshControl()
    }
}
