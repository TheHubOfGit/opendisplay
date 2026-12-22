import AppKit
import CoreGraphics

/// Posts the receiver's trackpad or mouse as this Mac's pointer: hover, two
/// buttons, drags and multi-clicks. Fingers stay on InputInjector's touch path.
/// Called from the sender queue and `stop()`, hence the lock.
final class PointerInjector {
    enum Button: Int, CaseIterable { case left, right }

    private let source = CGEventSource(stateID: .hidSystemState)
    private let post: (CGEvent) -> Void
    private let clickInterval: () -> TimeInterval
    private let lock = NSLock()
    private var held: Set<Button> = []
    private var location = CGPoint.zero
    private var clicks = 0
    private var lastDown: (button: Button, at: TimeInterval, point: CGPoint)?
    private static let clickDistance: CGFloat = 5

    init(clickInterval: @escaping () -> TimeInterval = { NSEvent.doubleClickInterval },
         post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        self.clickInterval = clickInterval
        self.post = post
    }

    /// `phase` is "move", "down" or "up"; `x`/`y` are normalized to `bounds`.
    /// `flags` are the modifiers held on the receiver's keyboard, so that
    /// Command-click and Shift-click work.
    func handle(phase: String, x: Double, y: Double, button: Button, in bounds: CGRect,
                flags: CGEventFlags, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        lock.lock(); defer { lock.unlock() }
        guard x.isFinite, y.isFinite, !bounds.isEmpty else { return }
        // The far edge belongs to the neighbouring display.
        location = CGPoint(x: min(bounds.minX + min(max(x, 0), 1) * bounds.width, bounds.maxX - 1),
                           y: min(bounds.minY + min(max(y, 0), 1) * bounds.height, bounds.maxY - 1))
        switch phase {
        case "down":
            guard held.insert(button).inserted else { return }
            if let last = lastDown, last.button == button, now - last.at <= clickInterval(),
               hypot(last.point.x - location.x, last.point.y - location.y) <= Self.clickDistance {
                clicks += 1
            } else {
                clicks = 1
            }
            lastDown = (button, now, location)
            send(button == .left ? .leftMouseDown : .rightMouseDown, button, flags)
        case "up":
            guard held.remove(button) != nil else { return }
            send(button == .left ? .leftMouseUp : .rightMouseUp, button, flags)
        case "move":
            if held.contains(.left) {
                send(.leftMouseDragged, .left, flags)
            } else if held.contains(.right) {
                send(.rightMouseDragged, .right, flags)
            } else {
                send(.mouseMoved, .left, flags)
            }
        default:
            return
        }
    }

    /// The peer went away: no button may stay pressed.
    func releaseAll() {
        lock.lock(); defer { lock.unlock() }
        for button in Button.allCases where held.remove(button) != nil {
            send(button == .left ? .leftMouseUp : .rightMouseUp, button, [])
        }
    }

    private func send(_ type: CGEventType, _ button: Button, _ flags: CGEventFlags) {
        guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                  mouseCursorPosition: location,
                                  mouseButton: button == .left ? .left : .right) else { return }
        if type != .mouseMoved {
            event.setIntegerValueField(.mouseEventClickState, value: Int64(max(clicks, 1)))
        }
        event.flags.formUnion(flags)
        post(event)
    }
}
