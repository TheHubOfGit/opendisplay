import AppKit
import CoreGraphics

/// Types the receiver's hardware keyboard on this Mac.
///
/// Keys arrive as USB HID usages (physical positions), so this Mac's keyboard
/// layout and input method decide what they mean. The key table follows the
/// draft in https://github.com/peetzweg/opendisplay/pull/316.
///
/// Called from the sender queue, the repeat timer and `stop()`, hence the lock.
final class KeyInjector {
    private let source = CGEventSource(stateID: .privateState)
    private let post: (CGEvent) -> Void
    private let repeatTiming: () -> (delay: TimeInterval, interval: TimeInterval)
    private let lock = NSLock()
    private let repeatQueue = DispatchQueue(label: "sender.keyRepeat", qos: .userInteractive)
    private var held: [Int] = []   // in press order
    private var capsLock = false
    private var repeatTimer: DispatchSourceTimer?

    /// The HID tap, like the touch events, so that system shortcuts such as
    /// Spotlight and the app switcher see the keys too.
    init(repeatTiming: @escaping () -> (delay: TimeInterval, interval: TimeInterval) = {
             (NSEvent.keyRepeatDelay, NSEvent.keyRepeatInterval)
         },
         post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) {
        self.repeatTiming = repeatTiming
        self.post = post
    }

    deinit { repeatTimer?.cancel() }

    func handle(usage: Int, down: Bool, capsLock: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard Self.keyCodes[usage] != nil else { return }
        self.capsLock = capsLock
        if down {
            guard !held.contains(usage) else { return }
            held.append(usage)
            send(usage, down: true)
            if Self.modifiers[usage] == nil { startRepeat(usage) }
        } else {
            guard let index = held.firstIndex(of: usage) else { return }
            held.remove(at: index)
            if Self.modifiers[usage] == nil { stopRepeat() }
            send(usage, down: false)
        }
    }

    /// Modifiers held on the receiver's keyboard, for its clicks and scrolls.
    var modifierFlags: CGEventFlags {
        lock.lock(); defer { lock.unlock() }
        return held.reduce(into: []) { if let flag = Self.modifiers[$1] { $0.insert(flag) } }
    }

    /// The peer went away or lost focus: nothing may stay pressed.
    func releaseAll() {
        lock.lock(); defer { lock.unlock() }
        stopRepeat()
        // Newest first, so a letter goes up before the modifier it was used with.
        while let usage = held.popLast() { send(usage, down: false) }
    }

    private func send(_ usage: Int, down: Bool, repeated: Bool = false) {
        guard let code = Self.keyCodes[usage],
              let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        // Arrows and function keys carry flags of their own; keep those.
        var flags = event.flags.intersection([.maskNumericPad, .maskSecondaryFn])
        for key in held { if let flag = Self.modifiers[key] { flags.insert(flag) } }
        if capsLock { flags.insert(.maskAlphaShift) }
        event.flags = flags
        if repeated { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        post(event)
    }

    private func startRepeat(_ usage: Int) {
        stopRepeat()
        let timing = repeatTiming()
        guard timing.interval > 0, timing.delay < 60 else { return }   // repeat switched off
        let timer = DispatchSource.makeTimerSource(queue: repeatQueue)
        timer.schedule(deadline: .now() + timing.delay, repeating: timing.interval)
        timer.setEventHandler { [weak self, weak timer] in
            guard let self else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            guard let timer, self.repeatTimer === timer, self.held.contains(usage) else { return }
            self.send(usage, down: true, repeated: true)
        }
        repeatTimer = timer
        timer.resume()
    }

    private func stopRepeat() {
        repeatTimer?.cancel()
        repeatTimer = nil
    }

    private static let modifiers: [Int: CGEventFlags] = [
        224: .maskControl, 225: .maskShift, 226: .maskAlternate, 227: .maskCommand,
        228: .maskControl, 229: .maskShift, 230: .maskAlternate, 231: .maskCommand,
    ]

    /// HID keyboard usage -> macOS virtual key code. Caps Lock is absent: it
    /// travels as state, because a posted Caps Lock key does not toggle.
    private static let keyCodes: [Int: CGKeyCode] = {
        var map: [Int: CGKeyCode] = [
            40: 36, 41: 53, 42: 51, 43: 48, 44: 49, 45: 27, 46: 24,
            47: 33, 48: 30, 49: 42, 50: 42, 51: 41, 52: 39, 53: 50, 54: 43, 55: 47, 56: 44,
            58: 122, 59: 120, 60: 99, 61: 118, 62: 96, 63: 97,
            64: 98, 65: 100, 66: 101, 67: 109, 68: 103, 69: 111,
            73: 114, 74: 115, 75: 116, 76: 117, 77: 119, 78: 121,
            79: 124, 80: 123, 81: 125, 82: 126,
            83: 71, 84: 75, 85: 67, 86: 78, 87: 69, 88: 76, 89: 83, 90: 84, 91: 85,
            92: 86, 93: 87, 94: 88, 95: 89, 96: 91, 97: 92, 98: 82, 99: 65, 100: 10, 103: 81,
            104: 105, 105: 107, 106: 113, 107: 106, 108: 64, 109: 79, 110: 80, 111: 90,
            135: 94, 137: 93, 144: 104, 145: 102,
            224: 59, 225: 56, 226: 58, 227: 55, 228: 62, 229: 60, 230: 61, 231: 54,
        ]
        let letters: [CGKeyCode] = [0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46,
                                    45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6]
        for (i, code) in letters.enumerated() { map[4 + i] = code }
        let digits: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25, 29]
        for (i, code) in digits.enumerated() { map[30 + i] = code }
        return map
    }()
}
