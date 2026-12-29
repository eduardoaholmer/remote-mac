import Foundation
import IOKit.ps
import os

// Roda como administrador, aberto pelo macOS, só enquanto a opção da tampa estiver ligada no menu.
// Não recebe pedidos de ninguém: olha a tomada e a temperatura e ajusta o repouso.

let logger = Logger(subsystem: "app.remotemac.agent", category: "lid")

/// `disablesleep` é a única forma que manteve este Mac acordado com a tampa fechada, sem monitor.
@Sendable func setSleepDisabled(_ disabled: Bool) -> Bool {
    let pmset = Process()
    pmset.executableURL = URL(filePath: "/usr/bin/pmset")
    pmset.arguments = ["-a", "disablesleep", disabled ? "1" : "0"]
    do { try pmset.run() } catch { return false }
    pmset.waitUntilExit()
    let worked = pmset.terminationStatus == 0
    logger.notice("Repouso \(disabled ? "impedido" : "normal", privacy: .public): \(worked ? "ok" : "recusado", privacy: .public)")
    return worked
}

func isOnPower() -> Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
    return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == kIOPSACPowerValue
}

let program = Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
nonisolated(unsafe) var lid = LidGuard(
    isOnPower: isOnPower, isTooHot: { ProcessInfo.processInfo.thermalState == .critical },
    isInstalled: { FileManager.default.fileExists(atPath: program) }, setSleepDisabled: setSleepDisabled
)

// Tudo na fila principal, para o encerramento não cruzar com uma mudança em curso.
signal(SIGTERM, SIG_IGN)
let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
stop.setEventHandler {
    lid.release()
    exit(0)
}
stop.resume()

let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now(), repeating: 3)
timer.setEventHandler { lid.update() }
timer.resume()
dispatchMain()
