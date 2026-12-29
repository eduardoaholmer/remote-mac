import Foundation
import IOKit.pwr_mgt

enum Wake {
    /// Acorda o Mac e o monitor como um toque no teclado. Com a tampa fechada, só se o
    /// repouso estiver impedido: do contrário ele dormiria de novo em segundos.
    static func now() {
        guard !flag("AppleClamshellState") || flag("SleepDisabled") else { return }
        var id: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Remote Mac" as CFString, kIOPMUserActiveLocal, &id)
    }

    private static func flag(_ name: String) -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, name as CFString, kCFAllocatorDefault, 0)
        return value?.takeRetainedValue() as? Bool ?? false
    }
}

/// Um pedido ao macOS para não repousar. Vale até ser descartado.
final class PowerAssertion {
    private let id: IOPMAssertionID

    init?(_ type: String, reason: String) {
        var id: IOPMAssertionID = 0
        let level = IOPMAssertionLevel(kIOPMAssertionLevelOn)
        guard IOPMAssertionCreateWithName(type as CFString, level, reason as CFString, &id) == kIOReturnSuccess
        else { return nil }
        self.id = id
    }

    deinit { IOPMAssertionRelease(id) }
}
