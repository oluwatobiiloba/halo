import SwiftUI
import HaloKit

/// What the logo is showing right now, as the engine last drove it. Kept apart from `AppModel`
/// so only the preview ring redraws when the light changes.
@MainActor
@Observable
final class LivePreview {
    var on = true
    var level = 0.6
    var fade = 0.3

    func update(_ target: LightTarget) {
        if target.on != on { on = target.on }
        if abs(target.level - level) > 0.01 { level = target.level }
        if target.fade != fade { fade = target.fade }
    }
}

/// Halo's glowing ring. `brightness` 0 is dark, 1 is full.
struct GlowRing: View {
    var size: CGFloat
    var brightness: Double

    var body: some View {
        Circle()
            .strokeBorder(Palette.glow, lineWidth: max(2, size / 30))
            .frame(width: size, height: size)
            .shadow(color: Palette.glowHalo.opacity(0.55), radius: size / 4.5)
            .shadow(color: Palette.glowHalo.opacity(0.2), radius: size / 1.6)
            .background(Circle().fill(Palette.glowHalo.opacity(0.08)).blur(radius: size / 8))
            .opacity(brightness)
            .accessibilityHidden(true)
    }
}

/// The ring following the real light: on/off changes fade over the same time the logo takes.
struct LiveGlowRing: View {
    let preview: LivePreview
    var size: CGFloat = 92
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlowRing(size: size, brightness: preview.on ? 0.3 + 0.7 * preview.level : 0.04)
            .animation(reduceMotion ? nil : .easeInOut(duration: max(0.05, preview.fade)), value: preview.on)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: preview.level)
    }
}

/// A ring acting out a light pattern, for illustrations (e.g. the agent states).
struct DemoGlowRing: View {
    enum Style { case working, waiting, needsYou }
    let style: Style
    var size: CGFloat = 48
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            GlowRing(size: size, brightness: style == .waiting ? 0.45 : 1)
        } else {
            TimelineView(.animation) { context in
                GlowRing(size: size, brightness: brightness(at: context.date.timeIntervalSinceReferenceDate))
            }
        }
    }

    private func brightness(at t: TimeInterval) -> Double {
        switch style {
        case .waiting:
            return 0.45
        case .working:
            return 0.35 + 0.65 * (0.5 + 0.5 * cos(2 * .pi * t / 1.4))
        case .needsYou:
            let phase = t.truncatingRemainder(dividingBy: 1.6) / 1.6
            let lit = (0.05..<0.09).contains(phase) || (0.13..<0.17).contains(phase)
            return lit ? 1 : 0.18
        }
    }
}

/// The dark lid with the ring on it.
struct LidPreview<Overlay: View>: View {
    let preview: LivePreview
    var ringSize: CGFloat = 92
    var ringOffset: CGFloat = 0
    @ViewBuilder var overlay: Overlay

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.lid)
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.06))
            LiveGlowRing(preview: preview, size: ringSize).offset(y: ringOffset)
            overlay
        }
        .accessibilityElement(children: .contain)
    }
}
