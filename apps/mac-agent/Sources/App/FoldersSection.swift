import AgentCore
import AppKit
import SwiftUI

/// O que o iPhone pode ver em Arquivos. Só aparece depois que a permissão é ligada para um aparelho.
struct FoldersSection: View {
    let folders: SharedFolders
    @State private var refusal: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pastas que o iPhone pode ver").font(.subheadline.weight(.semibold))
            ForEach(folders.folders) { folder in
                HStack {
                    Text(folder.name).help(folder.path)
                    Spacer()
                    Button("Tirar") { folders.remove(folder.id) }
                }
                .font(.callout)
            }
            if folders.folders.isEmpty { hint("Nenhuma. O iPhone não vê nenhum arquivo.") }
            if let refusal { hint(refusal).foregroundStyle(.red) }
            Button("Adicionar pasta") { choose() }
        }
    }

    /// O macOS pergunta na primeira leitura de cada pasta. Melhor agora, com alguém na frente do Mac.
    static func requestAccess(to folders: SharedFolders) {
        let urls = folders.folders.map(\.url)
        Task.detached { for url in urls { _ = try? FileManager.default.contentsOfDirectory(atPath: url.path) } }
    }

    private func choose() {
        refusal = nil
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Liberar"
        panel.message = "O iPhone poderá ver e copiar o que está nesta pasta e nas de dentro dela."
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do throws(SharedFolders.Refusal) {
            try folders.add(url)
            Self.requestAccess(to: folders)
        } catch {
            refusal = switch error {
            case .tooBroad: "Essa pasta vai além da sua pasta pessoal. Escolha a pessoal ou uma dentro dela."
            case .system: "Essa é uma pasta do sistema. Escolha outra."
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
