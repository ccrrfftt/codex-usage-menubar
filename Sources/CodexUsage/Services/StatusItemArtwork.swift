import AppKit
import CoreText

/// Only visual changes should replace the status bar's image.
struct StatusItemArtwork: Equatable {
    struct Entry: Equatable {
        let percent: String
        let countdown: String
        let ring: QuotaRingState

        init(_ state: StatusItemState) {
            percent = state.title
            countdown = state.countdown
            ring = state.ring
        }
    }

    let codex: Entry
    let grok: Entry
    var isTemplate: Bool { !codex.ring.isLow && !grok.ring.isLow }

    @MainActor
    func render(appearance: NSAppearance) -> NSImage? {
        var image: NSImage?
        appearance.performAsCurrentDrawingAppearance {
            image = draw(foreground: isTemplate ? .black : .labelColor)
        }
        return image
    }

    @MainActor
    private func draw(foreground: NSColor) -> NSImage? {
        let left = Column(entry: codex, mark: "C", foreground: foreground)
        let right = Column(entry: grok, mark: "G", foreground: foreground)
        let gap: CGFloat = 12
        let size = NSSize(width: left.width + gap + right.width, height: 22)
        let scale: CGFloat = 2
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                           pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        let context = graphics.cgContext
        context.clear(CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        context.scaleBy(x: scale, y: scale)
        context.textMatrix = .identity
        left.draw(at: 0, in: context)
        right.draw(at: left.width + gap, in: context)
        NSGraphicsContext.restoreGraphicsState()

        bitmap.size = size
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        image.isTemplate = isTemplate
        return image
    }

    private struct Column {
        private let entry: Entry
        private let foreground: NSColor
        private let mark: CTLine
        private let percent: CTLine
        private let countdown: CTLine
        private let textWidth: CGFloat

        init(entry: Entry, mark: String, foreground: NSColor) {
            self.entry = entry
            self.foreground = foreground
            self.mark = Self.line(mark, font: .systemFont(ofSize: 7, weight: .semibold), color: foreground)
            percent = Self.line(entry.percent, font: .monospacedDigitSystemFont(ofSize: 10, weight: .bold), color: foreground)
            countdown = Self.line(entry.countdown, font: .monospacedDigitSystemFont(ofSize: 10, weight: .regular), color: foreground)
            textWidth = ceil(max(Self.width(of: percent), Self.width(of: countdown)))
        }

        var width: CGFloat { 20 + textWidth }

        func draw(at x: CGFloat, in context: CGContext) {
            let center = CGPoint(x: x + 8, y: 11)
            StatusItemRing.draw(entry.ring, center: center, foreground: foreground)
            let markBounds = CTLineGetBoundsWithOptions(mark, .useGlyphPathBounds)
            context.textPosition = CGPoint(x: center.x - markBounds.midX, y: center.y - markBounds.midY)
            CTLineDraw(mark, context)

            let textCenter = x + 20 + textWidth / 2
            context.textPosition = CGPoint(x: textCenter - Self.width(of: percent) / 2, y: 13)
            CTLineDraw(percent, context)
            context.textPosition = CGPoint(x: textCenter - Self.width(of: countdown) / 2, y: 2)
            CTLineDraw(countdown, context)
        }

        private static func line(_ value: String, font: NSFont, color: NSColor) -> CTLine {
            CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: [
                .font: font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor
            ]))
        }

        private static func width(of line: CTLine) -> CGFloat {
            CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        }
    }
}
