import AgentCore
import ServiceManagement
import SwiftUI

/// Opções deste Mac para funcionar sem ninguém por perto.
struct MacOptionsSection: View {
    let keepAwake: KeepAwake
    @State private var login = SMAppService.mainApp.status
    @State private var loginError: String?
    private static let lidService = SMAppService.daemon(plistName: "app.remotemac.lid.plist")
    @State private var lid = lidService.status
    @State private var lidError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Neste Mac").font(.subheadline.weight(.semibold))
            Toggle("Abrir ao iniciar a sessão", isOn: Binding(get: { login == .enabled }, set: setLogin))
            if login == .requiresApproval {
                hint("Falta aprovar em Itens de Início.")
                Button("Abrir Ajustes") { SMAppService.openSystemSettingsLoginItems() }
            }
            if let loginError { hint(loginError).foregroundStyle(.red) }
            Toggle("Manter acordado na tomada", isOn: Binding(get: { keepAwake.isEnabled }, set: { keepAwake.isEnabled = $0 }))
            if keepAwake.isEnabled {
                hint(keepAwake.isActive ? lid == .enabled ? "Ativo. O monitor pode apagar." : "Ativo. Deixe a tampa aberta. O monitor pode apagar." : "Em pausa: o Mac está na bateria.")
            }
            Toggle("Funcionar com a tampa fechada", isOn: Binding(get: { lid == .enabled || lid == .requiresApproval }, set: setLid))
            if lid == .requiresApproval {
                hint("Falta você permitir: em Itens de Início, ligue o Remote Mac. O Mac pede a sua senha.")
                Button("Abrir Ajustes") { SMAppService.openSystemSettingsLoginItems() }
            }
            if lid == .enabled { hint("Só na tomada. Deixe o Mac numa mesa, nunca numa mochila: fechado, ele esquenta mais.") }
            if let lidError { hint(lidError).foregroundStyle(.red) }
        }
        .onAppear {
            login = SMAppService.mainApp.status
            lid = Self.lidService.status
        }
    }

    private func setLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "O macOS não aceitou a mudança. \(error.localizedDescription)"
        }
        login = SMAppService.mainApp.status
    }

    private func setLid(_ enabled: Bool) {
        lidError = nil
        do {
            if enabled { try Self.lidService.register() } else { try Self.lidService.unregister() }
        } catch {
            // Sem a aprovação, registrar falha, mas o pedido já aparece em Itens de Início.
            if Self.lidService.status != .requiresApproval {
                lidError = "O macOS não aceitou a mudança. \(error.localizedDescription)"
            }
        }
        lid = Self.lidService.status
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
