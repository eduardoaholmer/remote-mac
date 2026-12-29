import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import Observation

/// Impede o repouso por inatividade, só na tomada. O monitor ainda pode apagar, e fechar a tampa
/// continua fazendo o Mac dormir.
@MainActor
@Observable
package final class KeepAwake {
    private static let key = "keepAwakeOnPower"

    package var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.key)
            update()
        }
    }
    package private(set) var isActive = false
    @ObservationIgnored private var assertion: PowerAssertion?
    @ObservationIgnored private var wasOnPower: Bool?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isOnPower: () -> Bool
    @ObservationIgnored private let wake: () -> Void

    package init(
        defaults: UserDefaults = .standard,
        isOnPower: @escaping () -> Bool = KeepAwake.pluggedIn,
        wake: @escaping () -> Void = { Wake.now() }
    ) {
        self.defaults = defaults
        self.isOnPower = isOnPower
        self.wake = wake
        isEnabled = defaults.bool(forKey: Self.key)
        update()
    }

    /// Chamado a cada poucos segundos para acompanhar a tomada.
    package func update() {
        let onPower = isOnPower()
        if !isEnabled || !onPower {
            assertion = nil
        } else if assertion == nil {
            assertion = PowerAssertion(kIOPMAssertPreventUserIdleSystemSleep, reason: "Remote Mac: acesso remoto na tomada")
            // Se dormiu na bateria, a volta da energia só o acorda por segundos, e impedir o
            // repouso não basta: é preciso acordar de vez.
            if wasOnPower == false { wake() }
        }
        wasOnPower = onPower
        if isActive != (assertion != nil) { isActive = assertion != nil }
    }

    package nonisolated static func pluggedIn() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSACPowerValue
    }
}
