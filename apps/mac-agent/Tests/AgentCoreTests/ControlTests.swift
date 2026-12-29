import CoreGraphics
import Foundation
import Testing
@testable import AgentCore

@MainActor
struct ControlTests {
    private func move(_ client: Client) { client.send("input.mouse.move", ["deltaX": 1, "deltaY": 1]) }

    @Test func pairingAloneDoesNotControl() {
        let f = Fixture()
        let client = f.pairedClient().client
        move(client)
        #expect(client.received.last == .error(.controlLocked))
        #expect(f.mouse.moves.isEmpty)
    }

    @Test func faceIDUnlocksAndSurvivesOnDisk() {
        let f = Fixture()
        let (client, device, _) = f.unlockedClient()
        move(client)
        #expect(f.mouse.moves.count == 1)
        #expect(f.agent.unlockedDeviceIDs == [device.id])
        let restarted = Agent(store: f.store, mac: f.mac, statusProvider: f.status)
        #expect(restarted.devices[0].passkey == device.passkey)
        #expect(restarted.unlockedDeviceIDs.isEmpty)
    }

    @Test func enrollmentNeedsTheMac() {
        let f = Fixture()
        let (client, device) = f.pairedClient()
        client.send("control.enroll", FakeAuthenticator().create(challenge: Data(count: 32)))
        #expect(client.received.last == .error(.controlDenied))

        f.agent.startEnrollment(for: device.id)
        let challenge = client.challenge!
        f.clock.advance(Agent.enrollmentLifetime)
        client.send("control.enroll", FakeAuthenticator().create(challenge: challenge))
        #expect(client.received.contains(.error(.controlDenied)))
        #expect(client.control == .unconfigured)
        #expect(f.agent.devices[0].passkey == nil)
    }

    @Test func enrollmentIsOfferedOnlyToTheChosenDevice() {
        let f = Fixture()
        let first = f.pairedClient(), second = f.pairedClient()
        f.agent.startEnrollment(for: second.device.id)
        #expect(first.client.challenge == nil)
        #expect(second.client.challenge != nil)
    }

    @Test func rejectsForgedAnswers() {
        let f = Fixture()
        let (client, device, good) = f.unlockedClient()
        var unverified = good, otherSite = good, otherHost = good
        unverified.flags = 0x01
        otherSite.origin = "https://mal.test"
        otherHost.host = "mal.test"
        for fake in [FakeAuthenticator(), unverified, otherSite, otherHost] {
            f.agent.lock(device.id)
            client.unlock(fake)
            #expect(client.received.contains(.error(.controlDenied)))
            move(client)
            #expect(client.received.last == .error(.controlLocked))
            client.received.removeAll { $0 == .error(.controlDenied) }
        }
        #expect(f.mouse.moves.isEmpty)
        client.unlock(good)
        #expect(client.grant != nil)
    }

    @Test func eachChallengeWorksOnce() {
        let f = Fixture()
        let (client, device, authenticator) = f.unlockedClient()
        f.agent.lock(device.id)
        let used = client.challenge!
        client.unlock(authenticator)
        f.agent.lock(device.id)
        #expect(client.challenge != used)
        client.unlock(authenticator, challenge: used)
        #expect(client.received.contains(.error(.controlDenied)))
        #expect(client.grant == nil)
    }

    @Test func idlenessLocksButUseKeepsItOpen() {
        let f = Fixture()
        let (client, device, _) = f.unlockedClient()
        for _ in 0..<3 {
            f.clock.advance(ControlGrants.idleLimit - 1)
            move(client)
        }
        #expect(f.mouse.moves.count == 3)
        f.clock.advance(ControlGrants.idleLimit)
        move(client)
        #expect(client.received.last == .error(.controlLocked))
        client.send("heartbeat.ping")
        f.agent.tick()
        #expect(client.challenge != nil)
        #expect(!f.agent.unlockedDeviceIDs.contains(device.id))
    }

    @Test func grantSurvivesAShortDropAndDiesInALongOne() {
        let f = Fixture()
        let (client, device, authenticator) = f.unlockedClient()
        f.agent.lock(device.id)
        client.unlock(authenticator)
        let grant = client.grant!
        f.agent.remove(client.session)

        f.clock.advance(60)
        let thief = f.connect()
        thief.authenticate(device)
        #expect(thief.grant == nil)
        let back = f.connect()
        back.authenticate(device, grant: grant)
        #expect(back.grant == grant)
        move(back)
        #expect(f.mouse.moves.count == 1)

        f.agent.remove(back.session)
        f.clock.advance(ControlGrants.detachedLimit)
        let late = f.connect()
        late.authenticate(device, grant: grant)
        #expect(late.grant == nil)
        #expect(late.challenge != nil)
    }

    @Test func lockingFromEitherSideStopsControl() {
        let f = Fixture()
        let (client, device, authenticator) = f.unlockedClient()
        client.send("control.lock")
        move(client)
        #expect(client.received.last == .error(.controlLocked))
        client.unlock(authenticator)
        f.agent.lock(device.id)
        move(client)
        #expect(client.received.last == .error(.controlLocked))
        #expect(f.mouse.moves.isEmpty)
    }

    @Test func reenrollingRetiresTheOldKey() {
        let f = Fixture()
        let (client, device, old) = f.unlockedClient()
        f.agent.startEnrollment(for: device.id)
        client.enroll(FakeAuthenticator())
        move(client)
        #expect(client.received.last == .error(.controlLocked))
        client.unlock(old)
        #expect(client.grant == nil)
    }
}
