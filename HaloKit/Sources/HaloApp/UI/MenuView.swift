import SwiftUI
import HaloKit
import HaloShared

/// The menu bar popover: live preview, modes, brightness and quick actions.
struct MenuView: View {
    @Bindable private var model = AppModel.shared
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            hero
            if model.isSupported {
                VStack(spacing: 12) {
                    modeDial
                    modeCard
                    brightnessCard
                }
                .disabled(model.settings.isOff)
                .opacity(model.settings.isOff ? 0.45 : 1)
                .animation(.easeOut(duration: 0.2), value: model.settings.isOff)
                quickActions
            }
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .padding(14)
        .frame(width: 360)
        .background(Palette.popover)
        .foregroundStyle(Palette.text)
        .font(.system(size: 13))
        .environment(\.colorScheme, .dark)
    }

    // MARK: Hero

    private var hero: some View {
        LidPreview(preview: model.live, ringSize: 92, ringOffset: 18) {
            VStack {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Halo").font(.system(size: 15, weight: .semibold))
                        Text(model.menuStatus).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    if model.isSupported { powerButton }
                }
                Spacer()
                HStack {
                    Text("Live preview")
                    Spacer()
                    if model.settings.hotkeyEnabled { Text("⌃⌘B") }
                }
                .font(.system(size: 11))
                .foregroundStyle(Palette.tertiary)
                .accessibilityHidden(true)
            }
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 12))
        }
        .frame(height: 176)
    }

    private var powerButton: some View {
        let on = !model.settings.isOff
        return Button {
            model.toggleOff()
        } label: {
            Image(systemName: "power")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(on ? Color(hex: 0xDCE6FF) : Palette.tertiary)
                .frame(width: 44, height: 44)
                .background(on ? Palette.accent.opacity(0.2) : Color.white.opacity(0.06), in: Circle())
                .overlay(Circle().strokeBorder(on ? Palette.accent.opacity(0.6) : Color.white.opacity(0.1)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Logo light")
        .accessibilityValue(on ? "On" : "Off")
        .help("Turn the logo light on or off (⌃⌘B)")
    }

    // MARK: Modes

    private var modeDial: some View {
        HStack(spacing: 0) {
            ForEach(BaseMode.allCases) { mode in
                let selected = model.settings.mode == mode
                Button {
                    model.settings.mode = mode
                } label: {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 16))
                        .foregroundStyle(selected ? Color.white : Palette.secondary)
                        .frame(width: 42, height: 42)
                        .background(selected ? Palette.accent.opacity(0.18) : Palette.raised,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? Palette.accent.opacity(0.65) : Color.white.opacity(0.06)))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .help(mode.title)
                .accessibilityLabel(mode.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mode")
    }

    private var modeCard: some View {
        Card(padding: 14, fill: Color(hex: 0x181A1F)) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.settings.mode.title).font(.system(size: 15, weight: .semibold))
                Text(model.settings.mode.summary)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            modeControls
        }
    }

    @ViewBuilder private var modeControls: some View {
        switch model.settings.mode {
        case .breathe:
            LabeledSlider(title: "Speed",
                          valueText: String(format: "One breath every %.1f s", model.settings.breathePeriod),
                          value: Binding(get: { 10 - model.settings.breathePeriod }, set: { model.settings.breathePeriod = 10 - $0 }),
                          range: 0...8)
        case .music:
            LabeledSlider(title: "Intensity", valueText: intensityText, value: $model.settings.musicIntensity)
            SettingToggle(title: "Classic Music", isOn: $model.settings.musicClassic)
        case .agents:
            VStack(spacing: 0) {
                ForEach(HookInstaller.Target.allCases, id: \.self) { target in
                    let connected = model.hookStatus[target] == .installed
                    HStack(spacing: 10) {
                        Circle()
                            .fill(connected ? Palette.glow : Color(hex: 0x3A3F48))
                            .frame(width: 8, height: 8)
                            .shadow(color: connected ? Palette.glowHalo.opacity(0.7) : .clear, radius: 4)
                        Text(target.displayName)
                        Spacer()
                        Text(connected ? agentStateText : "Not connected")
                            .foregroundStyle(connected ? Palette.accentText : Palette.secondary)
                    }
                    .frame(minHeight: 34)
                    if target != HookInstaller.Target.allCases.last { Divider().overlay(Palette.line) }
                }
            }
        case .battery:
            if model.power.state.hasBattery {
                HStack(spacing: 10) {
                    ProgressView(value: model.power.state.charge).tint(Palette.accent)
                    Text("Battery \(Int(model.power.state.charge * 100))%")
                        .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                }
            }
        default:
            EmptyView()
        }
    }

    private var intensityText: String {
        let i = model.settings.musicIntensity
        return model.settings.musicClassic ? "Classic" : i < 0.25 ? "Brightness only" : i < 0.66 ? "Dips on the beat" : "Flashes on the beat"
    }

    private var agentStateText: String {
        switch model.agentState {
        case nil: "No sessions"
        case .waiting?: "Waiting"
        case .working?: "Working"
        case .needsYou?: "Needs you"
        }
    }

    // MARK: Brightness

    private var brightnessCard: some View {
        Card(padding: 14, fill: Color(hex: 0x181A1F)) {
            VStack(spacing: 4) {
                HStack {
                    Text("Brightness").fontWeight(.semibold)
                    Spacer()
                    Text("\(Int((model.settings.level * 100).rounded()))%")
                        .monospacedDigit().foregroundStyle(Palette.secondary)
                }
                HStack(spacing: 10) {
                    Image(systemName: "sun.min").font(.system(size: 12)).foregroundStyle(Palette.tertiary)
                    Slider(value: $model.settings.level, in: 0...1)
                        .tint(Palette.accent)
                        .accessibilityLabel("Logo brightness")
                    Image(systemName: "sun.max").font(.system(size: 15)).foregroundStyle(Color(hex: 0xC9CED6))
                }
            }
            SettingToggle(title: "Match screen brightness", isOn: $model.settings.matchScreen)
                .disabled(model.settings.mode == .battery)
                .help(model.settings.mode == .battery ? "Battery mode sets its own brightness." : "Rise and fall with the screen.")
        }
    }

    // MARK: Quick actions

    private var quickActions: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "timer").font(.system(size: 15)).foregroundStyle(Palette.secondary).frame(width: 20)
                switch model.focusPhase {
                case .idle:
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Focus timer")
                        Text("\(Int(model.settings.focusMinutes)) min focus, \(Int(model.settings.breakMinutes)) min break")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                    }
                    Spacer()
                    Button("Start") { model.focus.startFocus() }.buttonStyle(PrimaryButtonStyle())
                case .focus, .rest:
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let remaining = Int(model.focus.remaining ?? 0)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.focusPhase.isRest ? "Break" : "Focusing")
                            Text("\(remaining / 60):\(String(format: "%02d", remaining % 60)) left")
                                .font(.system(size: 11.5).monospacedDigit()).foregroundStyle(Palette.secondary)
                        }
                    }
                    Spacer()
                    Button("Skip") { model.focus.advance() }.buttonStyle(SecondaryButtonStyle())
                    Button("Stop") { model.focus.stop() }.buttonStyle(SecondaryButtonStyle())
                }
            }
            .frame(minHeight: 52)
            Divider().overlay(Palette.line)
            Button {
                openSettings(at: .alerts)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bell").font(.system(size: 15)).foregroundStyle(Palette.secondary).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Alerts")
                        Text("Calls, meetings, messages")
                            .font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(model.alertsOnCount == 0 ? "Off" : "\(model.alertsOnCount) on")
                        .font(.system(size: 12)).foregroundStyle(model.alertsOnCount == 0 ? Palette.secondary : Palette.accentText)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.tertiary)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .background(Color(hex: 0x181A1F), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Button {
                openSettings(at: nil)
            } label: {
                Label("Settings…", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(SecondaryButtonStyle())
            Spacer()
            Button("Quit Halo") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Palette.secondary)
                .padding(.horizontal, 8)
        }
    }

    private func openSettings(at page: SettingsPage?) {
        if let page { model.settingsPage = page }
        NSApp.activate()
        openWindow(id: SettingsWindow.id)
    }
}

extension FocusTimer.Phase {
    var isRest: Bool { if case .rest = self { true } else { false } }
}
