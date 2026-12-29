package enum ErrorCode: String, Codable, Error, Sendable, CaseIterable {
    case invalidMessage = "invalid_message"
    case unsupportedVersion = "unsupported_version"
    case unknownType = "unknown_type"
    case notAuthenticated = "not_authenticated"
    case authFailed = "auth_failed"
    case pairingUnavailable = "pairing_unavailable"
    case pairingCodeInvalid = "pairing_code_invalid"
    case rateLimited = "rate_limited"
    case permissionDenied = "permission_denied"
    case accessibilityRequired = "accessibility_required"
    case controlLocked = "control_locked"
    case controlDenied = "control_denied"
    case keyUnavailable = "key_unavailable"
    case screenRecordingRequired = "screen_recording_required"
    case screenUnavailable = "screen_unavailable"
    case terminalUnavailable = "terminal_unavailable"
    case appUnavailable = "app_unavailable"
    case appStillOpen = "app_still_open"
    case folderDenied = "folder_denied"
    case fileUnavailable = "file_unavailable"
    case fileTooLarge = "file_too_large"
    case actionFailed = "action_failed"
    case revoked

    var message: String {
        switch self {
        case .invalidMessage: "Mensagem inválida."
        case .unsupportedVersion: "Versão do protocolo não suportada. Atualize o app."
        case .unknownType: "Comando desconhecido."
        case .notAuthenticated: "Conexão não autenticada."
        case .authFailed: "O Mac não reconhece este dispositivo."
        case .pairingUnavailable: "Nenhum código ativo. Gere um novo no Mac."
        case .pairingCodeInvalid: "Código incorreto."
        case .rateLimited: "Mensagens demais em pouco tempo."
        case .permissionDenied: "Este dispositivo não tem permissão para isso."
        case .accessibilityRequired: "Falta liberar Acessibilidade no Mac."
        case .controlLocked: "Libere o controle com o Face ID."
        case .controlDenied: "O Mac não aceitou o Face ID."
        case .keyUnavailable: "Essa tecla não existe no teclado em uso no Mac."
        case .screenRecordingRequired: "Falta liberar Gravação de Tela no Mac."
        case .screenUnavailable: "O Mac interrompeu a transmissão da tela."
        case .terminalUnavailable: "O Mac não conseguiu abrir o terminal."
        case .appUnavailable: "O Mac não conseguiu abrir este aplicativo."
        case .appStillOpen: "O aplicativo não fechou. Ele pode estar perguntando se quer salvar. Veja na aba Tela."
        case .folderDenied: "O Mac não liberou esta pasta. No Mac, em Privacidade e Segurança, Arquivos e Pastas, ligue-a para o Remote Mac."
        case .fileUnavailable: "O Mac não encontrou ou não conseguiu ler este item."
        case .actionFailed: "O macOS não aceitou esta ação. Para suspender, desligue antes a opção da tampa fechada, no menu do Mac."
        case .fileTooLarge: "Arquivo grande demais. O limite é 100 MB."
        case .revoked: "Este dispositivo foi removido no Mac."
        }
    }
}

package struct ProtocolError: Error, Equatable {
    package let code: ErrorCode
    package let requestId: String?
}
