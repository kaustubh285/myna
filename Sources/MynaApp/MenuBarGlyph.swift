import AppKit

/// The menu bar version of the logo: a tilted capsule (the mic, or the planet) with a ring around it.
/// Drawn in code as a template image, so macOS tints it for light and dark menu bars.
enum MenuBarGlyph {
    enum Style {
        /// Outline capsule, ready to dictate.
        case idle
        /// Filled capsule, listening.
        case recording
        /// Filled capsule with cut bands, like the planet, while transcribing.
        case working
    }

    @MainActor private static var cache: [String: NSImage] = [:]

    @MainActor
    static func image(_ style: Style) -> NSImage {
        let key = "\(style)"
        if let cached = cache[key] { return cached }
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            draw(style, in: ctx, rect: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Myna"
        cache[key] = image
        return image
    }

    private static func draw(_ style: Style, in ctx: CGContext, rect: CGRect) {
        let line: CGFloat = 1.4
        let capsuleW: CGFloat = 8, capsuleH: CGFloat = 13.6
        let ringRX: CGFloat = 10, ringRY: CGFloat = 2.7
        let ringShift: CGFloat = -0.3 // the ring crosses near the middle, leaving the capsule bottom visible

        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.rotate(by: -20 * .pi / 180) // clockwise, like the app icon
        ctx.setLineCap(.round)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setFillColor(NSColor.black.cgColor)

        func capsule(inset: CGFloat = 0) -> CGPath {
            let r = CGRect(x: -capsuleW / 2 + inset, y: -capsuleH / 2 + inset,
                           width: capsuleW - 2 * inset, height: capsuleH - 2 * inset)
            return CGPath(roundedRect: r, cornerWidth: r.width / 2, cornerHeight: r.width / 2, transform: nil)
        }
        func halfRing(upper: Bool) -> CGPath {
            let p = CGMutablePath()
            p.addArc(center: CGPoint(x: 0, y: ringShift / (ringRY / ringRX)), radius: ringRX,
                     startAngle: upper ? 0 : .pi, endAngle: upper ? .pi : 2 * .pi, clockwise: false,
                     transform: CGAffineTransform(scaleX: 1, y: ringRY / ringRX))
            return p
        }

        // Far side of the ring, then clear room for the capsule so the ring passes behind it.
        ctx.setLineWidth(line)
        ctx.addPath(halfRing(upper: true)); ctx.strokePath()
        ctx.setBlendMode(.clear)
        ctx.addPath(capsule(inset: -1.1)); ctx.fillPath()
        ctx.setBlendMode(.normal)

        // The capsule.
        switch style {
        case .idle:
            ctx.setLineWidth(line)
            ctx.addPath(capsule(inset: line / 2)); ctx.strokePath()
        case .recording:
            ctx.addPath(capsule()); ctx.fillPath()
        case .working:
            ctx.addPath(capsule()); ctx.fillPath()
            ctx.saveGState()
            ctx.addPath(capsule()); ctx.clip()
            ctx.setBlendMode(.clear)
            ctx.setLineWidth(1.0)
            for y in [1.9, 4.5] as [CGFloat] {
                ctx.move(to: CGPoint(x: -capsuleW / 2, y: y)); ctx.addLine(to: CGPoint(x: capsuleW / 2, y: y)); ctx.strokePath()
            }
            ctx.restoreGState()
        }

        // Near side of the ring, with a thin gap where it crosses the capsule.
        ctx.saveGState()
        ctx.addPath(capsule(inset: -1.2)); ctx.clip()
        ctx.setBlendMode(.clear)
        ctx.setLineWidth(line + 1.8)
        ctx.addPath(halfRing(upper: false)); ctx.strokePath()
        ctx.restoreGState()
        ctx.setLineWidth(line)
        ctx.addPath(halfRing(upper: false)); ctx.strokePath()

        // The moon.
        ctx.fillEllipse(in: CGRect(x: 4.2, y: 5.8, width: 3.2, height: 3.2))
    }
}
