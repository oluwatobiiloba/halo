import SwiftUI
import HaloKit
import HaloShared

struct MenuView: View {
    @Bindable private var model = AppModel.shared
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.isSupported {
                Divider()
                modeGrid
                    .disabled(model.settings.isOff)
                brightness
                    .disabled(model.settings.isOff)
                modeOptions
                    .disabled(model.settings.isOff)
                focusRow
                if let message = model.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 300)
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Halo").font(.headline)
                Text(model.statusText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if model.isSupported {
                Toggle("Logo light", isOn: Binding(get: { !model.settings.isOff }, set: { model.settings.isOff = !$0 }))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .help("Turn the logo light on or off (⌃⌘B)")
            }
        }
    }

    private var modeGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(BaseMode.allCases) { mode in
                Button {
                    model.settings.mode = mode
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: mode.symbol).font(.system(size: 15))
                        Text(mode.title).font(.caption2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(model.settings.mode == mode ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05),
                                in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help(mode.summary)
                .accessibilityAddTraits(model.settings.mode == mode ? .isSelected : [])
            }
        }
    }

    private var brightness: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "sun.min").foregroundStyle(.secondary)
                Slider(value: $model.settings.level, in: 0...1)
                    .accessibilityLabel("Logo brightness")
                Image(systemName: "sun.max").foregroundStyle(.secondary)
            }
            Toggle("Match screen brightness", isOn: $model.settings.matchScreen)
                .disabled(model.settings.mode == .battery)
                .help(model.settings.mode == .battery ? "Battery mode sets its own brightness." : "Brightness rises and falls with the screen; the slider sets how much brighter or dimmer.")
        }
    }

    @ViewBuilder private var modeOptions: some View {
        switch model.settings.mode {
        case .music:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Intensity").font(.caption)
                    Slider(value: $model.settings.musicIntensity, in: 0...1)
                        .accessibilityLabel("Music intensity")
                }
                Toggle("Classic Music mode", isOn: $model.settings.musicClassic)
                    .font(.caption)
            }
        case .breathe:
            HStack {
                Text("Speed").font(.caption)
                Slider(value: Binding(get: { 10 - model.settings.breathePeriod }, set: { model.settings.breathePeriod = 10 - $0 }), in: 0...8)
                    .accessibilityLabel("Breathe speed")
            }
        case .agents:
            agentSummary
        default:
            EmptyView()
        }
    }

    private var agentSummary: some View {
        let connected = HookInstaller.Target.allCases.filter { model.hookStatus[$0] == .installed }
        return VStack(alignment: .leading, spacing: 4) {
            if connected.isEmpty {
                Text("No agents connected. Connect Claude Code or Codex in Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text(agentLine).font(.caption)
                Text("Connected: " + connected.map(\.displayName).joined(separator: ", "))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var agentLine: String {
        switch model.agentState {
        case nil: "No sessions running"
        case .waiting?: "Waiting for you · \(model.agentSessions) session\(model.agentSessions == 1 ? "" : "s")"
        case .working?: "Working…"
        case .needsYou?: "Needs you"
        }
    }

    @ViewBuilder private var focusRow: some View {
        HStack {
            Image(systemName: "timer").foregroundStyle(.secondary)
            switch model.focusPhase {
            case .idle:
                Text("Focus timer").font(.caption)
                Spacer()
                Button("Start \(Int(model.settings.focusMinutes)) min") { model.focus.startFocus() }
                    .controlSize(.small)
            case .focus, .rest:
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    let remaining = Int(model.focus.remaining ?? 0)
                    Text("\(model.focusPhase.isRest ? "Break" : "Focus") · \(remaining / 60):\(String(format: "%02d", remaining % 60))")
                        .font(.caption.monospacedDigit())
                }
                Spacer()
                Button("Skip") { model.focus.advance() }.controlSize(.small)
                Button("Stop") { model.focus.stop() }.controlSize(.small)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings…") {
                NSApp.activate()
                openSettings()
            }
            Spacer()
            Button("Quit Halo") { NSApp.terminate(nil) }
        }
        .controlSize(.small)
    }
}

extension FocusTimer.Phase {
    var isRest: Bool { if case .rest = self { true } else { false } }
}
