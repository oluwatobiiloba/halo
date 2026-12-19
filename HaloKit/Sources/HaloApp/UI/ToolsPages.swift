import SwiftUI
import HaloKit
import HaloShared

// MARK: - Patterns

struct PatternsPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(title: "Patterns", subtitle: "Blink sequences for alerts. Make your own, or turn text into Morse code.")
            PatternSettings()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
        }
    }
}

// MARK: - Automation

struct AutomationPage: View {
    @Bindable private var model = AppModel.shared

    private var linkCommand: String { "sudo mkdir -p /usr/local/bin && sudo ln -sf '\(model.helperPath)' /usr/local/bin/halo" }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Automation", subtitle: "Drive the logo from Terminal, scripts, links and Shortcuts.")
            Card {
                Text("Command line").font(.system(size: 14, weight: .semibold))
                CopyRow(label: "Install the halo command", text: linkCommand)
                Text("Then try halo flash, halo level 40, halo mode breathe, halo morse sos or halo help.")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            Card {
                CardHeader(title: "Command finished", detail: "Blinks when a Terminal command of 20 seconds or more ends. Set HALO_MIN_SECONDS to change the threshold.") {
                    Toggle("Command finished", isOn: $model.settings.commandAlerts).labelsHidden().toggleStyle(.switch).tint(Palette.toggleOn)
                }
                CopyRow(label: "Add to ~/.zshrc", text: "eval \"$(halo shell-init zsh)\"")
                HStack(spacing: 20) {
                    HStack { Text("Success").foregroundStyle(Palette.secondary); PatternPicker(selection: $model.settings.commandSuccessPattern, patterns: model.settings.allPatterns) }
                    HStack { Text("Failure").foregroundStyle(Palette.secondary); PatternPicker(selection: $model.settings.commandFailurePattern, patterns: model.settings.allPatterns) }
                }
                Text("Scripts can call halo done --exit $? themselves.").font(.system(size: 12)).foregroundStyle(Palette.secondary)
            }
            Card {
                Text("Links").font(.system(size: 14, weight: .semibold))
                CopyRow(label: "Flash", text: "halo://flash?pattern=Double%20blink")
                CopyRow(label: "Brightness", text: "halo://level?value=40")
                CopyRow(label: "Mode", text: "halo://mode?name=breathe")
                CopyRow(label: "On / off", text: "halo://toggle")
            }
            Card {
                Text("Shortcuts").font(.system(size: 14, weight: .semibold))
                Text("Flash Logo, Set Logo Brightness, Set Logo Mode, Turn Logo On or Off and Blink Morse Code are in the Shortcuts app. Run them from Focus modes, time-of-day automations, or Home Assistant through a Shortcut.")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct CopyRow: View {
    let label: String
    let text: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 12) {
            Text(label).frame(width: 170, alignment: .leading)
            Text(text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Color(hex: 0xC9CED6))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                copied = true
            }
            .buttonStyle(SecondaryButtonStyle())
            .frame(width: 70, alignment: .trailing)
        }
    }
}

// MARK: - Diagnostics

struct DiagnosticsPage: View {
    @Bindable private var model = AppModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(title: "Diagnostics", subtitle: "What macOS reports about the logo, and how to put Apple's settings back.")
            Card {
                Text("Logo").font(.system(size: 14, weight: .semibold))
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    let state = model.logo.readState()
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                        row("Supported", model.isSupported ? "Yes" : "No logo LED found")
                        row("Light", model.logo.readMode().map { $0 == 0 ? "Off" : "On" } ?? "–")
                        row("Logo", state.map { String(format: "%.1f nits", $0.finalNits) } ?? "–")
                        row("Screen", state.map { String(format: "%.1f nits", $0.displayNits) } ?? "–")
                        row("Room light", state.map { String(format: "%.0f lux", $0.lux) } ?? "–")
                        row("Limits", state.map { String(format: "%.1f to %.0f nits", $0.minNits, $0.maxNits) } ?? "–")
                        row("Showing", model.statusText)
                    }
                    .font(.system(size: 12.5).monospacedDigit())
                }
            }
            Card {
                Text("Lid").font(.system(size: 14, weight: .semibold))
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
                        row("Lid", model.lidClosed ? "Closed" : "Open")
                        row("Keeping awake", model.sleepPreventer.isActive ? "Yes" : "No")
                        if let ok = model.sleepPreventer.isClamshellOverrideAvailable {
                            row("Lid sleep", ok ? "Override accepted" : "Override refused by macOS")
                        }
                    }
                    .font(.system(size: 12.5))
                }
            }
            Card {
                CardHeader(title: "Restore Apple defaults", detail: "Puts back Apple's brightness curves and limits. Halo also does this when it quits.") {
                    Button("Restore") { model.restoreAppleDefaults() }.buttonStyle(SecondaryButtonStyle())
                }
                Text("If Halo is gone and the logo stays off, run: sudo defaults delete com.apple.CoreBrightness LEBacklightMode")
                    .font(.system(size: 12)).foregroundStyle(Palette.secondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(Palette.secondary).frame(width: 120, alignment: .leading)
            Text(value)
        }
    }
}
