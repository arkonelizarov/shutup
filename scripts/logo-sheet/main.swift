// Usage: logo-sheet OUTPUT.png. The app icon, and the menu bar logo in both states, large and at its real size.
import AppKit

MainActor.assumeIsolated {
    let size = NSSize(width: 1000, height: 460)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2000, pixelsHigh: 920, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size; NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor.white.set(); NSRect(origin: .zero, size: size).fill()
    func label(_ t: String, _ x: Double, _ y: Double) {
        let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium)])
        s.draw(at: NSPoint(x: x - s.size().width / 2, y: y))
    }
    Logo.drawAppIcon(in: NSRect(x: 20, y: 80, width: 360, height: 360)); label("Icon", 200, 60)
    for (i, p) in [Logo.on, Logo.off].enumerated() {
        let x = 420 + Double(i) * 290
        for (j, dark) in [false, true].enumerated() {
            let bar = NSRect(x: x + 20, y: 110 - Double(j) * 44, width: 210, height: 30)
            (dark ? NSColor(white: 0.13, alpha: 1) : NSColor(white: 0.93, alpha: 1)).set()
            NSBezierPath(roundedRect: bar, xRadius: 8, yRadius: 8).fill()
            Logo.draw(p, in: NSRect(x: bar.midX - 8.5, y: bar.midY - 8.5, width: 17, height: 17), color: dark ? .white : .black)
        }
        Logo.draw(p, in: NSRect(x: x + 35, y: 220, width: 180, height: 180), color: .black)
        label(i == 0 ? "On: quiet" : "Off: noisy", x + 125, 165)
    }
    label("Menu bar, real size", 690, 28)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
}
