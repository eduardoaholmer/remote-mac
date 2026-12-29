import Foundation
import Testing
@testable import AgentCore

@MainActor
struct SecurityTests {
    @Test func pairingAuthenticatesAndStoresTheDevice() {
        let f = Fixture()
        f.agent.startPairing()
        let client = f.connect()
        client.send("pair.request", ["code": f.agent.pairingCode!.digits, "deviceName": "iPhone"])
        let device = f.agent.devices[0]
        #expect(client.received.suffix(4) == [
            .paired(deviceID: device.id, token: device.token),
            .authenticated(macName: "Mac de teste", capabilities: Capability.granted),
            .status(f.status.value),
            .control(.unconfigured),
        ])
        #expect(f.agent.connectedDeviceIDs == [device.id])

        let restarted = Agent(store: f.store, mac: f.mac, statusProvider: f.status)
        #expect(restarted.devices == f.agent.devices)
    }

    @Test func codeWorksOnlyOnce() {
        let f = Fixture()
        f.agent.startPairing()
        let digits = f.agent.pairingCode!.digits
        f.connect().send("pair.request", ["code": digits, "deviceName": "A"])
        let second = f.connect()
        second.send("pair.request", ["code": digits, "deviceName": "B"])
        #expect(second.received.last == .error(.pairingUnavailable))
        #expect(f.agent.devices.count == 1)
    }

    @Test func codeExpires() {
        let f = Fixture()
        f.agent.startPairing()
        let digits = f.agent.pairingCode!.digits
        f.clock.advance(PairingManager.lifetime)
        let client = f.connect()
        client.send("pair.request", ["code": digits, "deviceName": "A"])
        #expect(client.received.last == .error(.pairingUnavailable))
    }

    @Test func fiveWrongGuessesBurnTheCodeEvenAcrossConnections() {
        let f = Fixture()
        f.agent.startPairing()
        let digits = f.agent.pairingCode!.digits
        let wrong = digits == "000000" ? "000001" : "000000"
        for _ in 0..<5 { f.connect().send("pair.request", ["code": wrong, "deviceName": "A"]) }
        let client = f.connect()
        client.send("pair.request", ["code": digits, "deviceName": "A"])
        #expect(client.received.last == .error(.pairingUnavailable))
        #expect(f.agent.devices.isEmpty)
    }

    @Test func pairedDeviceAuthenticatesByChallenge() {
        let f = Fixture()
        let device = f.pairedClient().device
        let client = f.connect()
        client.authenticate(device)
        #expect(client.received.contains(.authenticated(macName: "Mac de teste", capabilities: Capability.granted)))
    }

    @Test func aNewDeviceDoesNotSeeTheScreenFilesOrTerminal() {
        #expect(Capability.granted.isDisjoint(with: [.screen, .files, .terminal]))
    }

    @Test func recordedProofCannotBeReplayed() {
        let f = Fixture()
        let device = f.pairedClient().device
        let first = f.connect()
        let proof = Authenticator.proof(token: device.token, nonce: first.nonce!)
        first.authenticate(device, proof: proof)
        let replay = f.connect()
        replay.authenticate(device, proof: proof)
        #expect(replay.received.last == .error(.authFailed))
        #expect(replay.isClosed)
    }

    @Test func nothingRunsBeforeAuthentication() {
        let f = Fixture()
        let client = f.connect()
        client.send("input.mouse.move", ["deltaX": 5, "deltaY": 5])
        client.send("system.status.get")
        #expect(client.received.suffix(2) == [.error(.notAuthenticated), .error(.notAuthenticated)])
        #expect(f.mouse.moves.isEmpty)
    }

    @Test func revokingDisconnectsAndBlocksReturn() {
        let f = Fixture()
        let (client, device) = f.pairedClient()
        f.agent.revoke(device.id)
        #expect(client.received.last == .error(.revoked))
        #expect(client.isClosed)
        client.send("input.mouse.move", ["deltaX": 5, "deltaY": 5])
        #expect(f.mouse.moves.isEmpty)

        let again = f.connect()
        again.authenticate(device)
        #expect(again.received.last == .error(.authFailed))
    }

    @Test func capabilityIsCheckedOnEveryCommand() {
        let f = Fixture()
        let (client, device, _) = f.unlockedClient()
        client.send("input.mouse.move", ["deltaX": 3, "deltaY": -4])
        #expect(f.mouse.moves == [CGVector(dx: 3, dy: -4)])
        f.agent.setCapability(.mouse, enabled: false, for: device.id)
        client.send("input.mouse.move", ["deltaX": 3, "deltaY": -4])
        #expect(client.received.suffix(2) == [.capabilities(Capability.granted.subtracting([.mouse])), .error(.permissionDenied)])
        #expect(f.mouse.moves.count == 1)
    }

    @Test func missingAccessibilityIsReported() {
        let f = Fixture()
        f.mouse.isTrusted = false
        let client = f.unlockedClient().client
        client.send("input.mouse.move", ["deltaX": 3, "deltaY": 3])
        #expect(client.received.last == .error(.accessibilityRequired))
    }

    @Test func floodClosesTheConnection() {
        let f = Fixture()
        let client = f.unlockedClient().client
        for _ in 0..<1000 { client.send("input.mouse.move", ["deltaX": 1, "deltaY": 0]) }
        #expect(client.received.last == .error(.rateLimited))
        #expect(client.isClosed)
        #expect(f.mouse.moves.count < 401)
    }

    @Test func sustainedTrackpadUseIsNotLimited() {
        let f = Fixture()
        let client = f.unlockedClient().client
        for _ in 0..<1200 {
            f.clock.advance(1.0 / 120)
            client.send("input.mouse.move", ["deltaX": 1, "deltaY": 0])
        }
        #expect(f.mouse.moves.count == 1200)
    }

    @Test func silentConnectionsAreClosed() {
        let f = Fixture()
        let paired = f.pairedClient().client
        let stranger = f.connect()
        f.clock.advance(ClientSession.authenticationTimeout + 1)
        paired.send("heartbeat.ping")
        f.agent.tick()
        #expect(stranger.isClosed)
        #expect(!paired.isClosed)
        f.clock.advance(ClientSession.idleTimeout + 1)
        f.agent.tick()
        #expect(paired.isClosed)
    }

    @Test func statusChangesArePushed() {
        let f = Fixture()
        let client = f.pairedClient().client
        f.agent.tick()
        client.received.removeAll()
        f.agent.tick()
        #expect(client.received.isEmpty)
        f.status.value.permissions.accessibility = false
        f.agent.tick()
        #expect(client.received == [.status(f.status.value)])
    }
}
