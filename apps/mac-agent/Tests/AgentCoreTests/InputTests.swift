import CoreGraphics
import Foundation
import Testing
@testable import AgentCore

@MainActor
struct InputTests {
    @Test func everyCommandReachesTheMac() {
        let f = Fixture()
        let client = f.unlockedClient().client
        client.send("input.mouse.click", ["button": "left", "count": 2])
        client.send("input.mouse.scroll", ["deltaX": 0, "deltaY": 5])
        client.send("input.mouse.point", ["x": 0.5, "y": 0.25])
        client.send("input.mouse.drag", ["phase": "start"])
        client.send("input.mouse.drag", ["phase": "end"])
        client.send("input.keyboard.text", ["text": "oi"])
        client.send("input.keyboard.key", ["key": "c", "modifiers": ["command"]])
        #expect(f.mouse.actions == ["left 2", "rolar 0.0 5.0", "ir 0.5 0.25", "segurar", "soltar"])
        #expect(f.keyboard.actions == ["oi", "command+character(\"c\")"])
        #expect(client.received.isEmpty)
    }

    @Test(arguments: ["input.mouse.click", "input.mouse.scroll", "input.mouse.point", "input.mouse.drag", "input.keyboard.text", "input.keyboard.key"])
    func nothingWorksWithoutFaceID(_ type: String) {
        let f = Fixture()
        let client = f.pairedClient().client
        client.send(type, [
            "button": "left", "count": 1, "deltaX": 1, "deltaY": 1, "phase": "start",
            "x": 0.5, "y": 0.5, "text": "x", "key": "a", "modifiers": [String](),
        ])
        #expect(client.received.last == .error(.controlLocked))
        #expect(f.mouse.actions.isEmpty && f.keyboard.actions.isEmpty)
    }

    @Test func mouseAndKeyboardHaveSeparatePermissions() {
        let f = Fixture()
        let (client, device, _) = f.unlockedClient()
        f.agent.setCapability(.keyboard, enabled: false, for: device.id)
        client.send("input.keyboard.text", ["text": "oi"])
        #expect(client.received.last == .error(.permissionDenied))
        client.send("input.mouse.click", ["button": "left", "count": 1])
        #expect(f.mouse.actions == ["left 1"])
        #expect(f.keyboard.actions.isEmpty)
    }

    /// Aparelhos pareados antes de o teclado existir não ganham o teclado sem o dono do Mac ligar.
    @Test func olderDevicesDoNotGainTheKeyboard() throws {
        let f = Fixture()
        _ = f.pairedClient()
        let saved = String(decoding: f.store.data!, as: UTF8.self)
            .replacing("\"input.keyboard\",", with: "").replacing(",\"input.keyboard\"", with: "")
        f.store.data = Data(saved.utf8)
        let restarted = Agent(store: f.store, mac: f.mac, statusProvider: f.status)
        #expect(restarted.devices.first?.capabilities == Capability.granted.subtracting([.keyboard]))
    }

    @Test(arguments: ["queda", "bloqueio", "permissão", "inatividade", "remoção"])
    func theButtonNeverStaysHeld(_ reason: String) {
        let f = Fixture()
        let (client, device, _) = f.unlockedClient()
        client.send("input.mouse.drag", ["phase": "start"])
        switch reason {
        case "queda": f.agent.remove(client.session)
        case "bloqueio": f.agent.lock(device.id)
        case "permissão": f.agent.setCapability(.mouse, enabled: false, for: device.id)
        case "remoção": f.agent.revoke(device.id)
        default:
            f.clock.advance(ControlGrants.idleLimit)
            f.agent.tick()
        }
        #expect(f.mouse.actions == ["segurar", "soltar"])
    }

    @Test func pointsStayInsideTheDisplay() {
        let display = CGRect(x: -100, y: 50, width: 1470, height: 956)
        #expect(MouseController.location(x: 0, y: 0, in: display) == CGPoint(x: -100, y: 50))
        #expect(MouseController.location(x: 0.5, y: 0.5, in: display) == CGPoint(x: 635, y: 528))
        #expect(MouseController.location(x: 1, y: 1, in: display) == CGPoint(x: 1369, y: 1005))
    }

    @Test func unknownKeyIsReported() {
        let f = Fixture()
        let client = f.unlockedClient().client
        client.send("input.keyboard.key", ["key": "ł", "modifiers": [String]()])
        #expect(client.received == [.error(.keyUnavailable)])
    }

    @Test func findsKeysInTheCurrentLayout() {
        #expect(KeyboardController.keyCode(for: "c") != nil)
        #expect(KeyboardController.keyCode(for: "C")?.needsShift == false)
        #expect(KeyboardController.keyCode(for: "🙂") == nil)
    }

    @Test func staysAwakeOnlyWhenEnabledAndPluggedIn() {
        let defaults = UserDefaults(suiteName: "teste-\(UUID())")!
        final class Power { var on = false }
        let power = Power()
        let keep = KeepAwake(defaults: defaults, isOnPower: { power.on })
        power.on = true
        keep.update()
        #expect(!keep.isActive)
        keep.isEnabled = true
        #expect(keep.isActive)
        power.on = false
        keep.update()
        #expect(!keep.isActive)
        #expect(KeepAwake(defaults: defaults, isOnPower: { false }).isEnabled)
    }

    /// Se o Mac dormiu na bateria, a volta da energia precisa acordá-lo de vez.
    @Test func wakesOnlyWhenPowerReturns() {
        let defaults = UserDefaults(suiteName: "teste-\(UUID())")!
        final class State { var on = true; var wakes = 0 }
        let state = State()
        let keep = KeepAwake(defaults: defaults, isOnPower: { state.on }, wake: { state.wakes += 1 })
        keep.isEnabled = true
        #expect(state.wakes == 0)
        state.on = false
        keep.update()
        state.on = true
        keep.update()
        keep.update()
        #expect(state.wakes == 1)
        keep.isEnabled = false
        state.on = false
        keep.update()
        state.on = true
        keep.update()
        #expect(state.wakes == 1)
    }
}
