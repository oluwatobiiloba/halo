import SwiftUI
import HaloKit
import HaloShared

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }
            AlertSettings().tabItem { Label("Alerts", systemImage: "bell") }
            AgentSettings().tabItem { Label("Agents", systemImage: "sparkles") }
            PatternSettings().tabItem { Label("Patterns", systemImage: "waveform.path") }
            AutomationSettings().tabItem { Label("Automation", systemImage: "terminal") }
            DiagnosticsSettings().tabItem { Label("Diagnostics", systemImage: "stethoscope") }
        }
        .frame(width: 560, height: 520)
    }
}

// MARK: - General

struct GeneralSettings: View {
    @Bindable private var model = AppModel.shared
    @State private var launchAtLogin = AppModel.shared.launchAtLogin

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in model.launchAtLogin = on; launchAtLogin = model.launchAtLogin }
                Toggle("Turn on or off with ⌃⌘B", isOn: $model.settings.hotkeyEnabled)
            }
            Section("Brightness") {
                Toggle("Match screen brightness", isOn: $model.settings.matchScreen)
                Text("When on, the logo rises and falls with the screen and the slider sets how much brighter or dimmer. Battery mode ignores this.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Allow full brightness in any room", isOn: $model.settings.allowFullBrightness)
                Text("macOS caps the logo in dark rooms. This lifts the cap while Halo runs; Apple's cap comes back when you quit.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Lid closed") {
                Toggle("Keep glowing when closed", isOn: $model.settings.keepGlowingWhenClosed)
                Toggle("Sleep light (slow breathe when closed)", isOn: $model.settings.sleepLight)
                Text("With an external display the Mac stays awake by itself. Without one, Halo keeps it awake for up to 30 minutes, and stops early if the Mac gets hot.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Modes") {
                LabeledContent("Breathe speed") {
                    Slider(value: Binding(get: { 10 - model.settings.breathePeriod }, set: { model.settings.breathePeriod = 10 - $0 }), in: 0...8) {
                        EmptyView()
                    } minimumValueLabel: { Text("Slow") } maximumValueLabel: { Text("Fast") }
                }
                LabeledContent("Music intensity") {
                    Slider(value: $model.settings.musicIntensity, in: 0...1) {
                        EmptyView()
                    } minimumValueLabel: { Text("Subtle") } maximumValueLabel: { Text("Flash") }
                }
                Toggle("Classic Music mode", isOn: $model.settings.musicClassic)
                Text("Music and Mic only measure loudness and beats as sound plays. Nothing is recorded or saved. Music asks for System Audio Recording permission the first time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Alerts

struct AlertSettings: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        Form {
            Section("Calls and notifications") {
                Toggle("Flicker for incoming calls", isOn: $model.settings.callsEnabled)
                Toggle("Flash for notifications", isOn: $model.settings.notificationsEnabled)
                if (model.settings.callsEnabled || model.settings.notificationsEnabled) && !model.accessibilityTrusted {
                    HStack {
                        Label("Halo needs Accessibility access to see notification banners.", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                        Spacer()
                        Button("Allow…") { model.requestAccessibility() }
                    }
                }
                ForEach($model.settings.notificationRules) { $rule in
                    RuleRow(rule: $rule, patterns: model.settings.allPatterns)
                }
                .onDelete { model.settings.notificationRules.remove(atOffsets: $0) }
                Button("Add rule") {
                    model.settings.notificationRules.append(NotificationRule(name: "New rule", keywords: [], pattern: Pattern.notification.name))
                }
                Text("A rule matches when a banner contains any of its words, such as an app name or a sender. Banner text is read on screen, matched and then forgotten.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Meetings") {
                Toggle("Remind me before meetings", isOn: $model.settings.meetingsEnabled)
                if model.settings.meetingsEnabled && !model.calendarAccess {
                    HStack {
                        Label("Halo needs Calendar access.", systemImage: "exclamationmark.triangle").font(.caption)
                        Spacer()
                        Button("Allow…") { model.requestCalendar() }
                    }
                }
                Text("Slow pulse 5 minutes before, faster at 1 minute, double blink at the start. All-day, cancelled and declined events are skipped.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("On Air") {
                Toggle("Glow while the mic or camera is in use", isOn: $model.settings.onAirEnabled)
                LabeledContent("Brightness") { Slider(value: $model.settings.onAirLevel, in: 0.2...1) }
                    .disabled(!model.settings.onAirEnabled)
            }
            Section("Power") {
                Toggle("Charging light (breathe while charging, steady when full)", isOn: $model.settings.chargingLight)
                Toggle("Blink at 10% battery", isOn: $model.settings.lowBatteryAlert)
            }
            Section("Focus timer") {
                Stepper("Focus: \(Int(model.settings.focusMinutes)) minutes", value: $model.settings.focusMinutes, in: 5...120, step: 5)
                Stepper("Break: \(Int(model.settings.breakMinutes)) minutes", value: $model.settings.breakMinutes, in: 1...60)
                Text("The logo dims across the focus session, blinks when it ends, then breathes slowly through the break.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct RuleRow: View {
    @Binding var rule: NotificationRule
    let patterns: [Pattern]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(isOn: $rule.enabled) { EmptyView() }.labelsHidden()
                TextField("Name", text: $rule.name).textFieldStyle(.plain).fontWeight(.medium)
                if rule.isCall { Text("Call").font(.caption2).padding(.horizontal, 6).background(.quaternary, in: Capsule()) }
                Picker("Pattern", selection: $rule.pattern) {
                    ForEach(patterns) { Text($0.name).tag($0.name) }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            TextField("Words to match, separated by commas", text: Binding(
                get: { rule.keywords.joined(separator: ", ") },
                set: { rule.keywords = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
            ))
            .font(.caption)
        }
    }
}

// MARK: - Agents

struct AgentSettings: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        Form {
            Section {
                Text("Halo adds a small hook to each agent's settings. The hook sends Halo what the agent is doing: working, waiting, or needing you. Disconnecting removes only Halo's entries and leaves the rest of the file exactly as it was.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(HookInstaller.Target.allCases, id: \.self) { target in
                Section(target.displayName) {
                    LabeledContent("Status", value: statusText(model.hookStatus[target]))
                    LabeledContent("Settings file", value: target.settingsURL(home: FileManager.default.homeDirectoryForCurrentUser).path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    HStack {
                        Spacer()
                        if model.hookStatus[target] == .installed {
                            Button("Disconnect") { model.disconnect(target) }
                        } else {
                            Button("Connect") { model.connect(target) }.keyboardShortcut(.defaultAction)
                        }
                    }
                    if target == .codex, model.hookStatus[target] == .installed {
                        Text("In Codex, run /hooks once and trust Halo's hooks.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Light") {
                Text("Working: quick breathing. Waiting: a soft glow. Needs you: double blinks, for a permission prompt or when an agent finishes while you're away.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Use Agents mode") { model.settings.mode = .agents }
                    .disabled(model.settings.mode == .agents)
            }
        }
        .formStyle(.grouped)
        .onAppear { model.refreshHookStatus() }
    }

    private func statusText(_ status: HookInstaller.Status?) -> String {
        switch status {
        case .installed?: "Connected"
        case .notInstalled?, nil: "Not connected"
        case .outdated?: "Points at an old copy of Halo; Connect to fix"
        case .unreadable(let why)?: "Can't read the file: \(why)"
        }
    }
}

// MARK: - Automation

struct AutomationSettings: View {
    @Bindable private var model = AppModel.shared

    private var linkCommand: String { "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(model.helperPath)' /usr/local/bin/halo" }

    var body: some View {
        Form {
            Section("Command line") {
                CopyRow(label: "Install the halo command", text: linkCommand)
                Text("Then try `halo flash`, `halo level 40`, `halo mode breathe`, `halo morse sos` or `halo help`.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Command finished") {
                Toggle("Blink when a long command finishes", isOn: $model.settings.commandAlerts)
                CopyRow(label: "Add to ~/.zshrc", text: "eval \"$(halo shell-init zsh)\"")
                Picker("Success", selection: $model.settings.commandSuccessPattern) {
                    ForEach(model.settings.allPatterns) { Text($0.name).tag($0.name) }
                }
                Picker("Failure", selection: $model.settings.commandFailurePattern) {
                    ForEach(model.settings.allPatterns) { Text($0.name).tag($0.name) }
                }
                Text("Commands that run 20 seconds or longer blink when they finish; set HALO_MIN_SECONDS to change that. Scripts can call `halo done --exit $?` themselves.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Links and Shortcuts") {
                CopyRow(label: "Flash", text: "halo://flash?pattern=Double%20blink")
                CopyRow(label: "Brightness", text: "halo://level?value=40")
                CopyRow(label: "Mode", text: "halo://mode?name=breathe")
                CopyRow(label: "On / off", text: "halo://toggle")
                Text("Shortcuts has Flash Logo, Set Logo Brightness, Set Logo Mode and Turn Logo On or Off actions. Use them from Focus modes, a time-of-day automation, or Home Assistant through a Shortcut.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct CopyRow: View {
    let label: String
    let text: String
    @State private var copied = false

    var body: some View {
        LabeledContent(label) {
            HStack {
                Text(text).font(.caption.monospaced()).textSelection(.enabled).lineLimit(2).truncationMode(.middle)
                Button(copied ? "Copied" : "Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                }
                .controlSize(.small)
            }
        }
    }
}

// MARK: - Diagnostics

struct DiagnosticsSettings: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        Form {
            Section("Logo") {
                LabeledContent("Supported", value: model.isSupported ? "Yes" : "No: no logo LED found")
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    let state = model.logo.readState()
                    VStack(alignment: .leading, spacing: 4) {
                        row("Mode", model.logo.readMode().map { $0 == 0 ? "Off (0)" : "On (\($0))" } ?? "–")
                        row("Logo", state.map { String(format: "%.1f nits", $0.finalNits) } ?? "–")
                        row("Screen", state.map { String(format: "%.1f nits", $0.displayNits) } ?? "–")
                        row("Room light", state.map { String(format: "%.0f lux", $0.lux) } ?? "–")
                        row("Limits", state.map { String(format: "%.1f – %.0f nits", $0.minNits, $0.maxNits) } ?? "–")
                        row("Showing", model.statusText)
                    }
                    .font(.caption.monospacedDigit())
                }
            }
            Section("Lid") {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    VStack(alignment: .leading, spacing: 4) {
                        row("Lid", model.lidClosed ? "Closed" : "Open")
                        row("Keeping awake", model.sleepPreventer.isActive ? "Yes" : "No")
                        if let ok = model.sleepPreventer.isClamshellOverrideAvailable {
                            row("Lid sleep", ok ? "Override accepted" : "Override refused by macOS")
                        }
                    }
                    .font(.caption)
                }
            }
            Section("Recovery") {
                Button("Restore Apple defaults") { model.restoreAppleDefaults() }
                Text("Puts back Apple's brightness curves and limits. Halo also does this when it quits. If Halo is gone and the logo stays off, run: sudo defaults delete com.apple.CoreBrightness LEBacklightMode")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label).foregroundStyle(.secondary).frame(width: 90, alignment: .leading); Text(value) }
    }
}
