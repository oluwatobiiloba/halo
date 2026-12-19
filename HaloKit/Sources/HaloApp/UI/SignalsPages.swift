import SwiftUI
import HaloKit
import HaloShared

// MARK: - Alerts

struct AlertsPage: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "Alerts", subtitle: "Flash the logo when something needs you. Every alert plays a pattern you can change.")
                .padding(.bottom, 4)
            if (model.settings.callsEnabled || model.settings.notificationsEnabled) && !model.accessibilityTrusted {
                accessibilityBanner
            }
            callsCard
            notificationsCard
            meetingsCard
            HStack(alignment: .top, spacing: 10) {
                Card(fillHeight: true) {
                    CardHeader(title: "On Air", detail: "Glows steadily while any app uses the mic or camera.") {
                        Toggle("On Air", isOn: $model.settings.onAirEnabled).labelsHidden().toggleStyle(.switch).tint(Palette.toggleOn)
                    }
                    if model.settings.onAirEnabled {
                        LabeledSlider(title: "Brightness", valueText: "\(Int(model.settings.onAirLevel * 100))%",
                                      value: $model.settings.onAirLevel, range: 0.2...1)
                    }
                }
                Card(fillHeight: true) {
                    CardHeader(title: "Command finished", detail: "Blinks when a Terminal command of 20 s or more ends.") {
                        Toggle("Command finished", isOn: $model.settings.commandAlerts).labelsHidden().toggleStyle(.switch).tint(Palette.toggleOn)
                    }
                    Button("Set up in Automation") { model.settingsPage = .automation }
                        .buttonStyle(.plain).foregroundStyle(Palette.accent).font(.system(size: 12))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var accessibilityBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "checkmark.shield").font(.system(size: 20)).foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Calls and notifications need Accessibility access").fontWeight(.semibold)
                Text("Halo reads the text of banners on screen, matches it against your rules, then forgets it.")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Allow…") { model.requestAccessibility() }.buttonStyle(PrimaryButtonStyle())
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .background(Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.accent.opacity(0.3)))
    }

    private var callRuleIndex: Int? { model.settings.notificationRules.firstIndex { $0.isCall } }

    private var callsCard: some View {
        Card {
            CardHeader(title: "Incoming calls", detail: "Fast flicker for as long as the call banner is on screen.") {
                if let i = callRuleIndex {
                    PatternPicker(selection: $model.settings.notificationRules[i].pattern, patterns: model.settings.allPatterns)
                }
                Toggle("Incoming calls", isOn: $model.settings.callsEnabled).labelsHidden().toggleStyle(.switch).tint(Palette.toggleOn)
            }
            HStack(spacing: 6) {
                ForEach(["FaceTime", "iPhone calls", "Zoom", "Teams", "Slack huddles", "WhatsApp"], id: \.self) { Chip(text: $0) }
            }
        }
    }

    private var notificationsCard: some View {
        Card {
            CardHeader(title: "Notifications", detail: "A rule matches when a banner contains any of its words, such as an app or a sender.") {
                Toggle("Notifications", isOn: $model.settings.notificationsEnabled).labelsHidden().toggleStyle(.switch).tint(Palette.toggleOn)
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
                GridRow {
                    Text("Rule")
                    Text("Matches")
                    Text("Pattern")
                    Text("On").gridColumnAlignment(.trailing)
                    Text("")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.tertiary)
                .padding(.bottom, 8)
                ForEach($model.settings.notificationRules) { $rule in
                    if !rule.isCall {
                        Divider().overlay(Palette.line).gridCellUnsizedAxes(.horizontal)
                        GridRow {
                            TextField("Name", text: $rule.name).textFieldStyle(.plain).fontWeight(.semibold)
                                .frame(minWidth: 90)
                            TextField("Words, separated by commas", text: Binding(
                                get: { rule.keywords.joined(separator: ", ") },
                                set: { rule.keywords = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
                            ))
                            .textFieldStyle(.plain)
                            .foregroundStyle(Palette.secondary)
                            .frame(minWidth: 160)
                            PatternPicker(selection: $rule.pattern, patterns: model.settings.allPatterns)
                            Toggle(rule.name, isOn: $rule.enabled).labelsHidden().toggleStyle(.switch).controlSize(.mini).tint(Palette.toggleOn)
                            Button {
                                model.settings.notificationRules.removeAll { $0.id == rule.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.tertiary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove rule")
                            .accessibilityLabel("Remove \(rule.name)")
                        }
                        .frame(minHeight: 40)
                    }
                }
            }
            .font(.system(size: 12.5))
            Button {
                model.settings.notificationRules.append(NotificationRule(name: "New rule", keywords: [], pattern: Pattern.notification.name))
            } label: {
                Label("Add rule", systemImage: "plus")
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private var meetingsCard: some View {
        Card {
            CardHeader(title: "Meetings", detail: "From your calendar. All-day, cancelled and declined events are skipped.") {
                Toggle("Meetings", isOn: $model.settings.meetingsEnabled).labelsHidden().toggleStyle(.switch).tint(Palette.toggleOn)
            }
            if model.settings.meetingsEnabled && !model.calendarAccess {
                HStack {
                    Label("Halo needs Calendar access.", systemImage: "exclamationmark.triangle").font(.system(size: 12))
                    Spacer()
                    Button("Allow…") { model.requestCalendar() }.buttonStyle(PrimaryButtonStyle())
                }
            }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1).padding(.horizontal, 6).offset(y: 5)
                HStack(alignment: .top, spacing: 10) {
                    milestone("5 min before", "Slow pulse", dot: Color(hex: 0x8A9BC0), glow: 0)
                    milestone("1 min before", "Faster pulse", dot: Palette.accentText, glow: 3)
                    milestone("Start", "Double blink", dot: Palette.glow, glow: 6)
                }
            }
            .padding(.top, 4)
        }
    }

    private func milestone(_ title: String, _ detail: String, dot: Color, glow: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Circle().fill(dot).frame(width: 11, height: 11).shadow(color: dot.opacity(0.8), radius: glow).padding(.bottom, 6)
            Text(title).fontWeight(.semibold)
            Text(detail).font(.system(size: 12)).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A compact menu of pattern names.
struct PatternPicker: View {
    @Binding var selection: String
    let patterns: [Pattern]

    var body: some View {
        Picker("Pattern", selection: $selection) {
            ForEach(patterns) { Text($0.name).tag($0.name) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}

// MARK: - Agents

struct AgentsPage: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Agents", subtitle: "Let the logo show what Claude Code and Codex are doing, so you can look away while they work.")
            HStack(alignment: .top, spacing: 12) {
                ForEach(HookInstaller.Target.allCases, id: \.self) { agentCard($0) }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("What the logo shows").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0xC9CED6))
                HStack(alignment: .top, spacing: 12) {
                    stateTile(.working, "Working", "Quick breathing while the agent thinks or runs tools.")
                    stateTile(.waiting, "Waiting", "A soft glow once it has answered and you're at the keyboard.")
                    stateTile(.needsYou, "Needs you", "Double blinks for a permission prompt, or when it finished while you were away.")
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            rightNow
        }
    }

    private func agentCard(_ target: HookInstaller.Target) -> some View {
        let status = model.hookStatus[target]
        let connected = status == .installed
        return Card {
            HStack {
                Text(target.displayName).font(.system(size: 15, weight: .semibold))
                Spacer()
                Chip(text: statusText(status), highlighted: connected)
            }
            Text(target.settingsURL(home: FileManager.default.homeDirectoryForCurrentUser).path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.system(size: 12, design: .monospaced)).foregroundStyle(Color(hex: 0xC9CED6))
                .textSelection(.enabled)
            Text(note(target, connected: connected))
                .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if connected {
                Button("Disconnect") { model.disconnect(target) }.buttonStyle(SecondaryButtonStyle())
            } else {
                Button(status == .outdated ? "Repair" : "Connect") { model.connect(target) }.buttonStyle(PrimaryButtonStyle())
            }
        }
    }

    private func note(_ target: HookInstaller.Target, connected: Bool) -> String {
        switch (target, connected) {
        case (.codex, _): "After connecting, run /hooks in Codex once and trust Halo's hooks."
        case (.claude, true): "New Claude Code sessions report to Halo. A backup was saved before the file changed."
        case (.claude, false): "Adds Halo's hooks; everything else in the file stays exactly as it is."
        }
    }

    private func statusText(_ status: HookInstaller.Status?) -> String {
        switch status {
        case .installed?: "Connected"
        case .notInstalled?, nil: "Not connected"
        case .outdated?: "Needs repair"
        case .unreadable?: "Can't read file"
        }
    }

    private func stateTile(_ style: DemoGlowRing.Style, _ title: String, _ detail: String) -> some View {
        Card(padding: 12, fillHeight: true) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.lid)
                DemoGlowRing(style: style, size: 48)
            }
            .frame(height: 104)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold)
                Text(detail).font(.system(size: 12)).foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var rightNow: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Circle()
                    .fill(model.agentState == nil ? Color(hex: 0x3A3F48) : Palette.glow)
                    .frame(width: 8, height: 8)
                    .shadow(color: model.agentState == nil ? .clear : Palette.glowHalo.opacity(0.7), radius: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Right now")
                    Text(model.agentSessions == 0 ? "No sessions running" : "\(model.agentSessions) session\(model.agentSessions == 1 ? "" : "s")")
                        .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                }
                Spacer()
                Text(stateText).font(.system(size: 12)).foregroundStyle(model.agentState == nil ? Palette.secondary : Palette.accentText)
            }
            .frame(minHeight: 52)
            if model.settings.mode != .agents {
                Divider().overlay(Palette.line)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("The logo is in \(model.settings.mode.title) mode")
                        Text("Switch to Agents mode to see these states on the lid.")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    Button("Use Agents mode") { model.settings.mode = .agents }.buttonStyle(PrimaryButtonStyle())
                }
                .frame(minHeight: 52)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
    }

    private var stateText: String {
        switch model.agentState {
        case nil: "Idle"
        case .waiting?: "Waiting"
        case .working?: "Working"
        case .needsYou?: "Needs you"
        }
    }
}

// MARK: - Focus timer

struct FocusPage: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Focus timer", subtitle: "The logo dims across a focus session, blinks when it ends, then breathes through the break.")
            Card {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        switch model.focusPhase {
                        case .idle:
                            Text("Ready").font(.system(size: 15, weight: .semibold))
                            Text("\(Int(model.settings.focusMinutes)) minutes of focus, then a \(Int(model.settings.breakMinutes))-minute break.")
                                .foregroundStyle(Palette.secondary)
                        case .focus, .rest:
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                let remaining = Int(model.focus.remaining ?? 0)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(model.focusPhase.isRest ? "Break" : "Focusing").font(.system(size: 15, weight: .semibold))
                                    Text("\(remaining / 60):\(String(format: "%02d", remaining % 60)) left")
                                        .font(.system(size: 13).monospacedDigit()).foregroundStyle(Palette.secondary)
                                }
                            }
                        }
                    }
                    Spacer()
                    if model.focusPhase == .idle {
                        Button("Start focus") { model.focus.startFocus() }.buttonStyle(PrimaryButtonStyle())
                    } else {
                        Button("Skip") { model.focus.advance() }.buttonStyle(SecondaryButtonStyle())
                        Button("Stop") { model.focus.stop() }.buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
            Card {
                Stepper(value: $model.settings.focusMinutes, in: 5...120, step: 5) {
                    Text("Focus: \(Int(model.settings.focusMinutes)) minutes")
                }
                Divider().overlay(Palette.line)
                Stepper(value: $model.settings.breakMinutes, in: 1...60) {
                    Text("Break: \(Int(model.settings.breakMinutes)) minutes")
                }
            }
        }
    }
}
