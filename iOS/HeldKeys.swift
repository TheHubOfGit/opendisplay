import Foundation

/// The hardware keys the Mac has been told are down (USB HID usages).
/// iPadOS can swallow a key-up, for example after a system shortcut, so every
/// key-down also releases modifiers iPadOS no longer reports.
///
/// iPadOS keeps Command-Space and Command-Tab for itself and never shows them
/// to an app. Option-Space and Option-Tab stand in: the held Option becomes
/// Command on the Mac until it is let go, so the app switcher stays open.
struct HeldKeys {
    struct Change: Equatable { let usage: Int; let down: Bool }
    /// Left and right usage of each modifier.
    enum Modifier: Int, CaseIterable {
        case control = 224, shift, option, command
        var usages: [Int] { [rawValue, rawValue + 4] }
    }
    private static let capsLock = 57   // travels as state, not as a key

    private static let tab = 43, space = 44

    private var held: Set<Int> = []
    /// Option keys the Mac currently sees as Command.
    private var asCommand: Set<Int> = []

    mutating func press(_ usage: Int, reported: Set<Modifier>) -> [Change] {
        var changes: [Change] = []
        for modifier in Modifier.allCases
        where !reported.contains(modifier) && !modifier.usages.contains(usage) {
            for stale in modifier.usages { changes += release(stale) }
        }
        let standsIn = usage == Self.tab || usage == Self.space
        if standsIn, held.isDisjoint(with: Modifier.command.usages + Modifier.control.usages) {
            for option in Modifier.option.usages where held.contains(option) && !asCommand.contains(option) {
                asCommand.insert(option)
                changes.append(Change(usage: option, down: false))
                changes.append(Change(usage: option + 1, down: true))   // same side's Command
            }
        }
        if usage != Self.capsLock, held.insert(usage).inserted {
            changes.append(Change(usage: usage, down: true))
        }
        return changes
    }

    mutating func release(_ usage: Int) -> [Change] {
        guard held.remove(usage) != nil else { return [] }
        let sent = asCommand.remove(usage) == nil ? usage : usage + 1
        return [Change(usage: sent, down: false)]
    }

    /// Returns whether anything was down.
    mutating func clear() -> Bool {
        defer { held = []; asCommand = [] }
        return !held.isEmpty
    }
}
