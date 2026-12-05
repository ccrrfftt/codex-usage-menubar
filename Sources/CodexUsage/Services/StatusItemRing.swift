import AppKit

enum StatusItemRing {
    static func image(for state: QuotaRingState) -> NSImage {
        let image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            draw(state, center: NSPoint(x: 8, y: 8), foreground: .black)
            return true
        }
        // AppKit adapts the regular ring to the menu bar and its selected state.
        // Keep the low-quota image in color so the warning remains red.
        image.isTemplate = !state.isLow
        return image
    }

    static func draw(_ state: QuotaRingState, center: NSPoint, foreground: NSColor) {
        let color: NSColor = state.isLow ? .systemRed : foreground
        let track = NSBezierPath(ovalIn: NSRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))
        track.lineWidth = 2
        // The empty track stays visible, including when no quota remains.
        color.withAlphaComponent(0.25).setStroke()
        track.stroke()
        guard let fraction = state.fraction, fraction > 0 else { return }
        color.setStroke()
        if fraction == 1 {
            track.stroke()
        } else {
            let arc = NSBezierPath()
            arc.lineWidth = 2
            arc.lineCapStyle = .round
            arc.appendArc(withCenter: center, radius: 6,
                          startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            arc.stroke()
        }
    }
}
