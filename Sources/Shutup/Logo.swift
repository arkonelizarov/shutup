import AppKit

/// The Shutup logo: three pebbles. They lie still when it is quiet and jump when it is not.
/// Shared by the app icon and the menu bar.
enum Logo {
    /// Everything in between is drawn too, so the logo can move smoothly.
    static let off: CGFloat = 0, on: CGFloat = 1

    /// A pebble: its centre, half its width, its height above and below the centre, and its tilt in degrees.
    private struct Pebble {
        var x, y, half, above, below, tilt: CGFloat

        func mixed(with other: Pebble, _ t: CGFloat) -> Pebble {
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
            return Pebble(x: mix(x, other.x), y: mix(y, other.y), half: mix(half, other.half),
                          above: mix(above, other.above), below: mix(below, other.below), tilt: mix(tilt, other.tilt))
        }

        /// A little squarer than an ellipse, like a stone worn by water.
        var path: CGPath {
            let path = CGMutablePath(), power: CGFloat = 2 / 2.35
            let turn = CGAffineTransform(translationX: x, y: y).rotated(by: tilt * .pi / 180)
            for step in 0..<120 {
                let angle = CGFloat(step) / 120 * 2 * .pi, c = cos(angle), s = sin(angle)
                let point = CGPoint(x: copysign(pow(abs(c), power), c) * half, y: copysign(pow(abs(s), power), s) * (s > 0 ? above : below))
                if step == 0 { path.move(to: point, transform: turn) } else { path.addLine(to: point, transform: turn) }
            }
            path.closeSubpath()
            return path
        }
    }

    /// The pebbles are placed on this grid and scaled to fit.
    private static let grid = CGSize(width: 100, height: 100)
    private static let quiet = [
        Pebble(x: 50, y: 22, half: 45, above: 17, below: 14, tilt: 0),
        Pebble(x: 53, y: 54, half: 31, above: 13, below: 12, tilt: -2),
        Pebble(x: 47, y: 81, half: 18.5, above: 13, below: 10.5, tilt: 3),
    ]
    private static let noisy = [
        Pebble(x: 50, y: 19, half: 45, above: 15, below: 13, tilt: 0),
        Pebble(x: 58, y: 53, half: 31, above: 13, below: 12, tilt: 15),
        Pebble(x: 25, y: 83, half: 18.5, above: 13, below: 10.5, tilt: -26),
    ]

    static func draw(_ position: CGFloat, in rect: CGRect, color: NSColor) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let scale = min(rect.width / grid.width, rect.height / grid.height)
        context.saveGState()
        context.translateBy(x: rect.midX - grid.width * scale / 2, y: rect.midY - grid.height * scale / 2)
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(color.cgColor)
        for (a, b) in zip(noisy, quiet) {
            context.addPath(a.mixed(with: b, position).path)
            context.fillPath()
        }
        context.restoreGState()
    }

    /// A template image, so macOS tints it for light and dark menu bars.
    static func menuBarImage(_ position: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            draw(position, in: bounds.insetBy(dx: 0.5, dy: 0.5), color: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// App icon on Apple's 1024 grid (824 pt body).
    static func drawAppIcon(in bounds: CGRect) {
        let unit = bounds.width / 1024
        let body = bounds.insetBy(dx: 100 * unit, dy: 100 * unit)
        // One flat colour with a black logo, like superdone.co.
        NSColor(srgbRed: 208 / 255, green: 1, blue: 0, alpha: 1).set()
        NSBezierPath(roundedRect: body, xRadius: 185 * unit, yRadius: 185 * unit).fill()
        draw(on, in: body.insetBy(dx: 122 * unit, dy: 122 * unit), color: .black)
    }
}
