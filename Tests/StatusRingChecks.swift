import AppKit

@main @MainActor
struct StatusRingChecks {
    static func main() {
        _ = NSApplication.shared
        var checked = 0
        func check(_ success: @autoclosure () -> Bool, _ name: String) {
            guard success() else { fatalError("FAILED: " + name) }
            checked += 1
            print("PASS: " + name)
        }
        func render(_ value: Double?, appearance: NSAppearance.Name = .aqua) -> NSBitmapImageRep {
            let image = StatusItemRing.image(for: QuotaRingState(remaining: value))
            let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
                NSGraphicsContext.restoreGraphicsState()
            }
            return bitmap
        }
        let regular = StatusItemRing.image(for: QuotaRingState(remaining: 20))
        let warning = StatusItemRing.image(for: QuotaRingState(remaining: 19.9))
        check(regular.size == NSSize(width: 16, height: 16) && warning.size == regular.size,
              "normal and warning icons retain the same menu-bar dimensions")
        check(regular.isTemplate && !warning.isTemplate, "normal icon adapts to AppKit while warning preserves red")
        let quarter = render(25)
        // Bitmap rows run from top to bottom; sample inside the upper-right arc.
        let filled = quarter.colorAt(x: 24, y: 7)!
        let unfilled = quarter.colorAt(x: 7, y: 7)!
        check(filled.alphaComponent > 0.9 && unfilled.alphaComponent < 0.4,
              "quarter ring starts at the top and fills clockwise")
        let full = render(100)
        check(full.colorAt(x: 7, y: 7)!.alphaComponent > 0.9,
              "full quota fills the far side of the ring")
        check(full.colorAt(x: 16, y: 16)!.alphaComponent == 0 &&
              full.colorAt(x: 0, y: 16)!.alphaComponent == 0,
              "center and outer padding remain transparent without clipping")
        let unknown = render(nil)
        check(unknown.colorAt(x: 24, y: 7)!.alphaComponent < 0.4,
              "unknown quota shows only the empty track")
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for value in [0.0, 19.0] {
                let color = render(value, appearance: appearance).colorAt(x: 16, y: 3)!.usingColorSpace(.deviceRGB)!
                check(color.redComponent > color.greenComponent * 1.5 && color.alphaComponent > 0.1,
                      "low quota \(value) remains visibly red in \(appearance.rawValue)")
            }
        }
        func entry(_ value: Double, tooltip: String = "") -> StatusItemArtwork.Entry {
            StatusItemArtwork.Entry(StatusItemState(title: "\(Int(value))%", countdown: "3d11h", countdownUpdateAt: nil,
                                                    ring: QuotaRingState(remaining: value), tooltip: tooltip,
                                                    accessibilityLabel: "", accessibilityValue: ""))
        }
        let artwork = StatusItemArtwork(codex: entry(81), grok: entry(96))
        let image = artwork.render(appearance: NSAppearance(named: .aqua)!)!
        let bitmap = image.representations.first as! NSBitmapImageRep
        check(image.isTemplate && image.size.height == 22 && bitmap.pixelsHigh == 44,
              "the combined status item is a cached Retina bitmap with native tinting")
        check((11...21).contains { x in (17...27).contains { y in bitmap.colorAt(x: x, y: y)!.alphaComponent > 0.3 } },
              "the menu bar image contains a letter inside the left ring")
        check(artwork == StatusItemArtwork(codex: entry(81, tooltip: "Updated"), grok: entry(96)),
              "tooltip changes do not invalidate the menu bar artwork")
        let lowArtwork = StatusItemArtwork(codex: entry(10), grok: entry(96))
        let lowImage = lowArtwork.render(appearance: NSAppearance(named: .darkAqua)!)!
        let lowBitmap = lowImage.representations.first as! NSBitmapImageRep
        let lowColor = lowBitmap.colorAt(x: 16, y: 9)!.usingColorSpace(.deviceRGB)!
        check(!lowImage.isTemplate && lowColor.alphaComponent > 0.1 && lowColor.redComponent > lowColor.greenComponent * 1.5,
              "a low-quota ring retains red when drawn next to a normal ring")
        let markHasContrast = (11...21).contains { x in
            (17...27).contains { y in
                guard let pixel = lowBitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
                return pixel.alphaComponent > 0.3 && pixel.greenComponent > 0.5
            }
        }
        check(markHasContrast, "the center letter remains legible against a dark menu bar")
        print("\(checked) ring rendering checks passed.")
    }
}
