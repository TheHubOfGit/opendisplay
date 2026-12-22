import XCTest

final class ScrollGlideTests: XCTestCase {
    private func run(_ v: CGPoint, hz: Double) -> (total: CGPoint, seconds: Double) {
        guard var glide = ScrollGlide(velocity: v) else { return (.zero, 0) }
        var total = CGPoint.zero, frames = 0.0
        while !glide.isFinished, frames < 10_000 {
            let d = glide.advance(by: 1 / hz)
            XCTAssertEqual(d.y, d.y.rounded())
            total.x += d.x; total.y += d.y; frames += 1
        }
        return (total, frames / hz)
    }

    func testSlowReleaseDoesNotGlide() {
        XCTAssertNil(ScrollGlide(velocity: CGPoint(x: 10, y: 20)))
    }

    func testGlideCoversHalfASecondOfVelocityAndStops() {
        let r = run(CGPoint(x: 0, y: -2000), hz: 120)
        XCTAssertEqual(r.total.y, -1000, accuracy: 15)
        XCTAssertEqual(r.total.x, 0)
        XCTAssertLessThan(r.seconds, 3)
    }

    func testDistanceDoesNotDependOnRefreshRate() {
        let v = CGPoint(x: 300, y: 1500)
        let a = run(v, hz: 60).total, b = run(v, hz: 120).total
        XCTAssertEqual(a.x, b.x, accuracy: 2)
        XCTAssertEqual(a.y, b.y, accuracy: 2)
    }
}
