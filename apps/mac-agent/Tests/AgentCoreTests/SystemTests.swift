import Foundation
import Testing
@testable import AgentCore

@MainActor
struct SystemTests {
    private func user(_ capability: Capability? = nil) -> (f: Fixture, client: Client, device: PairedDevice) {
        let f = Fixture()
        let (client, device, _) = f.unlockedClient()
        if let capability { f.agent.setCapability(capability, enabled: true, for: device.id) }
        client.received.removeAll()
        return (f, client, device)
    }

    // MARK: Som

    @Test func reportsSoundOnlyWhileWatching() {
        let (f, client, _) = user()
        f.sound.setVolume(0.2)
        #expect(client.received.isEmpty)
        client.send("sound.watch", ["active": true])
        client.send("sound.volume", ["level": 0.7])
        client.send("sound.mute", ["muted": true])
        #expect(client.received.count == 3)
        #expect(client.received.last == .sound(SoundState(volume: 0.7, isMuted: true, output: "Alto-falantes")))
        client.send("sound.watch", ["active": false])
        f.sound.setVolume(0.1)
        #expect(client.received.count == 3)
    }

    @Test func soundStopsWithTheLock() {
        let (f, client, device) = user()
        client.send("sound.watch", ["active": true])
        f.agent.lock(device.id)
        client.received.removeAll()
        f.sound.setVolume(0.1)
        client.send("sound.volume", ["level": 1])
        #expect(client.received == [.error(.controlLocked)])
        #expect(f.sound.state.volume == 0.1)
    }

    @Test func mediaKeysNeedAccessibilityButVolumeDoesNot() {
        let (f, client, _) = user()
        f.mouse.isTrusted = false
        client.send("sound.media", ["key": "next"])
        client.send("sound.volume", ["level": 0.3])
        #expect(client.received == [.error(.accessibilityRequired)])
        #expect(f.sound.keys.isEmpty)
        #expect(f.sound.state.volume == 0.3)
    }

    @Test func readsWhatThePlayersAnnounce() {
        let playing = SoundController.media(app: "Spotify", info: ["Player State": "Playing", "Name": "Canção", "Artist": ""])
        #expect(playing == .init(app: "Spotify", title: "Canção", artist: nil, isPlaying: true))
        #expect(SoundController.media(app: "Música", info: ["Player State": "Stopped", "Name": "Canção"]) == nil)
        #expect(SoundController.media(app: "Música", info: [:]) == nil)
    }

    // MARK: Ações

    @Test func actionsNeedTheKeyboardPermissionAndFaceID() {
        let (f, client, device) = user()
        client.send("system.act", ["action": "lock"])
        #expect(client.received == [.done])
        f.system.works = false
        client.send("system.act", ["action": "sleep"])
        #expect(client.received.last == .error(.actionFailed))
        f.agent.setCapability(.keyboard, enabled: false, for: device.id)
        client.send("system.act", ["action": "brightnessUp"])
        #expect(client.received.last == .error(.permissionDenied))
        f.agent.setCapability(.keyboard, enabled: true, for: device.id)
        f.agent.lock(device.id)
        client.send("system.act", ["action": "brightnessUp"])
        #expect(client.received.last == .error(.controlLocked))
        #expect(f.system.actions == [.lock, .sleep])
    }

    @Test func lockingUsesTheMacShortcut() {
        let keyboard = FakeKeyboard()
        #expect(SystemActions(keyboard: keyboard).perform(.lock))
        #expect(keyboard.actions == ["command+control+character(\"q\")"])
    }

    // MARK: Aplicativos

    @Test func opensAndQuitsApps() async {
        let (f, client, _) = user()
        client.send("apps.open", ["id": "notas"])
        #expect(await client.wait { $0 == .done })
        client.send("apps.quit", ["id": "outro"])
        #expect(await client.wait { $0 == .error(.appStillOpen) })
        client.send("apps.icon", ["id": "outro"])
        #expect(client.received.last == .error(.appUnavailable))
        #expect(f.apps.actions == ["abrir notas", "fechar outro"])
    }

    @Test func anAnswerDoesNotArriveAfterTheLock() async {
        let (f, client, device) = user()
        f.apps.meanwhile = { f.agent.lock(device.id) }
        client.send("apps.open", ["id": "notas"])
        #expect(await client.wait { $0 == .error(.controlLocked) })
        #expect(!client.received.contains(.done))
    }

    @Test func listsRealAppsWithoutThisOne() async {
        let catalog = AppCatalog()
        let apps = await catalog.installed()
        #expect(apps.contains { $0.id == "com.apple.calculator" })
        #expect(apps.contains { $0.id == "com.apple.Safari" })
        #expect(Set(apps.map(\.id)).count == apps.count)
        #expect(catalog.icon(of: "com.apple.calculator")?.prefix(4) == Data([0x89, 0x50, 0x4e, 0x47]))
        #expect(catalog.icon(of: "nao.existe") == nil)
        #expect(await catalog.quit("com.apple.finder") == false)
    }

    // MARK: Arquivos

    @Test func filesAreOffUntilTheOwnerTurnsThemOn() {
        let (_, client, _) = user()
        client.send("files.folders")
        client.send("files.list", ["folder": "documents", "path": ""])
        client.send("files.open", ["folder": "documents", "path": "a.txt"])
        #expect(client.received == [.error(.permissionDenied), .error(.permissionDenied), .error(.permissionDenied)])
    }

    private func write(_ text: String, _ path: String, in folder: URL) throws {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test func listsFoldersFirstAndSkipsHiddenOnes() async throws {
        let (f, client, _) = user(.files)
        try write("oi", "Documents/b10.txt", in: f.folder)
        try write("oi", "Documents/b9.txt", in: f.folder)
        try write("oi", "Documents/.segredo", in: f.folder)
        try write("oi", "Documents/zeta/a.txt", in: f.folder)
        try write("oi", "Documents/App.app/Contents/Info.plist", in: f.folder)
        client.send("files.list", ["folder": "documents", "path": ""])
        #expect(await client.wait { if case .files = $0 { true } else { false } })
        guard case .files(let listing) = client.received.last else { return }
        #expect(listing.entries.map(\.name) == ["zeta", "App.app", "b9.txt", "b10.txt"])
        #expect(listing.entries.map(\.kind) == [.folder, .package, .file, .file])
        #expect(listing.entries.last?.size == 2)
        try FileManager.default.removeItem(at: f.folder)
    }

    @Test(arguments: ["../fora.txt", "zeta/../../fora.txt", "/etc/passwd", ".segredo", "atalho/fora.txt", "atalho", "//", "arquivo\u{0}"])
    func neverLeavesTheFolder(_ path: String) async throws {
        let (f, client, _) = user(.files)
        try write("não", "fora.txt", in: f.folder)
        try write("não", "Documents/.segredo", in: f.folder)
        try FileManager.default.createSymbolicLink(at: f.folder.appending(path: "Documents/atalho"), withDestinationURL: f.folder)
        for command in ["files.open", "files.list"] {
            client.received.removeAll()
            client.send(command, ["folder": "documents", "path": path])
            #expect(await client.wait { $0 == .error(.fileUnavailable) })
        }
        #expect(client.received.filter(\.isBinary).isEmpty)
        try FileManager.default.removeItem(at: f.folder)
    }

    @Test func thePersonalFolderKeepsTheLibraryClosed() async throws {
        let (f, client, _) = user(.files)
        try write("não", "Library/Keychains/senhas.db", in: f.folder)
        try write("não", ".ssh/id", in: f.folder)
        try write("sim", "Pictures/foto.png", in: f.folder)
        try FileManager.default.createSymbolicLink(
            at: f.folder.appending(path: "Pictures/atalho"), withDestinationURL: f.folder.appending(path: "Library")
        )
        for path in ["Library", "library/Keychains", "LIBRARY/Keychains/senhas.db", ".ssh/id", "Pictures/atalho/Keychains"] {
            for command in ["files.open", "files.list"] {
                client.received.removeAll()
                client.send(command, ["folder": "home", "path": path])
                #expect(await client.wait { $0 == .error(.fileUnavailable) }, "\(command) \(path)")
            }
        }
        client.received.removeAll()
        client.send("files.open", ["folder": "home", "path": "Pictures/foto.png"])
        #expect(await client.wait(\.isBinary))
        client.send("files.list", ["folder": "home", "path": ""])
        #expect(await client.wait { if case .files = $0 { true } else { false } })
        for case .files(let listing) in client.received { #expect(listing.entries.map(\.name) == ["Pictures"]) }
        try FileManager.default.removeItem(at: f.folder)
    }

    @Test func sendsAFileWithoutPassingTheWindow() async throws {
        let (f, client, _) = user(.files)
        let content = Data((0..<1_300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try write("", "Documents/a.png", in: f.folder)
        try content.write(to: f.folder.appending(path: "Documents/a.png"))
        client.send("files.open", ["folder": "documents", "path": "a.png"])
        #expect(await client.wait(\.isBinary))
        guard case .fileOpened(let id, let name, let size, let type) = client.received.first else {
            Issue.record("não abriu")
            return
        }
        #expect(name == "a.png" && size == content.count && type == "image/png")
        func got() -> Data { client.received.reduce(into: Data()) { if case .fileChunk(_, let data) = $1 { $0 += data } } }
        try? await Task.sleep(for: .milliseconds(200))
        #expect(got().count == FileTransfer.window)
        for _ in 0..<200 where got().count < content.count {
            client.send("files.received", ["id": Int(id), "bytes": FileTransfer.chunk])
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(got() == content)
        try FileManager.default.removeItem(at: f.folder)
    }

    @Test(arguments: ["bloqueio", "permissão", "cancelar"])
    func aTransferStops(_ reason: String) async throws {
        let (f, client, device) = user(.files)
        try write("", "Documents/a.bin", in: f.folder)
        try Data(count: 2_000_000).write(to: f.folder.appending(path: "Documents/a.bin"))
        client.send("files.open", ["folder": "documents", "path": "a.bin"])
        #expect(await client.wait(\.isBinary))
        guard case .fileOpened(let id, _, _, _) = client.received.first else {
            Issue.record("não abriu")
            return
        }
        switch reason {
        case "bloqueio": f.agent.lock(device.id)
        case "permissão": f.agent.setCapability(.files, enabled: false, for: device.id)
        default: client.send("files.cancel")
        }
        client.received.removeAll()
        client.send("files.received", ["id": Int(id), "bytes": FileTransfer.window])
        try? await Task.sleep(for: .milliseconds(150))
        #expect(client.received.filter(\.isBinary).isEmpty)
        try FileManager.default.removeItem(at: f.folder)
    }

    @Test func refusesFoldersThatAreTooBroadOrFromTheSystem() throws {
        let home = URL(filePath: "/Users/alguem")
        let defaults = UserDefaults(suiteName: "remote-mac-tests-\(UUID().uuidString)")!
        let folders = SharedFolders(defaults: defaults, home: home)
        for path in ["/", "/Users"] {
            #expect(throws: SharedFolders.Refusal.tooBroad) { try folders.add(URL(filePath: path)) }
        }
        for path in ["/Users/alguem/Library/Mail", "/Users/alguem/.ssh", "/System/Library", "/etc"] {
            #expect(throws: SharedFolders.Refusal.system) { try folders.add(URL(filePath: path)) }
        }
        try folders.add(URL(filePath: "/Users/alguem/Fotos"))
        folders.remove("desktop")
        let reopened = SharedFolders(defaults: defaults, home: home)
        #expect(reopened.folders.map(\.name) == ["Pasta pessoal", "Documents", "Downloads", "Fotos"])
        folders.remove("home")
        try folders.add(home)
        #expect(folders.folders.first?.id == "home")
    }

    @Test func filePacketLayout() {
        #expect(ServerMessage.fileChunk(id: 258, Data([9])).encoded(requestId: "") == Data([3, 0, 0, 1, 2, 9]))
    }
}
