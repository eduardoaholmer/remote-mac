import CoreGraphics
import Foundation
import Testing
@testable import AgentCore

struct MouseDestinationTests {
    private let main = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let right = CGRect(x: 1000, y: 0, width: 800, height: 600)

    private func destination(_ x: Double, _ y: Double, _ dx: Double, _ dy: Double, _ displays: [CGRect]) -> CGPoint {
        MouseController.destination(from: CGPoint(x: x, y: y), dx: dx, dy: dy, displays: displays)
    }

    @Test func keepsFractions() { #expect(destination(10, 10, 0.25, 0.5, [main]) == CGPoint(x: 10.25, y: 10.5)) }
    @Test func stopsAtTheEdge() { #expect(destination(990, 10, 500, -500, [main]) == CGPoint(x: 999, y: 0)) }
    @Test func crossesToTheNextDisplay() { #expect(destination(990, 10, 50, 0, [main, right]) == CGPoint(x: 1040, y: 10)) }
}

struct TailscaleParserTests {
    private let host = "mac.exemplo.ts.net"
    private func status(state: String = "Running", cert: Bool = true) -> Data {
        Data(#"{"BackendState":"\#(state)","Self":{"DNSName":"\#(host)."},"CertDomains":\#(cert ? "[\"\(host)\"]" : "null")}"#.utf8)
    }
    private func serve(_ handlers: String, funnel: Bool = false) -> Data {
        Data(#"{"Web":{"\#(host):443":{"Handlers":{\#(handlers)}}},"AllowFunnel":{"\#(host):443":\#(funnel)}}"#.utf8)
    }
    private let ours = #""/":{"Proxy":"http://127.0.0.1:8765"},"/ws":{"Proxy":"http://127.0.0.1:8766"}"#

    @Test func recognizesEachSituation() {
        let empty = Data("{}".utf8)
        #expect(TailscaleParser.state(status: status(state: "NeedsLogin"), serve: empty) == .signedOut)
        #expect(TailscaleParser.state(status: status(state: "Stopped"), serve: empty) == .stopped)
        #expect(TailscaleParser.state(status: status(cert: false), serve: empty) == .httpsDisabled)
        #expect(TailscaleParser.state(status: status(), serve: empty) == .available(host: host))
        #expect(TailscaleParser.state(status: status(), serve: serve(ours)) == .serving(host: host))
    }

    @Test func neverOverwritesAnotherService() {
        #expect(TailscaleParser.state(status: status(), serve: serve(#""/":{"Proxy":"http://127.0.0.1:3000"}"#)) == .occupied(host: host))
        #expect(TailscaleParser.state(status: status(), serve: serve(#""/fotos":{"Path":"/x"}"#)) == .occupied(host: host))
    }

    @Test func refusesPublicExposure() {
        #expect(TailscaleParser.state(status: status(), serve: serve(ours, funnel: true)) == .exposed(host: host))
    }
}
