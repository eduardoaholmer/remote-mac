import Testing
@testable import RemoteMacLid

struct LidTests {
    private final class Mac {
        var power = true, hot = false, installed = true, accepts = true
        var changes: [Bool] = []
        func guardian() -> LidGuard {
            LidGuard(isOnPower: { self.power }, isTooHot: { self.hot }, isInstalled: { self.installed }) {
                self.changes.append($0)
                return self.accepts
            }
        }
    }

    @Test func staysAwakeOnlyOnPower() {
        let mac = Mac()
        var lid = mac.guardian()
        lid.update()
        lid.update()
        mac.power = false
        lid.update()
        mac.power = true
        lid.update()
        #expect(mac.changes == [true, false, true])
    }

    /// Um encerramento à força pode ter deixado o ajuste ligado.
    @Test func startingOnBatteryRestoresSleep() {
        let mac = Mac()
        mac.power = false
        var lid = mac.guardian()
        lid.update()
        #expect(mac.changes == [false])
    }

    @Test(arguments: ["calor", "app apagado", "desligou"])
    func sleepReturnsWhenItShould(_ reason: String) {
        let mac = Mac()
        var lid = mac.guardian()
        lid.update()
        switch reason {
        case "calor": mac.hot = true
        case "app apagado": mac.installed = false
        default: lid.release()
        }
        if reason != "desligou" { lid.update() }
        #expect(mac.changes == [true, false])
    }

    @Test func triesAgainWhenRefused() {
        let mac = Mac()
        mac.accepts = false
        var lid = mac.guardian()
        lid.update()
        mac.accepts = true
        lid.update()
        lid.update()
        #expect(mac.changes == [true, true])
    }
}
