import Darwin
import Foundation
import UniformTypeIdentifiers

package struct FileEntry: Encodable, Equatable, Sendable {
    enum Kind: String, Encodable, Sendable {
        case folder, file
        /// Pasta que o Mac mostra como um arquivo só, como um aplicativo. Não dá para enviar.
        case package
    }

    let name: String
    let kind: Kind
    let size: Int
    /// Segundos desde 1970.
    let modified: Int
    /// O conteúdo está só no iCloud. Abrir faz o Mac baixar antes.
    let inCloud: Bool
}

package struct FileListing: Encodable, Equatable, Sendable {
    var entries: [FileEntry]
    var isPartial: Bool
}

struct OpenFile: Sendable {
    let descriptor: Int32
    let name: String
    let size: Int
    let type: String
}

/// Leitura dentro de uma pasta liberada. Tudo aqui pode esperar pelo disco, pelo iCloud ou por um
/// aviso de permissão, por isso nunca roda na fila principal.
enum FileReader {
    static let maxEntries = 2000
    static let maxFileSize = 100 * 1024 * 1024

    @concurrent
    static func list(_ path: String, in root: FileRoot) async throws(ErrorCode) -> FileListing {
        let url = try resolve(path, in: root)
        let keys: [URLResourceKey] = [
            .isDirectoryKey, .isPackageKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey,
        ]
        let found: [URL]
        do {
            found = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)
        } catch { throw code(for: error) }

        let entries = found.compactMap { url -> FileEntry? in
            guard allows(real(url), in: root), let values = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            let kind: FileEntry.Kind
            if values.isPackage == true { kind = .package }
            else if values.isDirectory == true { kind = .folder }
            else if values.isRegularFile == true { kind = .file }
            else { return nil }
            var info = stat()
            let isDataless = lstat(url.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0
            return FileEntry(
                name: url.lastPathComponent, kind: kind, size: values.fileSize ?? 0,
                modified: Int(values.contentModificationDate?.timeIntervalSince1970 ?? 0), inCloud: isDataless
            )
        }
        let sorted = entries.sorted { first, second in
            if (first.kind == .folder) != (second.kind == .folder) { return first.kind == .folder }
            return first.name.localizedStandardCompare(second.name) == .orderedAscending
        }
        return FileListing(entries: Array(sorted.prefix(maxEntries)), isPartial: sorted.count > maxEntries)
    }

    @concurrent
    static func open(_ path: String, in root: FileRoot) async throws(ErrorCode) -> OpenFile {
        let url = try resolve(path, in: root)
        // Sem O_NONBLOCK, abrir um canal nomeado travaria à espera do outro lado.
        let descriptor = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw errno == EPERM || errno == EACCES ? .folderDenied : .fileUnavailable }
        var info = stat()
        var name = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        // Confere o que foi aberto de fato: o caminho pode ter mudado depois da verificação.
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              fcntl(descriptor, F_GETPATH, &name) == 0,
              allows(String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self), in: root)
        else {
            close(descriptor)
            throw .fileUnavailable
        }
        guard info.st_size <= maxFileSize else {
            close(descriptor)
            throw .fileTooLarge
        }
        return OpenFile(
            descriptor: descriptor, name: url.lastPathComponent, size: Int(info.st_size),
            type: UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        )
    }

    /// Recusa qualquer caminho que saia da pasta, inclusive por atalho.
    static func resolve(_ path: String, in root: FileRoot) throws(ErrorCode) -> URL {
        let parts = path.isEmpty ? [] : path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("\0") }) else { throw .fileUnavailable }
        let resolved = real(parts.reduce(URL(filePath: real(root.url))) { $0.appending(path: $1) })
        guard allows(resolved, in: root) else { throw .fileUnavailable }
        return URL(filePath: resolved)
    }

    /// O caminho já resolvido está dentro da pasta, e não passa por item oculto nem pela Biblioteca?
    private static func allows(_ path: String, in root: FileRoot) -> Bool {
        let folder = real(root.url)
        // O disco não diferencia maiúsculas: "library" é a mesma pasta.
        return SharedFolders.contains(folder, path)
            && !path.dropFirst(folder.count).split(separator: "/").contains { $0.hasPrefix(".") }
            && !SharedFolders.contains(real(root.excluded).lowercased(), path.lowercased())
    }

    /// Como o sistema escreve o caminho, para comparar com o do arquivo aberto.
    private static func real(_ url: URL) -> String {
        guard let path = realpath(url.path, nil) else { return url.path }
        defer { free(path) }
        return String(cString: path)
    }

    private static func code(for error: any Error) -> ErrorCode {
        let cocoa = error as NSError
        let underlying = cocoa.userInfo[NSUnderlyingErrorKey] as? NSError
        let denied = cocoa.code == NSFileReadNoPermissionError || [Int(EPERM), Int(EACCES)].contains(underlying?.code ?? 0)
        return denied ? .folderDenied : .fileUnavailable
    }
}
