// Usage: screenshot OUTPUT.png [off] [empty] [dark]. Draws the panel off screen with a soft shadow.
import AppKit
import SwiftUI

/// Drawn as the active window, so controls show their real colours.
final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    override var canBecomeKey: Bool { true }
    // AppKit asks these before it colours a switch. Answering here avoids taking the focus from the user.
    @objc(_hasActiveAppearance) func hasActiveAppearance() -> Bool { true }
    @objc(_hasActiveAppearanceIgnoringKeyFocus) func hasActiveAppearanceIgnoringKeyFocus() -> Bool { true }
    @objc(_hasKeyAppearance) func hasKeyLook() -> Bool { true }
    @objc(hasKeyAppearance) func hasKeyAppearance() -> Bool { true }
    @objc(hasMainAppearance) func hasMainAppearance() -> Bool { true }
}

MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    NSApp.appearance = NSAppearance(named: CommandLine.arguments.contains("dark") ? .darkAqua : .aqua)
    AppModel.sample = (!CommandLine.arguments.contains("off"), !CommandLine.arguments.contains("empty"))
    let view = NSHostingView(rootView: PanelView(model: AppModel(), hovered: CommandLine.arguments.contains("move") ? .update : nil,
                                                     hoveredApp: CommandLine.arguments.contains("row") ? "com.apple.iCal" : nil).environment(\.controlActiveState, .key))
    view.frame = NSRect(origin: .zero, size: view.fittingSize)
    let window = KeyWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = view
    // On screen but out of sight, so the switch is drawn as active.
    window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    let size = view.bounds.size
    func bitmap(_ s: NSSize) -> NSBitmapImageRep {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(s.width * 2), pixelsHigh: Int(s.height * 2), bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = s
        return r
    }
    // The window server's picture: cacheDisplay draws a switch that is on in grey.
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Capture.self)
    // Only this window (8), without its frame (1), at full resolution (8).
    guard let image = capture(.null, 8, UInt32(window.windowNumber), 1 | 8)?.takeRetainedValue() else { fatalError("Could not capture the window") }
    let shot = NSBitmapImageRep(cgImage: image)
    let margin = 60.0
    let out = bitmap(NSSize(width: size.width + 2 * margin, height: size.height + 2 * margin))
    let context = NSGraphicsContext(bitmapImageRep: out)!
    NSGraphicsContext.current = context
    let rect = NSRect(x: margin, y: margin, width: size.width, height: size.height)
    let shape = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
    context.cgContext.saveGState()
    context.cgContext.setShadow(offset: CGSize(width: 0, height: -16), blur: 40, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor.windowBackgroundColor.set()
    shape.fill()
    context.cgContext.restoreGState()
    context.cgContext.saveGState()
    shape.addClip()
    shot.draw(in: rect)
    context.cgContext.restoreGState()
    NSColor.black.withAlphaComponent(0.15).set()
    shape.lineWidth = 0.5
    shape.stroke()
    try! out.representation(using: .png, properties: [:])!.write(to: URL(filePath: CommandLine.arguments[1]))
}
