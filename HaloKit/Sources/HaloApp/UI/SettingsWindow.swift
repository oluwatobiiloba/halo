import SwiftUI
import HaloKit
import HaloShared

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, modes, lid, alerts, agents, focus, patterns, automation, diagnostics

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .modes: "Modes & brightness"
        case .lid: "Lid & power"
        case .alerts: "Alerts"
        case .agents: "Agents"
        case .focus: "Focus timer"
        case .patterns: "Patterns"
        case .automation: "Automation"
        case .diagnostics: "Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .modes: "sun.max"
        case .lid: "laptopcomputer"
        case .alerts: "bell"
        case .agents: "sparkles"
        case .focus: "timer"
        case .patterns: "waveform.path"
        case .automation: "terminal"
        case .diagnostics: "gauge.with.needle"
        }
    }

    static let groups: [(title: String?, pages: [SettingsPage])] = [
        (nil, [.general]),
        ("Light", [.modes, .lid]),
        ("Signals", [.alerts, .agents, .focus]),
        ("Tools", [.patterns, .automation, .diagnostics]),
    ]
}

/// The Settings window: a grouped sidebar and one page at a time.
struct SettingsWindow: View {
    static let id = "settings"
    @Bindable private var model = AppModel.shared

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar(selection: $model.settingsPage)
            Group {
                if model.settingsPage == .patterns {
                    PatternsPage().padding(EdgeInsets(top: 28, leading: 32, bottom: 24, trailing: 32))
                } else {
                    ScrollView {
                        page.padding(EdgeInsets(top: 28, leading: 32, bottom: 32, trailing: 32))
                    }
                    .scrollIndicators(.automatic)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.window)
        }
        .frame(minWidth: 860, idealWidth: 920, minHeight: 600, idealHeight: 760)
        .foregroundStyle(Palette.text)
        .font(.system(size: 13))
        .tint(Palette.accent)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
        .onAppear { model.refreshHookStatus() }
    }

    @ViewBuilder private var page: some View {
        switch model.settingsPage {
        case .general: GeneralPage()
        case .modes: ModesPage()
        case .lid: LidPage()
        case .alerts: AlertsPage()
        case .agents: AgentsPage()
        case .focus: FocusPage()
        case .patterns: PatternsPage()
        case .automation: AutomationPage()
        case .diagnostics: DiagnosticsPage()
        }
    }
}

struct SettingsSidebar: View {
    @Binding var selection: SettingsPage
    private let model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                LiveGlowRing(preview: model.live, size: 26).frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Halo").font(.system(size: 14, weight: .semibold))
                    Text(model.menuStatus).font(.system(size: 11.5)).foregroundStyle(Palette.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)

            ForEach(Array(SettingsPage.groups.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 2) {
                    if let title = group.title {
                        Text(title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.tertiary)
                            .padding(.horizontal, 10)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(group.pages) { page in item(page) }
                }
            }

            Spacer(minLength: 12)

            VStack(alignment: .leading, spacing: 4) {
                Text("Turn on or off").font(.system(size: 12, weight: .semibold))
                Text("⌃⌘B from any app, or the switch in the menu bar.")
                    .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
        }
        .padding(EdgeInsets(top: 46, leading: 10, bottom: 14, trailing: 10))
        .frame(width: 220)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1) }
    }

    private func item(_ page: SettingsPage) -> some View {
        let selected = selection == page
        return Button {
            selection = page
        } label: {
            HStack(spacing: 10) {
                Image(systemName: page.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Palette.accent : Palette.tertiary)
                    .frame(width: 18)
                Text(page.title).foregroundStyle(selected ? Color.white : Color(hex: 0xD6D9DF))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(selected ? Palette.accent.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - General

struct GeneralPage: View {
    @Bindable private var model = AppModel.shared
    @State private var launchAtLogin = AppModel.shared.launchAtLogin

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "General", subtitle: "How Halo starts, how you reach it, and what it may use.")
            Card {
                SettingToggle(title: "Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        model.launchAtLogin = on
                        launchAtLogin = model.launchAtLogin
                    }
                Divider().overlay(Palette.line)
                SettingToggle(title: "Turn on or off with ⌃⌘B", detail: "Works from any app.", isOn: $model.settings.hotkeyEnabled)
            }
            Card {
                Text("Permissions").font(.system(size: 14, weight: .semibold))
                PermissionRow(title: "Accessibility", detail: "Calls and notifications read banner text on screen.",
                              granted: model.accessibilityTrusted) { model.requestAccessibility() }
                Divider().overlay(Palette.line)
                PermissionRow(title: "Calendar", detail: "Meeting reminders read start times and your responses.",
                              granted: model.calendarAccess) { model.requestCalendar() }
                Divider().overlay(Palette.line)
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Microphone and system audio")
                        Text("macOS asks the first time you use Mic or Music. Only loudness and beats are measured; nothing is recorded.")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
            }
            Card {
                Text("About").font(.system(size: 14, weight: .semibold))
                Text("Halo \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") · MIT License")
                Text("Halo makes no network connections. Everything stays on this Mac.")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let granted: Bool
    let request: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
            }
            Spacer()
            if granted {
                Chip(text: "Allowed", highlighted: true)
            } else {
                Button("Allow…", action: request).buttonStyle(PrimaryButtonStyle())
            }
        }
    }
}

// MARK: - Modes & brightness

struct ModesPage: View {
    @Bindable private var model = AppModel.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Modes & brightness", subtitle: "Pick what the logo does when nothing else needs it, and how bright it glows.")

            Card {
                HStack(alignment: .top, spacing: 20) {
                    LidPreview(preview: model.live, ringSize: 72) {
                        VStack {
                            Spacer()
                            HStack {
                                Text("\(model.settings.mode.title) · live").font(.system(size: 11)).foregroundStyle(Palette.tertiary)
                                Spacer()
                            }
                        }
                        .padding(10)
                    }
                    .frame(width: 210, height: 140)
                    VStack(alignment: .leading, spacing: 10) {
                        LabeledSlider(title: "Brightness", valueText: "\(Int((model.settings.level * 100).rounded()))%", value: $model.settings.level)
                        SettingToggle(title: "Match screen brightness", detail: "Rises and falls with the screen. Not used in Battery mode.",
                                      isOn: $model.settings.matchScreen)
                            .disabled(model.settings.mode == .battery)
                        SettingToggle(title: "Allow full brightness in any room", detail: "Lifts macOS's dark-room cap while Halo runs.",
                                      isOn: $model.settings.allowFullBrightness)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Mode").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0xC9CED6))
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(BaseMode.allCases) { mode in modeCard(mode) }
                    Button {
                        model.settingsPage = .patterns
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your own patterns").fontWeight(.semibold).foregroundStyle(Color(hex: 0xD6D9DF))
                            Text("Blink sequences and Morse code, in Patterns.")
                                .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(alignment: .top, spacing: 10) {
                Card(fillHeight: true) {
                    LabeledSlider(title: "Breathe speed", valueText: String(format: "Every %.1f s", model.settings.breathePeriod),
                                  value: Binding(get: { 10 - model.settings.breathePeriod }, set: { model.settings.breathePeriod = 10 - $0 }),
                                  range: 0...8, marks: ["Slow", "Fast"])
                }
                Card(fillHeight: true) {
                    LabeledSlider(title: "Music intensity", valueText: musicText, value: $model.settings.musicIntensity,
                                  marks: ["Subtle", "Dips", "Flash"])
                    SettingToggle(title: "Classic Music", detail: "Follows loudness only, no build-ups or drops.", isOn: $model.settings.musicClassic)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var musicText: String {
        let i = model.settings.musicIntensity
        return i < 0.25 ? "Brightness only" : i < 0.66 ? "Dips on the beat" : "Flashes on the beat"
    }

    private func modeCard(_ mode: BaseMode) -> some View {
        let selected = model.settings.mode == mode
        return Button {
            model.settings.mode = mode
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: mode.symbol).font(.system(size: 17)).foregroundStyle(selected ? Palette.accent : Palette.secondary)
                    .frame(height: 22)
                Text(mode.title).fontWeight(.semibold).foregroundStyle(Palette.text)
                Text(mode.cardSummary).font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
            .background(selected ? Palette.accent.opacity(0.12) : Palette.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Palette.accent.opacity(0.6) : Palette.line))
            .shadow(color: selected ? Palette.accent.opacity(0.14) : .clear, radius: 12)
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .help(mode.summary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Lid & power

struct LidPage: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Lid & power", subtitle: "What the logo does with the lid closed, and while your Mac charges.")
            Card {
                Text("Lid closed").font(.system(size: 14, weight: .semibold))
                SettingToggle(title: "Keep glowing when closed", detail: "The current mode carries on with the lid shut.",
                              isOn: $model.settings.keepGlowingWhenClosed)
                Divider().overlay(Palette.line)
                SettingToggle(title: "Sleep light", detail: "A slow, dim breath while the lid is closed.", isOn: $model.settings.sleepLight)
                Text("With an external display, your Mac stays awake by itself. Without one, Halo keeps it awake for up to 30 minutes, and stops early if it gets hot.")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Card {
                Text("Power").font(.system(size: 14, weight: .semibold))
                SettingToggle(title: "Charging light", detail: "Breathes while charging and holds steady when full.", isOn: $model.settings.chargingLight)
                Divider().overlay(Palette.line)
                SettingToggle(title: "Blink at 10% battery", isOn: $model.settings.lowBatteryAlert)
                Text("In Low Power Mode, Mic and Music pause and the logo holds a steady glow. Other modes keep going.")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
