import AppKit

/// The menu bar icon: Halo's ring, solid while the logo is on and dashed while it's off.
/// Template images, so macOS tints them to suit the menu bar.
@MainActor
enum MenuBarIcon {
    static let on = ring(dashed: false)
    static let off = ring(dashed: true)

    private static func ring(dashed: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            let lineWidth: CGFloat = 1.75
            let circle = bounds.insetBy(dx: 2 + lineWidth / 2, dy: 2 + lineWidth / 2)
            let path = NSBezierPath(ovalIn: circle)
            path.lineWidth = lineWidth
            if dashed {
                // Ten even dashes around the ring.
                let segment = .pi * circle.width / 10
                path.setLineDash([segment * 0.55, segment * 0.45], count: 2, phase: 0)
            }
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
