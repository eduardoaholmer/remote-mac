import AppKit

package struct AppInfo: Encodable, Equatable, Sendable {
    let id: String
    let name: String
}

package struct RunningApps: Encodable, Equatable, Sendable {
    var apps: [AppInfo]
    var activeId: String?
}

@MainActor
package protocol AppControlling: AnyObject {
    var running: RunningApps { get }
    var onChange: (() -> Void)? { get set }
    func installed() async -> [AppInfo]
    /// PNG de 96 por 96, ou nil se o aplicativo não existe.
    func icon(of id: String) -> Data?
    /// Abre, ou traz para a frente se já estiver aberto.
    func open(_ id: String) async -> Bool
    /// Pede para fechar, como Comando Q. Devolve false se ele continuar aberto.
    func quit(_ id: String) async -> Bool
}

/// Só abre o que está nas pastas de aplicativos ou já está rodando. O iPhone manda um
/// identificador, nunca um caminho.
@MainActor
package final class AppCatalog: AppControlling {
    private static let finder = "com.apple.finder"
    private nonisolated static let folders = [
        "/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
        "/System/Volumes/Preboot/Cryptexes/App/System/Applications", NSHomeDirectory() + "/Applications",
    ]
    private static let quitTimeout = 4.0

    package var onChange: (() -> Void)?
    private var locations: [String: URL] = [:]

    package init() {
        let names = [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
        ]
        for name in names {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.onChange?() }
            }
        }
    }

    package var running: RunningApps {
        let apps = regularApps.compactMap { app in
            app.bundleIdentifier.map { AppInfo(id: $0, name: app.localizedName ?? $0) }
        }
        return RunningApps(apps: apps, activeId: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    package func installed() async -> [AppInfo] {
        let found = await Self.scan()
        locations = Dictionary(found.map { ($0.info.id, $0.url) }) { first, _ in first }
        var seen: Set<String> = []
        return found.map(\.info).filter { seen.insert($0.id).inserted }
    }

    package func icon(of id: String) -> Data? {
        guard let url = location(of: id) else { return nil }
        let side = 96
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        return bitmap.representation(using: .png, properties: [:])
    }

    package func open(_ id: String) async -> Bool {
        if location(of: id) == nil { _ = await installed() }
        guard let url = location(of: id) else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        return (try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)) != nil
    }

    package func quit(_ id: String) async -> Bool {
        let apps = regularApps.filter { $0.bundleIdentifier == id }
        guard id != Self.finder, !apps.isEmpty else { return false }
        apps.forEach { $0.terminate() }
        let deadline = Date.now.addingTimeInterval(Self.quitTimeout)
        while Date.now < deadline {
            if apps.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(for: .milliseconds(150))
        }
        return false
    }

    private var regularApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
    }

    private func location(of id: String) -> URL? {
        locations[id] ?? regularApps.first { $0.bundleIdentifier == id }?.bundleURL
    }

    @concurrent
    private static func scan() async -> [(info: AppInfo, url: URL)] {
        let manager = FileManager.default
        let own = Bundle.main.bundleIdentifier
        return folders.flatMap { folder -> [(info: AppInfo, url: URL)] in
            let names = (try? manager.contentsOfDirectory(atPath: folder)) ?? []
            return names.filter { $0.hasSuffix(".app") && !$0.hasPrefix(".") }.compactMap { file in
                let url = URL(filePath: folder).appending(path: file)
                guard let id = Bundle(url: url)?.bundleIdentifier, id != own else { return nil }
                let shown = manager.displayName(atPath: url.path)
                return (AppInfo(id: id, name: shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown), url)
            }
        }
    }
}
