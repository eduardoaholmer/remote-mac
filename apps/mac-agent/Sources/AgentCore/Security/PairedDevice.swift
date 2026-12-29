import Foundation

/// O que um dispositivo pode fazer. Cada recurso novo ganha uma permissão própria.
package enum Capability: String, Codable, Sendable, CaseIterable {
    case mouse = "input.mouse"
    case keyboard = "input.keyboard"
    case screen = "screen.view"
    case terminal = "terminal.shell"
    case sound = "system.sound"
    case apps = "system.apps"
    case files = "files.read"

    /// Ver a tela, ler arquivos e usar o terminal só depois de o dono do Mac ligar para aquele aparelho.
    static let granted: Set = [mouse, keyboard, sound, apps]
}

package struct PairedDevice: Codable, Equatable, Identifiable, Sendable {
    package let id: UUID
    package let name: String
    let token: Data
    package let pairedAt: Date
    package var lastSeenAt: Date
    package var capabilities: Set<Capability>
    package internal(set) var passkey: Passkey?
}
