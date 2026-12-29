import AgentCore
import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

struct MenuView: View {
    let host: AgentHost
    private var agent: Agent { host.agent }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            Divider()
            AccessSection(host: host)
            Divider()
            permission
            Divider()
            DevicesSection(agent: agent, folders: host.folders)
            if agent.devices.contains(where: { $0.capabilities.contains(.files) }) {
                Divider()
                FoldersSection(folders: host.folders)
            }
            if let error = agent.storageError {
                Text(error).font(.callout).foregroundStyle(.red)
            }
            Divider()
            MacOptionsSection(keepAwake: host.keepAwake)
            Divider()
            Button("Encerrar Remote Mac") { NSApp.terminate(nil) }
        }
        .padding(16)
        .frame(width: 360)
        .task { await host.refreshTailscale() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Remote Mac").font(.headline)
            Text(serverSummary).font(.callout).foregroundStyle(serverFailed ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
        }
    }

    private var serverFailed: Bool {
        if case .failed = host.socket.state { return true }
        if case .failed = host.web.state { return true }
        return false
    }

    private var serverSummary: String {
        for state in [host.socket.state, host.web.state] {
            if case .failed(let reason) = state { return "Servidor parado. \(reason)" }
        }
        return switch agent.connectedDeviceIDs.count {
        case 0: "Ativo, nenhum dispositivo conectado"
        case 1: "1 dispositivo conectado"
        case let count: "\(count) dispositivos conectados"
        }
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(Self.permissionName) {
                Text(agent.status.permissions.accessibility ? "Liberada" : "Pendente").foregroundStyle(.secondary)
            }
            if !agent.status.permissions.accessibility {
                Text("Necessária para controlar o Mac. Em Privacidade e Segurança, abra \(Self.permissionName) e adicione o Remote Mac.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Liberar") { host.mouse.requestTrust() }
            }
            if agent.devices.contains(where: { $0.capabilities.contains(.screen) }) { screenPermission }
        }
    }

    /// Só aparece depois que alguém ligou a tela para um aparelho: antes disso não há por que pedir.
    @ViewBuilder private var screenPermission: some View {
        LabeledContent("Gravação de Tela") {
            Text(agent.status.permissions.screenRecording ? "Liberada" : "Pendente").foregroundStyle(.secondary)
        }
        if !agent.status.permissions.screenRecording {
            Text("Necessária para ver a tela no iPhone. Depois de liberar, o macOS pede para reabrir o Remote Mac.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Liberar") { host.screen.requestPermission() }
        }
    }

    /// O macOS 27.3 deixou "Acessibilidade" só para apps assistivos.
    private static var permissionName: String {
        if #available(macOS 27.3, *) { "Ignorar Proteção do Sistema e dos Apps" } else { "Acessibilidade" }
    }
}

private struct AccessSection: View {
    let host: AgentHost

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Acesso pelo iPhone").font(.subheadline.weight(.semibold))
            switch host.tailscale.state {
            case .checking:
                ProgressView().controlSize(.small)
            case .notInstalled:
                hint("Instale o Tailscale neste Mac e no iPhone, com a mesma conta.")
                Link("Baixar Tailscale", destination: URL(string: "https://tailscale.com/download/mac")!)
            case .signedOut:
                hint("Abra o Tailscale neste Mac e entre na sua conta.")
            case .stopped:
                hint("O Tailscale está desligado neste Mac, e o iPhone não consegue chegar. Ligue-o no menu do Tailscale.").foregroundStyle(.red)
            case .httpsDisabled:
                hint("Ligue MagicDNS e HTTPS Certificates na página DNS do Tailscale.")
                Link("Abrir página DNS", destination: URL(string: "https://login.tailscale.com/admin/dns")!)
            case .occupied(let name):
                hint("\(name) já publica outro serviço. Nada foi alterado.")
            case .exposed(let name):
                hint("O Funnel deixa \(name) aberto para a internet. Desligue-o antes de continuar.").foregroundStyle(.red)
            case .available:
                hint("Publica o Remote Mac só para os seus dispositivos no Tailscale.")
                Button("Ativar acesso") { Task { await host.enableTailscale() } }.disabled(host.tailscale.isWorking)
            case .serving(let name):
                AddressView(address: "https://\(name)")
            case .failed(let reason):
                hint(reason).foregroundStyle(.red)
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct AddressView: View {
    let address: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let code = QRCode.image(for: address) {
                Image(nsImage: code).interpolation(.none).resizable().frame(width: 96, height: 96)
                    .accessibilityLabel("QR code do endereço")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(address).font(.callout.monospaced()).textSelection(.enabled)
                Text("Abra no Safari e adicione à Tela de Início.").font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

private struct DevicesSection: View {
    let agent: Agent
    let folders: SharedFolders

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dispositivos").font(.subheadline.weight(.semibold))
            ForEach(agent.devices) { device in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(device.name)
                        Spacer()
                        if agent.connectedDeviceIDs.contains(device.id) {
                            Text("Conectado").foregroundStyle(.green)
                        } else {
                            Text(device.lastSeenAt, format: .relative(presentation: .named)).foregroundStyle(.secondary)
                        }
                    }
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                        GridRow {
                            capability("Mouse", .mouse, device)
                            capability("Teclado", .keyboard, device)
                            capability("Tela", .screen, device)
                        }
                        GridRow {
                            capability("Som", .sound, device)
                            capability("Aplicativos", .apps, device)
                            capability("Arquivos", .files, device)
                        }
                    }
                    .font(.callout)
                    TerminalRow(agent: agent, device: device).font(.callout)
                    FaceIDRow(agent: agent, device: device).font(.callout)
                    Button("Remover este iPhone", role: .destructive) { agent.revoke(device.id) }.font(.callout)
                }
            }
            if let code = agent.pairingCode {
                PairingCodeView(code: code, cancel: agent.cancelPairing)
            } else {
                Button("Parear um iPhone") { agent.startPairing() }
            }
        }
    }
}

extension DevicesSection {
    private func capability(_ title: String, _ capability: Capability, _ device: PairedDevice) -> some View {
        Toggle(title, isOn: Binding(
            get: { device.capabilities.contains(capability) },
            set: { isOn in
                agent.setCapability(capability, enabled: isOn, for: device.id)
                if capability == .files, isOn { FoldersSection.requestAccess(to: folders) }
            }
        ))
    }
}

private struct TerminalRow: View {
    let agent: Agent
    let device: PairedDevice

    var body: some View {
        HStack {
            Toggle("Terminal", isOn: Binding(
                get: { device.capabilities.contains(.terminal) },
                set: { agent.setCapability(.terminal, enabled: $0, for: device.id) }
            ))
            Spacer()
            if agent.terminalDeviceIDs.contains(device.id) {
                Text("Aberto").foregroundStyle(.secondary)
                Button("Encerrar") { agent.endTerminal(of: device.id) }
            } else {
                Text("Dá acesso a tudo que a sua conta acessa").foregroundStyle(.secondary)
            }
        }
    }
}

/// Só daqui se autoriza o cadastro: quem tiver apenas o token do iPhone não cadastra o próprio rosto.
private struct FaceIDRow: View {
    let agent: Agent
    let device: PairedDevice

    var body: some View {
        if let enrollment = agent.enrollment, enrollment.deviceID == device.id {
            HStack {
                Text("Confirme no iPhone. Expira em \(Text(timerInterval: Date.now...max(Date.now, enrollment.expiresAt)))")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar") { agent.cancelEnrollment() }
            }
        } else {
            HStack {
                Text(summary).foregroundStyle(.secondary)
                Spacer()
                if agent.unlockedDeviceIDs.contains(device.id) {
                    Button("Bloquear") { agent.lock(device.id) }
                }
                Button(device.passkey == nil ? "Cadastrar Face ID" : "Refazer") { agent.startEnrollment(for: device.id) }
            }
        }
    }

    private var summary: String {
        if device.passkey == nil { return "Sem Face ID, não controla" }
        return agent.unlockedDeviceIDs.contains(device.id) ? "Controle liberado" : "Controle bloqueado"
    }
}

private struct PairingCodeView: View {
    let code: PairingManager.Code
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(code.digits.prefix(3)) \(code.digits.suffix(3))")
                .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                .accessibilityLabel(code.digits.map(String.init).joined(separator: " "))
            HStack {
                Text("Digite no app do iPhone. Expira em \(Text(timerInterval: Date.now...max(Date.now, code.expiresAt)))")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Cancelar", action: cancel)
            }
            Text("Este iPhone poderá ver o estado do Mac. Para controlar, falta cadastrar o Face ID.").font(.callout).foregroundStyle(.secondary)
        }
    }
}

private enum QRCode {
    static func image(for text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: output.extent.size)
    }
}
