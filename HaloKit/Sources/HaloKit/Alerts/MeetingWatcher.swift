import Foundation
import EventKit
import HaloShared

/// Reminds you of meetings with the logo: a slow pulse 5 minutes before, faster at 1 minute,
/// and a double blink at the start. Skips all-day, cancelled and declined events.
@MainActor
public final class MeetingWatcher {
    public struct Reminder: Sendable {
        public var lead: TimeInterval
        public var pattern: Pattern
        public init(lead: TimeInterval, pattern: Pattern) { self.lead = lead; self.pattern = pattern }
    }

    public var reminders: [Reminder] = [
        Reminder(lead: 5 * 60, pattern: .meetingSoon),
        Reminder(lead: 60, pattern: .meetingImminent),
        Reminder(lead: 0, pattern: .meetingNow),
    ]
    public var onReminder: ((Pattern, String) -> Void)?
    /// Upcoming meeting title and start, for the menu.
    public private(set) var next: (title: String, start: Date)?

    private let store = EKEventStore()
    private var timer: Timer?
    private var fired: Set<String> = []

    public init() {}

    public static var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    public func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    public func start() {
        guard timer == nil else { return }
        check()
        let t = Timer(timeInterval: 15, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() { timer?.invalidate(); timer = nil }

    public func check(now: Date = Date()) {
        guard Self.hasAccess else { return }
        let lookahead = (reminders.map(\.lead).max() ?? 0) + 60
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-120), end: now.addingTimeInterval(lookahead + 3600), calendars: nil)
        let events = store.events(matching: predicate).filter(Self.counts).sorted { $0.startDate < $1.startDate }
        next = events.first { $0.startDate > now }.map { ($0.title ?? "Meeting", $0.startDate) }

        for event in events {
            for reminder in reminders {
                let fireAt = event.startDate.addingTimeInterval(-reminder.lead)
                // Fire inside a 60 s window so a 15 s polling interval can't miss it, and never late.
                guard now >= fireAt, now < fireAt.addingTimeInterval(60) else { continue }
                let key = "\(event.calendarItemIdentifier)|\(event.startDate.timeIntervalSince1970)|\(reminder.lead)"
                guard !fired.contains(key) else { continue }
                fired.insert(key)
                onReminder?(reminder.pattern, event.title ?? "Meeting")
            }
        }
        if fired.count > 500 { fired.removeAll() }
    }

    static func counts(_ event: EKEvent) -> Bool {
        if event.isAllDay || event.status == .canceled { return false }
        if let me = event.attendees?.first(where: \.isCurrentUser), me.participantStatus == .declined { return false }
        return true
    }
}
