import Foundation

/// Decide se o Mac pode dormir. Na dúvida, dorme: acordado e fechado numa mochila, ele esquenta.
struct LidGuard {
    var isOnPower: () -> Bool
    var isTooHot: () -> Bool
    /// O Remote Mac pode ter sido apagado sem desligar a opção.
    var isInstalled: () -> Bool
    /// Devolve false se o macOS recusou.
    var setSleepDisabled: (Bool) -> Bool
    private(set) var applied: Bool?

    init(
        isOnPower: @escaping () -> Bool, isTooHot: @escaping () -> Bool, isInstalled: @escaping () -> Bool,
        setSleepDisabled: @escaping (Bool) -> Bool
    ) {
        self.isOnPower = isOnPower
        self.isTooHot = isTooHot
        self.isInstalled = isInstalled
        self.setSleepDisabled = setSleepDisabled
    }

    mutating func update() {
        let wanted = isInstalled() && isOnPower() && !isTooHot()
        if wanted != applied, setSleepDisabled(wanted) { applied = wanted }
    }

    mutating func release() {
        if setSleepDisabled(false) { applied = false }
    }
}
