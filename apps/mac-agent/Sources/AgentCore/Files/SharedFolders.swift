import Foundation
import Observation

package struct SharedFolder: Codable, Equatable, Identifiable, Sendable {
    package let id: String
    package let path: String
    package var url: URL { URL(filePath: path, directoryHint: .isDirectory) }
    package var name: String { id == "home" ? "Pasta pessoal" : FileManager.default.displayName(atPath: path) }
}

/// Uma pasta liberada e o que, dentro dela, continua fechado.
struct FileRoot: Sendable {
    let url: URL
    let excluded: URL
}

/// As pastas que o dono do Mac aceita mostrar. Fora delas, nada é listado nem lido. A Biblioteca,
/// com senhas, chaves e mensagens, fica fechada mesmo dentro da pasta pessoal.
@MainActor
@Observable
package final class SharedFolders {
    private static let key = "sharedFolders"
    package private(set) var folders: [SharedFolder]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let home: URL

    package init(defaults: UserDefaults = .standard, home: URL = .homeDirectory) {
        self.defaults = defaults
        self.home = home
        if let saved = defaults.data(forKey: Self.key), let folders = try? JSONDecoder().decode([SharedFolder].self, from: saved) {
            self.folders = folders
        } else {
            folders = [SharedFolder(id: "home", path: home.path)] + [("desktop", "Desktop"), ("documents", "Documents"), ("downloads", "Downloads")].map {
                SharedFolder(id: $0.0, path: home.appending(path: $0.1).path)
            }
        }
    }

    package enum Refusal: Error { case tooBroad, system }

    package func add(_ url: URL) throws(Refusal) {
        let folder = url.resolvingSymlinksInPath().path
        let home = home.resolvingSymlinksInPath().path
        if folder == home {
            guard !folders.contains(where: { $0.id == "home" }) else { return }
            folders.insert(SharedFolder(id: "home", path: folder), at: 0)
            return save()
        }
        // Acima da pasta pessoal estão o sistema e as contas de outras pessoas.
        guard !Self.contains(folder, home) else { throw .tooBroad }
        let isHidden = folder.split(separator: "/").contains { $0.hasPrefix(".") }
        guard !isHidden, !["\(home)/Library", "/Library", "/System", "/private", "/usr", "/bin", "/sbin", "/etc", "/var"]
            .contains(where: { Self.contains($0, folder) }) else { throw .system }
        guard !folders.contains(where: { $0.path == folder }) else { return }
        folders.append(SharedFolder(id: UUID().uuidString, path: folder))
        save()
    }

    func root(_ id: String) -> FileRoot? {
        folders.first { $0.id == id }.map { FileRoot(url: $0.url, excluded: home.appending(path: "Library")) }
    }

    package func remove(_ id: String) {
        folders.removeAll { $0.id == id }
        save()
    }

    nonisolated static func contains(_ folder: String, _ path: String) -> Bool {
        path == folder || path.hasPrefix(folder == "/" ? "/" : folder + "/")
    }

    private func save() { defaults.set(try? JSONEncoder().encode(folders), forKey: Self.key) }
}
