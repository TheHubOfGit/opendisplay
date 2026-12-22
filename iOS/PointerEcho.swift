import CoreGraphics
import Foundation

/// Decides whether the drawn copy of the Mac's cursor should show.
///
/// With a trackpad or mouse on the iPad, iPadOS draws its own pointer, and
/// hovering does not move the Mac's cursor. Drawing both leaves a stale second
/// arrow behind until the next click. So the drawn one hides as soon as the
/// iPad's pointer is used, and returns when the Mac's cursor moves for a
/// reason other than input made here.
struct PointerEcho {
    /// Mac cursor moves this soon after local input are that input's echo.
    static let echoWindow: TimeInterval = 0.5
    /// Repeats of a position (a reconnect resends it) are not movement.
    static let minimumMove = 0.0005

    private(set) var hidesMacCursor = false
    private var lastLocalInput: TimeInterval = -.infinity
    private var lastPosition: CGPoint?

    /// The iPad's own pointer moved over the video.
    mutating func pointerHovered(at now: TimeInterval) {
        hidesMacCursor = true
        lastLocalInput = now
    }

    /// Any touch or click on the video. It moves the Mac's cursor, which must
    /// not bring the drawn one back while the iPad's pointer is in use.
    mutating func touched(at now: TimeInterval) {
        lastLocalInput = now
    }

    /// The Mac reported its cursor.
    mutating func macCursorMoved(to position: CGPoint, visible: Bool, at now: TimeInterval) {
        guard visible else { return }
        defer { lastPosition = position }
        guard hidesMacCursor, now - lastLocalInput > Self.echoWindow else { return }
        if let last = lastPosition,
           abs(last.x - position.x) < Self.minimumMove,
           abs(last.y - position.y) < Self.minimumMove { return }
        hidesMacCursor = false
    }
}
