import ApplicationServices
import CoreGraphics

package enum MouseButton: String, Codable, Sendable { case left, right }

@MainActor
package protocol MouseControlling: AnyObject {
    var isTrusted: Bool { get }
    func move(dx: Double, dy: Double)
    /// Ponto da tela principal, a que é transmitida, de 0 a 1 em cada eixo.
    func point(x: Double, y: Double)
    func click(_ button: MouseButton, count: Int)
    func scroll(dx: Double, dy: Double)
    /// Segura o botão esquerdo. Até `endDrag`, mover o cursor arrasta.
    func beginDrag()
    func endDrag()
}

@MainActor
package final class MouseController: MouseControlling {
    private var lastPosted: CGPoint?
    private var lastPostedAt = ContinuousClock.now
    private var isDragging = false
    /// A rolagem é enviada em pixels inteiros. O resto fica para a próxima, senão a lenta não anda.
    private var scrollRemainder = CGVector.zero

    package init() {}

    package var isTrusted: Bool { AXIsProcessTrusted() }

    /// Mostra o aviso do macOS que leva a Ajustes do Sistema.
    package func requestTrust() {
        // Literal porque kAXTrustedCheckOptionPrompt é uma var global, recusada pelo Swift 6.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    package func move(dx: Double, dy: Double) {
        guard let origin = position else { return }
        let target = Self.destination(from: origin, dx: dx, dy: dy, displays: Self.displays())
        go(to: target, dx: dx, dy: dy)
    }

    package func point(x: Double, y: Double) {
        guard let origin = position else { return }
        let target = Self.location(x: x, y: y, in: CGDisplayBounds(CGMainDisplayID()))
        guard target != origin else { return }
        go(to: target, dx: target.x - origin.x, dy: target.y - origin.y)
    }

    private func go(to target: CGPoint, dx: Double, dy: Double) {
        guard let event = event(isDragging ? .leftMouseDragged : .mouseMoved, at: target) else { return }
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded()))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
        event.post(tap: .cghidEventTap)
        lastPosted = target
        lastPostedAt = .now
    }

    /// No duplo clique, o primeiro já chegou como um clique simples. Este só completa a contagem.
    package func click(_ button: MouseButton, count: Int) {
        guard let position else { return }
        endDrag()
        let types: [CGEventType] = button == .left ? [.leftMouseDown, .leftMouseUp] : [.rightMouseDown, .rightMouseUp]
        for type in types {
            guard let event = event(type, at: position, button: button == .left ? .left : .right) else { return }
            event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            event.post(tap: .cghidEventTap)
        }
    }

    package func scroll(dx: Double, dy: Double) {
        let x = scrollRemainder.dx + dx, y = scrollRemainder.dy + dy
        let wholeX = x.rounded(.towardZero), wholeY = y.rounded(.towardZero)
        scrollRemainder = CGVector(dx: x - wholeX, dy: y - wholeY)
        guard wholeX != 0 || wholeY != 0, let event = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
            wheel1: Int32(wholeY), wheel2: Int32(wholeX), wheel3: 0
        ) else { return }
        event.flags = []
        event.post(tap: .cghidEventTap)
    }

    package func beginDrag() {
        guard !isDragging, let position, let event = event(.leftMouseDown, at: position) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        event.post(tap: .cghidEventTap)
        isDragging = true
    }

    package func endDrag() {
        guard isDragging else { return }
        isDragging = false
        guard let position, let event = event(.leftMouseUp, at: position) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        event.post(tap: .cghidEventTap)
    }

    /// O sistema arredonda a posição. Partir do último ponto enviado preserva frações,
    /// sem as quais movimentos lentos não sairiam do lugar. Logo depois de um movimento o sistema
    /// ainda pode informar a posição antiga, e o clique cairia no lugar errado.
    private var position: CGPoint? {
        guard let current = CGEvent(source: nil)?.location else { return nil }
        if let lastPosted, ContinuousClock.now - lastPostedAt < .milliseconds(150) { return lastPosted }
        if let lastPosted, hypot(lastPosted.x - current.x, lastPosted.y - current.y) < 1.5 { return lastPosted }
        return current
    }

    private func event(_ type: CGEventType, at point: CGPoint, button: CGMouseButton = .left) -> CGEvent? {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: button)
        event?.flags = []
        return event
    }

    nonisolated static func location(x: Double, y: Double, in display: CGRect) -> CGPoint {
        CGPoint(
            x: min(display.minX + x * display.width, display.maxX - 1),
            y: min(display.minY + y * display.height, display.maxY - 1)
        )
    }

    /// Passa livremente entre monitores vizinhos e para na borda quando não há tela adiante.
    nonisolated static func destination(from origin: CGPoint, dx: Double, dy: Double, displays: [CGRect]) -> CGPoint {
        let target = CGPoint(x: origin.x + dx, y: origin.y + dy)
        if displays.contains(where: { $0.contains(target) }) { return target }
        guard let home = displays.first(where: { $0.contains(origin) }) ?? displays.first else { return origin }
        return CGPoint(
            x: min(max(target.x, home.minX), home.maxX - 1),
            y: min(max(target.y, home.minY), home.maxY - 1)
        )
    }

    private static func displays() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map(CGDisplayBounds)
    }
}
