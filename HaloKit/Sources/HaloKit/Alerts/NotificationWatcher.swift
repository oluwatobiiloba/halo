import Foundation
import AppKit
import ApplicationServices
import HaloShared

/// A rule that matches notification banners by the words in them.
public struct NotificationRule: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id = UUID()
    public var name: String
    /// Case-insensitive; a banner matches if it contains any of these.
    public var keywords: [String]
    /// Calls flicker for as long as the banner is on screen.
    public var isCall: Bool
    /// Name of the pattern to play (built-in or custom).
    public var pattern: String
    public var enabled: Bool

    public init(name: String, keywords: [String], isCall: Bool = false, pattern: String, enabled: Bool = true) {
        self.name = name
        self.keywords = keywords
        self.isCall = isCall
        self.pattern = pattern
        self.enabled = enabled
    }

    public func matches(_ text: String) -> Bool {
        guard enabled else { return false }
        let lower = text.lowercased()
        return keywords.contains { !$0.isEmpty && lower.contains($0.lowercased()) }
    }

    public static let defaults: [NotificationRule] = [
        NotificationRule(name: "Incoming calls",
                         keywords: ["incoming call", "is calling", "calling you", "incoming video", "incoming audio",
                                    "facetime video", "facetime audio", "wants to call", "huddle", "ringing"],
                         isCall: true, pattern: Pattern.callFlicker.name),
        NotificationRule(name: "Messages", keywords: ["Messages", "iMessage"], pattern: Pattern.notification.name),
        NotificationRule(name: "Slack", keywords: ["Slack"], pattern: Pattern.notification.name),
        NotificationRule(name: "VIP Mail", keywords: ["VIP"], pattern: Pattern.doubleBlink.name),
    ]
}

/// Watches Notification Center's banners through the Accessibility API.
///
/// macOS has no public "incoming call" or "notification posted" event for other apps, so Halo
/// reads the text of banners on screen. Needs Accessibility permission. Banner text is matched
/// against rules and then dropped; nothing is stored or sent.
@MainActor
public final class NotificationWatcher {
    public var rules: [NotificationRule] = NotificationRule.defaults
    public var onNotification: ((NotificationRule, String) -> Void)?
    public var onCallChange: ((Bool) -> Void)?
    public private(set) var callActive = false

    private var timer: Timer?
    private var seen: Set<String> = []
    private var primed = false

    public init() {}

    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system prompt that sends the user to Privacy & Security → Accessibility.
    public static func requestAccess() {
        let key = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    public func start() {
        guard timer == nil else { return }
        primed = false
        poll()
        let t = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        if callActive { callActive = false; onCallChange?(false) }
    }

    private func poll() {
        guard Self.isTrusted else { return }
        let banners = Self.visibleBanners()
        let current = Set(banners)
        if !primed {
            // Banners already on screen when Halo starts aren't new.
            seen = current
            primed = true
        } else {
            for text in banners where !seen.contains(text) {
                if let rule = rules.first(where: { !$0.isCall && $0.matches(text) }) {
                    onNotification?(rule, text)
                }
            }
            seen = current
        }
        let call = banners.contains { text in rules.contains { $0.isCall && $0.matches(text) } }
        if call != callActive {
            callActive = call
            onCallChange?(call)
        }
    }

    /// The text of each banner currently shown, one string per banner.
    static func visibleBanners() -> [String] {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return [] }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var banners: [String] = []
        for window in children(of: element, attribute: kAXWindowsAttribute) {
            var groups: [AXUIElement] = []
            collectBannerGroups(window, depth: 0, into: &groups)
            for group in groups {
                var texts: [String] = []
                var budget = 60
                collectText(group, depth: 0, budget: &budget, into: &texts)
                let text = texts.joined(separator: " · ")
                if !text.isEmpty { banners.append(text) }
            }
        }
        // The open Notification Center panel lists many old notifications; those aren't banners.
        return banners.count > 6 ? [] : banners
    }

    /// Banners are groups whose subrole or description mentions a notification; fall back to the
    /// window itself when the structure is unfamiliar.
    private static func collectBannerGroups(_ element: AXUIElement, depth: Int, into groups: inout [AXUIElement]) {
        guard depth < 8 else { return }
        let subrole = string(element, kAXSubroleAttribute) ?? ""
        let description = string(element, kAXDescriptionAttribute) ?? ""
        if subrole.localizedCaseInsensitiveContains("notification") || (role(element) == kAXGroupRole && description.localizedCaseInsensitiveContains("notification")) {
            groups.append(element)
            return
        }
        let before = groups.count
        for child in children(of: element, attribute: kAXChildrenAttribute) {
            collectBannerGroups(child, depth: depth + 1, into: &groups)
        }
        if depth == 0, groups.count == before { groups.append(element) }
    }

    private static func collectText(_ element: AXUIElement, depth: Int, budget: inout Int, into texts: inout [String]) {
        guard depth < 12, budget > 0 else { return }
        budget -= 1
        for attribute in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
            if let s = string(element, attribute), !s.isEmpty, !texts.contains(s), s.count < 400 { texts.append(s) }
        }
        for child in children(of: element, attribute: kAXChildrenAttribute) {
            collectText(child, depth: depth + 1, budget: &budget, into: &texts)
        }
    }

    private static func children(of element: AXUIElement, attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return [] }
        return (value as? [AXUIElement]) ?? []
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func role(_ element: AXUIElement) -> String? { string(element, kAXRoleAttribute) }
}
