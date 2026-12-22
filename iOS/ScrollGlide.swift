import CoreGraphics
import Foundation

/// The coast after a trackpad scroll is let go, in view points.
/// Decays like UIScrollView's normal rate (0.998 per millisecond).
struct ScrollGlide {
    private static let decay = -1000 * log(0.998)   // per second
    static let minimumStart: Double = 50            // points per second
    private static let minimumSpeed: Double = 15

    private var velocity: CGPoint
    private var remainder = CGPoint.zero

    /// nil when the release was too slow to coast.
    init?(velocity: CGPoint) {
        guard hypot(velocity.x, velocity.y) >= Self.minimumStart else { return nil }
        self.velocity = velocity
    }

    var isFinished: Bool { hypot(velocity.x, velocity.y) < Self.minimumSpeed }

    /// Whole points to scroll after `dt` seconds. The Mac rounds each scroll
    /// to a point, so fractions are carried over instead of being lost.
    mutating func advance(by dt: TimeInterval) -> CGPoint {
        let keep = exp(-Self.decay * dt)
        remainder.x += velocity.x * (1 - keep) / Self.decay
        remainder.y += velocity.y * (1 - keep) / Self.decay
        velocity.x *= keep
        velocity.y *= keep
        let whole = CGPoint(x: remainder.x.rounded(.towardZero), y: remainder.y.rounded(.towardZero))
        remainder.x -= whole.x
        remainder.y -= whole.y
        return whole
    }
}
