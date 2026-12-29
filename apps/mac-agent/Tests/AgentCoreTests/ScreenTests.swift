import Foundation
import Testing
@testable import AgentCore

@MainActor
struct ScreenTests {
    private func viewer() -> (f: Fixture, client: Client, device: PairedDevice) {
        let f = Fixture()
        let (client, device, _) = f.unlockedClient()
        f.agent.setCapability(.screen, enabled: true, for: device.id)
        client.received.removeAll()
        return (f, client, device)
    }

    private let frame = ScreenEvent.frame(VideoFrame(sequence: 7, isKey: true, data: Data([9])))

    @Test func newDevicesDoNotSeeTheScreen() {
        let f = Fixture()
        let client = f.unlockedClient().client
        client.send("screen.start", ["quality": "sharp"])
        #expect(client.received == [.error(.permissionDenied)])
        #expect(f.screen.streams.isEmpty)
    }

    @Test func requiresFaceID() {
        let f = Fixture()
        let (client, device) = f.pairedClient()
        f.agent.setCapability(.screen, enabled: true, for: device.id)
        client.send("screen.start", ["quality": "sharp"])
        #expect(client.received.last == .error(.controlLocked))
        #expect(f.screen.streams.isEmpty)
    }

    @Test func requiresThePermissionButNotAccessibility() {
        let (f, client, _) = viewer()
        f.mouse.isTrusted = false
        f.screen.isPermitted = false
        client.send("screen.start", ["quality": "sharp"])
        #expect(client.received == [.error(.screenRecordingRequired)])
        f.screen.isPermitted = true
        client.send("screen.start", ["quality": "sharp"])
        #expect(f.screen.qualities == [.sharp])
    }

    @Test func deliversFramesAndConfirmations() {
        let (f, client, _) = viewer()
        client.send("screen.start", ["quality": "light"])
        f.screen.emit[0](frame)
        client.send("screen.shown", ["sequence": 7])
        client.send("screen.stop")
        f.screen.emit[0](frame)
        #expect(client.received == [.screenFrame(VideoFrame(sequence: 7, isKey: true, data: Data([9])))])
        #expect(f.screen.streams[0].actions == ["mostrou 7", "parou"])
    }

    @Test func changingQualityReplacesTheStream() {
        let (f, client, _) = viewer()
        client.send("screen.start", ["quality": "light"])
        client.send("screen.start", ["quality": "sharp"])
        f.screen.emit[0](frame)
        #expect(client.received.isEmpty)
        #expect(f.screen.streams.map(\.actions) == [["parou"], []])
    }

    @Test(arguments: ["queda", "bloqueio", "permissão", "inatividade", "remoção"])
    func nothingIsSentAfterAccessEnds(_ reason: String) {
        let (f, client, device) = viewer()
        client.send("screen.start", ["quality": "light"])
        switch reason {
        case "queda": f.agent.remove(client.session)
        case "bloqueio": f.agent.lock(device.id)
        case "permissão": f.agent.setCapability(.screen, enabled: false, for: device.id)
        case "remoção": f.agent.revoke(device.id)
        default:
            f.clock.advance(ControlGrants.idleLimit)
            f.agent.tick()
        }
        client.received.removeAll()
        f.screen.emit[0](frame)
        #expect(client.received.isEmpty)
        #expect(f.screen.streams[0].actions == ["parou"])
    }

    @Test func reportsAnInterruption() {
        let (f, client, _) = viewer()
        client.send("screen.start", ["quality": "light"])
        f.screen.emit[0](.failed)
        #expect(client.received == [.error(.screenUnavailable)])
    }

    @Test func framePacketLayout() {
        let packet = ServerMessage.screenFrame(VideoFrame(sequence: 0x0102_0304, isKey: true, data: Data([9, 8])))
        #expect(packet.isBinary)
        #expect(packet.encoded(requestId: "") == Data([1, 1, 1, 2, 3, 4, 9, 8]))
    }

    @Test func fitsWithoutEnlargingAndKeepsEvenSides() {
        #expect(ScreenPipeline.fit(width: 2560, height: 1664, maxWidth: 1280) == (1280, 832))
        #expect(ScreenPipeline.fit(width: 2560, height: 1664, maxWidth: 1920) == (1920, 1248))
        #expect(ScreenPipeline.fit(width: 1111, height: 777, maxWidth: 2560) == (1110, 776))
    }

    @Test func meterReportsOnlyWhenSomethingMoved() {
        var meter = ScreenMeter()
        #expect(meter.lap() == nil)
        meter.sent(bytes: 1000, isNew: true)
        meter.sent(bytes: 500, isNew: false)
        [0.05, 0.02, 0.3].forEach { meter.delay($0) }
        #expect(meter.lap() == ScreenStats(framesPerSecond: 1, kilobitsPerSecond: 12, delayMs: 50, worstDelayMs: 300))
        #expect(meter.lap() == nil)
    }

    @Test func bitrateFallsWithDelayAndRecovers() {
        var rate = BitrateController(ceiling: 3_000_000)
        rate.arrived(after: 0.05)
        #expect(rate.adjust(oldestWait: nil) == nil)
        rate.arrived(after: 0.9)
        #expect(rate.adjust(oldestWait: nil) == 1_500_000)
        rate.arrived(after: 0.2)
        #expect(rate.adjust(oldestWait: nil) == 1_125_000)
        rate.arrived(after: 0.06)
        #expect(rate.adjust(oldestWait: nil)! > 1_125_000)
        for _ in 0..<30 { rate.arrived(after: 0.05); _ = rate.adjust(oldestWait: nil) }
        #expect(rate.bitsPerSecond == 3_000_000)
    }

    @Test func bitrateFallsWhenNothingArrivesButHasAFloor() {
        var rate = BitrateController(ceiling: 3_000_000)
        #expect(rate.adjust(oldestWait: nil) == nil)
        for _ in 0..<10 { _ = rate.adjust(oldestWait: 2) }
        #expect(rate.bitsPerSecond == BitrateController.floor)
    }
}
