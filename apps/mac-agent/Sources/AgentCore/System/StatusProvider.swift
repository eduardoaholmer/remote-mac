import ApplicationServices
import CoreWLAN
import Foundation
import IOKit.ps
import SystemConfiguration

@MainActor
package protocol StatusProviding: AnyObject {
    func current() -> SystemStatus
}

@MainActor
package final class StatusProvider: StatusProviding {
    package init() {}

    package func current() -> SystemStatus {
        SystemStatus(
            macName: SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac",
            battery: Self.battery(),
            wifi: Self.wifi(),
            uptimeSeconds: Self.uptime(),
            permissions: .init(
                accessibility: AXIsProcessTrusted(),
                screenRecording: CGPreflightScreenCaptureAccess()
            )
        )
    }

    private static func battery() -> SystemStatus.Battery? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = details[kIOPSCurrentCapacityKey] as? Int,
                  let capacity = details[kIOPSMaxCapacityKey] as? Int, capacity > 0
            else { continue }
            return .init(
                level: min(100, level * 100 / capacity),
                charging: details[kIOPSIsChargingKey] as? Bool ?? false
            )
        }
        return nil
    }

    /// Só o estado. O nome da rede exigiria permissão de Localização, que o app não precisa pedir.
    private static func wifi() -> SystemStatus.WiFi {
        guard let interface = CWWiFiClient.shared().interface() else { return .unavailable }
        guard interface.powerOn() else { return .off }
        return interface.wlanChannel() == nil ? .disconnected : .connected
    }

    private static func uptime() -> Int {
        var boot = timeval()
        var size = MemoryLayout<timeval>.stride
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else { return 0 }
        return max(0, Int(Date().timeIntervalSince1970) - boot.tv_sec)
    }
}
