import XCTest

final class KeyInjectorTests: XCTestCase {
    private var events: [CGEvent] = []
    private let eventsLock = NSLock()
    private func make(delay: TimeInterval = 100, interval: TimeInterval = 0) -> KeyInjector {
        KeyInjector(repeatTiming: { (delay, interval) }) { [unowned self] e in
            self.eventsLock.lock(); self.events.append(e); self.eventsLock.unlock()
        }
    }
    private func code(_ e: CGEvent) -> Int64 { e.getIntegerValueField(.keyboardEventKeycode) }

    func testCommandCUsesPhysicalKeysAndFlags() {
        let k = make()
        k.handle(usage: 227, down: true, capsLock: false)
        k.handle(usage: 6, down: true, capsLock: false)
        k.handle(usage: 6, down: false, capsLock: false)
        k.handle(usage: 227, down: false, capsLock: false)
        XCTAssertEqual(events.map(code), [55, 8, 8, 55])
        XCTAssertEqual(events.map(\.type), [.flagsChanged, .keyDown, .keyUp, .flagsChanged])
        XCTAssertEqual(events.map { $0.flags.contains(.maskCommand) }, [true, true, true, false])
    }

    func testDuplicateDownsStrayUpsAndUnknownKeysPostNothing() {
        let k = make()
        k.handle(usage: 4, down: false, capsLock: false)
        k.handle(usage: 9999, down: true, capsLock: false)
        k.handle(usage: 4, down: true, capsLock: false)
        k.handle(usage: 4, down: true, capsLock: false)
        XCTAssertEqual(events.count, 1)
    }

    func testReleaseAllLetsGoOfEverythingLetterFirst() {
        let k = make()
        k.handle(usage: 225, down: true, capsLock: false)
        k.handle(usage: 4, down: true, capsLock: false)
        events = []
        k.releaseAll(); k.releaseAll()
        XCTAssertEqual(events.map(code), [0, 56])
        XCTAssertFalse(events[1].flags.contains(.maskShift))
    }

    func testCapsLockTravelsAsState() {
        let k = make()
        k.handle(usage: 4, down: true, capsLock: true)
        XCTAssertTrue(events[0].flags.contains(.maskAlphaShift))
    }

    func testHeldKeyRepeatsUntilReleased() {
        let k = make(delay: 0.02, interval: 0.02)
        k.handle(usage: 4, down: true, capsLock: false)
        Thread.sleep(forTimeInterval: 0.3)
        k.handle(usage: 4, down: false, capsLock: false)
        eventsLock.lock(); let count = events.count; let last = events.last!; let second = events[1]; eventsLock.unlock()
        XCTAssertGreaterThan(count, 3)
        XCTAssertEqual(second.getIntegerValueField(.keyboardEventAutorepeat), 1)
        XCTAssertEqual(last.type, .keyUp)
        Thread.sleep(forTimeInterval: 0.1)
        eventsLock.lock(); XCTAssertEqual(events.count, count); eventsLock.unlock()
    }
}

final class HeldKeysTests: XCTestCase {
    func testSwallowedCommandUpIsReleasedByTheNextKey() {
        var keys = HeldKeys()
        _ = keys.press(227, reported: [.command])
        XCTAssertEqual(keys.press(4, reported: []),
                       [.init(usage: 227, down: false), .init(usage: 4, down: true)])
    }

    func testOptionTabIsCommandTabUntilOptionIsReleased() {
        var keys = HeldKeys()
        XCTAssertEqual(keys.press(226, reported: [.option]), [.init(usage: 226, down: true)])
        XCTAssertEqual(keys.press(43, reported: [.option]),
                       [.init(usage: 226, down: false), .init(usage: 227, down: true), .init(usage: 43, down: true)])
        XCTAssertEqual(keys.release(43), [.init(usage: 43, down: false)])
        XCTAssertEqual(keys.press(43, reported: [.option]), [.init(usage: 43, down: true)])
        XCTAssertEqual(keys.release(226), [.init(usage: 227, down: false)])
        // Option is an ordinary Option again.
        XCTAssertEqual(keys.press(226, reported: [.option]), [.init(usage: 226, down: true)])
        XCTAssertEqual(keys.press(8, reported: [.option]), [.init(usage: 8, down: true)])
    }

    func testControlOptionSpaceIsLeftAlone() {
        var keys = HeldKeys()
        _ = keys.press(224, reported: [.control])
        _ = keys.press(226, reported: [.control, .option])
        XCTAssertEqual(keys.press(44, reported: [.control, .option]), [.init(usage: 44, down: true)])
    }

    func testHeldModifierStaysAndCapsLockIsNotAKey() {
        var keys = HeldKeys()
        XCTAssertEqual(keys.press(229, reported: [.shift]), [.init(usage: 229, down: true)])
        XCTAssertEqual(keys.press(4, reported: [.shift]), [.init(usage: 4, down: true)])
        XCTAssertEqual(keys.press(57, reported: [.shift]), [])
        XCTAssertTrue(keys.clear())
        XCTAssertEqual(keys.release(4), [])
        XCTAssertFalse(keys.clear())
    }
}
