import XCTest

final class PointerInjectorTests: XCTestCase {
    private var events: [CGEvent] = []
    private let bounds = CGRect(x: -1366, y: 0, width: 1366, height: 1024)
    private lazy var pointer = PointerInjector(clickInterval: { 0.5 }) { [unowned self] in self.events.append($0) }
    private func at(_ phase: String, _ x: Double = 0.5, button: PointerInjector.Button = .left,
                    flags: CGEventFlags = [], now: TimeInterval = 0) {
        pointer.handle(phase: phase, x: x, y: 0.5, button: button, in: bounds, flags: flags, now: now)
    }
    private func clicks(_ e: CGEvent) -> Int64 { e.getIntegerValueField(.mouseEventClickState) }

    func testHoverMovesWithoutAButtonAndStaysOnTheDisplay() {
        at("move"); at("move", 1)
        XCTAssertEqual(events.map(\.type), [.mouseMoved, .mouseMoved])
        XCTAssertEqual(events[0].location, CGPoint(x: -683, y: 512))
        XCTAssertEqual(events[1].location.x, -1)
    }

    func testRightClickAndDragTypes() {
        at("down", button: .right); at("up", button: .right)
        at("down"); at("move", 0.6); at("up", 0.6)
        XCTAssertEqual(events.map(\.type), [.rightMouseDown, .rightMouseUp,
                                            .leftMouseDown, .leftMouseDragged, .leftMouseUp])
    }

    func testDoubleClickCountsOnlyWhenQuickAndClose() {
        at("down", now: 0); at("up", now: 0.05)
        at("down", now: 0.2); at("up", now: 0.25)
        at("down", now: 2); at("up", now: 2)
        at("down", 0.9, now: 2.1); at("up", 0.9, now: 2.1)
        XCTAssertEqual(events.map(clicks), [1, 1, 2, 2, 1, 1, 1, 1])
    }

    func testModifiersReachTheClick() {
        at("down", flags: .maskCommand)
        XCTAssertTrue(events[0].flags.contains(.maskCommand))
    }

    func testReleaseAllLetsGoOnceAndStrayUpsAreIgnored() {
        at("up"); at("down"); events = []
        pointer.releaseAll(); pointer.releaseAll(); at("up")
        XCTAssertEqual(events.map(\.type), [.leftMouseUp])
    }

    func testReconnectBacksOffAndStartsOverAfterAHealthySession() {
        var backoff = ReconnectBackoff()
        XCTAssertEqual((0..<6).map { _ in backoff.delay(for: "a", sessionLasted: 1) }, [2, 4, 8, 16, 30, 30])
        XCTAssertEqual(backoff.delay(for: "b", sessionLasted: 1), 2)
        XCTAssertEqual(backoff.delay(for: "a", sessionLasted: 600), 2)
    }
}
