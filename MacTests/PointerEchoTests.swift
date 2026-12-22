import XCTest

final class PointerEchoTests: XCTestCase {
    private let a = CGPoint(x: 0.2, y: 0.2)
    private let b = CGPoint(x: 0.6, y: 0.6)

    func testMacCursorShowsWithoutALocalPointer() {
        var echo = PointerEcho()
        echo.touched(at: 1)
        echo.macCursorMoved(to: a, visible: true, at: 1.01)
        XCTAssertFalse(echo.hidesMacCursor)
    }

    func testHoverHidesAndAClickAfterAPauseKeepsItHidden() {
        var echo = PointerEcho()
        echo.macCursorMoved(to: a, visible: true, at: 0)
        echo.pointerHovered(at: 1)
        XCTAssertTrue(echo.hidesMacCursor)
        echo.touched(at: 10)
        echo.macCursorMoved(to: b, visible: true, at: 10.1)
        XCTAssertTrue(echo.hidesMacCursor)
    }

    func testMacMouseBringsItBack() {
        var echo = PointerEcho()
        echo.macCursorMoved(to: a, visible: true, at: 0)
        echo.pointerHovered(at: 1)
        echo.macCursorMoved(to: b, visible: true, at: 2)
        XCTAssertFalse(echo.hidesMacCursor)
    }

    func testResentPositionAndLeavingTheDisplayAreNotMovement() {
        var echo = PointerEcho()
        echo.macCursorMoved(to: a, visible: true, at: 0)
        echo.pointerHovered(at: 1)
        echo.macCursorMoved(to: a, visible: true, at: 5)
        echo.macCursorMoved(to: b, visible: false, at: 6)
        XCTAssertTrue(echo.hidesMacCursor)
    }
}
