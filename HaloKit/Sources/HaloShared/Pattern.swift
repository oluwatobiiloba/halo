import Foundation

/// A light pattern: a list of steps the logo plays in order, optionally repeated.
///
/// The hardware has two fast primitives, on/off with a fade (milliseconds) and a slower
/// brightness level (about 0.5 s to settle), so a step says whether the light is on, how long the
/// on/off fade takes, which level to aim for, and how long to hold before the next step.
public struct Pattern: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { name }
    public var name: String
    public var steps: [Step]
    /// How many times to play the steps. 0 = loop until stopped.
    public var repeats: Int

    public init(name: String, steps: [Step], repeats: Int = 1) {
        self.name = name
        self.steps = steps
        self.repeats = repeats
    }

    public struct Step: Codable, Sendable, Equatable, Hashable {
        public var on: Bool
        /// Brightness 0...1 while on. nil keeps whatever level is current.
        public var level: Double?
        /// Seconds the on/off transition takes.
        public var fade: Double
        /// Seconds to stay in this step (the fade runs inside this time).
        public var hold: Double

        public init(on: Bool, level: Double? = nil, fade: Double = 0.05, hold: Double) {
            self.on = on
            self.level = level
            self.fade = fade
            self.hold = hold
        }
    }

    /// Length of one pass through the steps.
    public var cycleDuration: Double { steps.reduce(0) { $0 + max(0, $1.hold) } }

    /// Total length, or nil if it loops forever.
    public var totalDuration: Double? { repeats == 0 ? nil : cycleDuration * Double(repeats) }

    /// The step active `elapsed` seconds after the pattern started, or nil once it has finished.
    public func step(at elapsed: Double) -> Step? {
        let cycle = cycleDuration
        guard cycle > 0, !steps.isEmpty, elapsed >= 0 else { return nil }
        if let total = totalDuration, elapsed >= total { return nil }
        var t = elapsed.truncatingRemainder(dividingBy: cycle)
        for step in steps {
            if t < step.hold { return step }
            t -= step.hold
        }
        return steps.last
    }
}

// MARK: - Built-in patterns

public extension Pattern {
    static func blinks(_ count: Int, on: Double = 0.18, off: Double = 0.18, fade: Double = 0.04, level: Double? = nil, name: String) -> Pattern {
        var steps: [Step] = []
        for _ in 0..<count {
            steps.append(Step(on: false, fade: fade, hold: off))
            steps.append(Step(on: true, level: level, fade: fade, hold: on))
        }
        return Pattern(name: name, steps: steps)
    }

    static let doubleBlink = Pattern(name: "Double blink", steps: [
        Step(on: false, fade: 0.04, hold: 0.12), Step(on: true, level: 1, fade: 0.04, hold: 0.12),
        Step(on: false, fade: 0.04, hold: 0.12), Step(on: true, level: 1, fade: 0.04, hold: 0.9),
    ], repeats: 1)

    static let notification = blinks(2, name: "Notification")
    static let success = blinks(2, on: 0.25, off: 0.2, name: "Success")
    static let failure = blinks(5, on: 0.09, off: 0.09, fade: 0.02, name: "Failure")

    /// Fast flicker for incoming calls; loops until the call banner goes away.
    static let callFlicker: Pattern = {
        var p = blinks(6, on: 0.08, off: 0.08, fade: 0.02, level: 1, name: "Incoming call")
        p.steps.append(Step(on: true, level: 1, fade: 0.05, hold: 0.6))
        p.repeats = 0
        return p
    }()

    static let meetingSoon = Pattern(name: "Meeting in 5 minutes", steps: [
        Step(on: false, fade: 1.2, hold: 1.4), Step(on: true, level: 0.8, fade: 1.2, hold: 1.4),
    ], repeats: 5)

    static let meetingImminent = Pattern(name: "Meeting in 1 minute", steps: [
        Step(on: false, fade: 0.4, hold: 0.5), Step(on: true, level: 1, fade: 0.4, hold: 0.5),
    ], repeats: 12)

    static let meetingNow: Pattern = {
        var p = doubleBlink
        p.name = "Meeting starting"
        p.repeats = 3
        return p
    }()

    static let lowBattery = blinks(3, on: 0.3, off: 0.3, fade: 0.1, name: "Low battery")
    static let focusDone = blinks(4, on: 0.35, off: 0.35, fade: 0.15, level: 1, name: "Focus session done")

    static let builtIns: [Pattern] = [
        doubleBlink, notification, success, failure, callFlicker,
        meetingSoon, meetingImminent, meetingNow, lowBattery, focusDone,
    ]

    static func builtIn(named name: String) -> Pattern? {
        builtIns.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

// MARK: - Morse code

public enum Morse {
    static let table: [Character: String] = [
        "a": ".-", "b": "-...", "c": "-.-.", "d": "-..", "e": ".", "f": "..-.", "g": "--.", "h": "....",
        "i": "..", "j": ".---", "k": "-.-", "l": ".-..", "m": "--", "n": "-.", "o": "---", "p": ".--.",
        "q": "--.-", "r": ".-.", "s": "...", "t": "-", "u": "..-", "v": "...-", "w": ".--", "x": "-..-",
        "y": "-.--", "z": "--..", "0": "-----", "1": ".----", "2": "..---", "3": "...--", "4": "....-",
        "5": ".....", "6": "-....", "7": "--...", "8": "---..", "9": "----.", ".": ".-.-.-", ",": "--..--",
        "?": "..--..", "!": "-.-.--", "/": "-..-.", "@": ".--.-.", "-": "-....-",
    ]

    /// The dot/dash string for `text`, letters separated by spaces and words by " / ".
    public static func code(for text: String) -> String {
        text.lowercased().split(separator: " ", omittingEmptySubsequences: true).map { word in
            word.compactMap { table[$0] }.joined(separator: " ")
        }.filter { !$0.isEmpty }.joined(separator: " / ")
    }

    /// A pattern that flashes `text` in Morse code. Standard timing: dot = 1 unit, dash = 3,
    /// gap inside a letter = 1, between letters = 3, between words = 7. The light is on for
    /// symbols and off in the gaps.
    public static func pattern(for text: String, unit: Double = 0.18, level: Double = 1) -> Pattern {
        var steps: [Pattern.Step] = [Pattern.Step(on: false, fade: 0.03, hold: unit * 3)]
        let words = text.lowercased().split(separator: " ", omittingEmptySubsequences: true)
        for (w, word) in words.enumerated() {
            let letters = word.compactMap { table[$0] }
            for (l, letter) in letters.enumerated() {
                for (s, symbol) in letter.enumerated() {
                    steps.append(.init(on: true, level: level, fade: 0.03, hold: unit * (symbol == "-" ? 3 : 1)))
                    if s < letter.count - 1 { steps.append(.init(on: false, fade: 0.03, hold: unit)) }
                }
                if l < letters.count - 1 { steps.append(.init(on: false, fade: 0.03, hold: unit * 3)) }
            }
            if w < words.count - 1 { steps.append(.init(on: false, fade: 0.03, hold: unit * 7)) }
        }
        steps.append(.init(on: false, fade: 0.03, hold: unit * 3))
        return Pattern(name: "Morse: \(text)", steps: steps)
    }
}
