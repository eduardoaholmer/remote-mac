import AppKit
import IOKit.pwr_mgt

package enum SystemAction: String, Decodable, Sendable, CaseIterable {
    case brightnessUp, brightnessDown, lock, sleep
}

@MainActor
package protocol SystemActing: AnyObject {
    /// false se o macOS recusou.
    func perform(_ action: SystemAction) -> Bool
}

/// O que o teclado e o menu Apple do Mac já fazem. Não há API pública para brilho nem para
/// bloquear a tela, por isso os dois usam as teclas do próprio macOS.
@MainActor
package final class SystemActions: SystemActing {
    private let keyboard: any KeyboardControlling

    package init(keyboard: any KeyboardControlling) { self.keyboard = keyboard }

    package func perform(_ action: SystemAction) -> Bool {
        switch action {
        case .brightnessUp: SystemKey.brightnessUp.press()
        case .brightnessDown: SystemKey.brightnessDown.press()
        case .lock: return keyboard.press(.character("q"), modifiers: [.control, .command])
        case .sleep:
            let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
            guard port != 0 else { return false }
            defer { IOServiceClose(port) }
            return IOPMSleepSystem(port) == kIOReturnSuccess
        }
        return true
    }
}

/// Teclas que não são letras nem funções: brilho e mídia. Os números vêm de `ev_keymap.h`.
enum SystemKey: Int {
    case brightnessUp = 2, brightnessDown = 3, playPause = 16, next = 17, previous = 18

    func press() {
        for phase in [0xa, 0xb] {
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(phase << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: rawValue << 16 | phase << 8, data2: -1
            )?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
