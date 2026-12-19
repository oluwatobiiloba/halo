import SwiftUI
import HaloKit

/// Halo's look: dark surfaces, a soft blue accent, and the glow as the brightest thing on screen.
enum Palette {
    static let window = Color(hex: 0x0B0C0F)
    static let sidebar = Color(hex: 0x101216)
    static let popover = Color(hex: 0x121418)
    static let card = Color(hex: 0x15171C)
    static let raised = Color(hex: 0x1A1C21)
    static let chip = Color(hex: 0x1E2128)
    static let line = Color.white.opacity(0.07)
    static let text = Color(hex: 0xF3F4F6)
    static let secondary = Color(hex: 0xA0A6B1)
    static let tertiary = Color(hex: 0x8A909B)
    static let accent = Color(hex: 0x8FB0FF)
    static let accentText = Color(hex: 0xB9CCFF)
    static let toggleOn = Color(hex: 0x7FA2FF)
    static let glow = Color(hex: 0xEEF2FF)
    static let glowHalo = Color(red: 190 / 255, green: 208 / 255, blue: 1)
    static let lid = RadialGradient(colors: [Color(hex: 0x20242D), Color(hex: 0x121419), Color(hex: 0x0C0D10)],
                                    center: .center, startRadius: 0, endRadius: 170)
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// A rounded surface for a group of controls.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    var fill: Color = Palette.card
    /// Stretch to the row's height, so cards side by side line up. Give the row `.fixedSize(horizontal: false, vertical: true)`.
    var fillHeight = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: fillHeight ? .infinity : nil, alignment: .topLeading)
            .background(fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.line))
    }
}

/// Title and one line of explanation at the top of a settings page.
struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Palette.text)
            Text(subtitle).foregroundStyle(Palette.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A switch with a title and an optional explanation underneath.
struct SettingToggle: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Palette.text)
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .tint(Palette.toggleOn)
    }
}

/// A card's title row: heading, explanation, and a control on the right.
struct CardHeader<Trailing: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Palette.text)
                if let detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
    }
}

/// A labelled slider with a value readout.
struct LabeledSlider: View {
    let title: String
    let valueText: String
    @Binding var value: Double
    var range: ClosedRange<Double> = 0...1
    var marks: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).fontWeight(.semibold).foregroundStyle(Palette.text)
                Spacer()
                Text(valueText).font(.system(size: 12).monospacedDigit()).foregroundStyle(Palette.secondary)
            }
            Slider(value: $value, in: range).tint(Palette.accent).accessibilityLabel(title)
            if !marks.isEmpty {
                HStack {
                    ForEach(Array(marks.enumerated()), id: \.offset) { index, mark in
                        if index > 0 { Spacer() }
                        Text(mark)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(Palette.tertiary)
                .accessibilityHidden(true)
            }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(Color(hex: 0x0B0C0F))
            .padding(.horizontal, 14)
            .frame(minHeight: 30)
            .background(Palette.accent.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 12)
            .frame(minHeight: 30)
            .background(Palette.raised.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
            .contentShape(RoundedRectangle(cornerRadius: 8))
    }
}

/// A small rounded label, e.g. "Connected" or an app name.
struct Chip: View {
    let text: String
    var highlighted = false

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: highlighted ? .semibold : .regular))
            .foregroundStyle(highlighted ? Palette.accentText : Color(hex: 0xC9CED6))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(highlighted ? Palette.accent.opacity(0.16) : Palette.chip, in: Capsule())
    }
}

extension BaseMode {
    /// One short line for mode cards.
    var cardSummary: String {
        switch self {
        case .steady: "Stays on at your brightness."
        case .breathe: "Fades slowly in and out."
        case .battery: "Dims as the battery drains."
        case .mic: "Reacts to sound in the room."
        case .music: "Pulses to the beat, flashes on drops."
        case .agents: "Shows what your coding agent is doing."
        case .load: "Brighter as your Mac works harder."
        }
    }
}
