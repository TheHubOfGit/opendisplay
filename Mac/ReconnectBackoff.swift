import Foundation

/// How long to wait before bringing back a session that ended without the user
/// asking. The first wait outlasts a locking receiver, which can still accept
/// for up to a second; repeated failures back off.
struct ReconnectBackoff {
    static let first: TimeInterval = 2
    static let longest: TimeInterval = 30
    /// A session that lived this long was healthy: start over.
    static let healthy: TimeInterval = 60

    private var attempts: [String: Int] = [:]

    mutating func delay(for id: String, sessionLasted: TimeInterval) -> TimeInterval {
        let attempt = sessionLasted >= Self.healthy ? 0 : attempts[id, default: 0]
        attempts[id] = attempt + 1
        return min(Self.first * pow(2, Double(min(attempt, 10))), Self.longest)
    }
}
