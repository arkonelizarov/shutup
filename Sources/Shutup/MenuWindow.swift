import AppKit
import Carbon.HIToolbox
import ShutupCore
import SwiftUI

/// The icon in the menu bar and the window under it. SwiftUI's `MenuBarExtra` cannot open or close its window from code.
@MainActor
final class MenuWindow: NSObject, NSWindowDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let content: () -> AnyView
    private var sizing: NSKeyValueObservation?
    /// Where the icon was when the window opened. The window stays there, also if the icon moves or goes.
    private var anchor: NSRect?
    /// Escape was pressed. Returns whether there was something to cancel; otherwise the window closes.
    var onEscape: () -> Bool = { false }
    /// A key without Command, Option or Control, while no text is edited. Returns whether it was used.
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onOpen: () -> Void = {}
    var onClose: () -> Void = {}

    init(title: String, content: @escaping () -> some View) {
        self.content = { AnyView(content()) }
        super.init()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        panel.title = title
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.onEscape = { [weak self] in
            if let self, !onEscape() { close() }
        }
        panel.onKey = { [weak self] in self?.onKey($0) ?? false }
    }

    func show(_ image: NSImage, label: String) {
        item.button?.image = image
        item.button?.setAccessibilityLabel(label)
    }

    var isOpen: Bool { panel.isVisible }

    /// Whether an update may replace the app now.
    func mayRestart(isQuietStart: Bool) -> Bool {
        Idle.mayRestart(isWindowOpen: isOpen, untouched: ProcessInfo.processInfo.systemUptime - panel.lastUsed, isAsking: NSApp.modalWindow != nil,
                        isQuietStart: isQuietStart)
    }

    private var icon: NSRect? { item.isVisible ? item.button?.window?.frame : nil }
    private var screens: [WindowPlace.Screen] { NSScreen.screens.map { .init(frame: $0.frame, visible: $0.visibleFrame) } }

    /// People and macOS can hide the icon.
    var isIconVisible: Bool { WindowPlace.screen(of: icon, in: screens) != nil }

    @objc private func toggle() { isOpen ? close() : open() }

    func open() {
        guard !isOpen else { return }
        onOpen()
        anchor = icon
        // A new view every time, so nothing is left over from the last time.
        let controller = NSHostingController(rootView: content().clipShape(Self.shape)
            .overlay(Self.shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)))
        controller.sizingOptions = .preferredContentSize
        panel.contentViewController = controller
        place(controller.view.fittingSize)
        sizing = controller.observe(\.preferredContentSize) { [weak self] controller, _ in
            MainActor.assumeIsolated { self?.place(controller.preferredContentSize) }
        }
        panel.lastUsed = ProcessInfo.processInfo.systemUptime
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        panel.makeKeyAndOrderFront(nil)
        // The button drops its highlight when the mouse goes up, which ends its own event loop.
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated { if let self, self.isOpen { self.item.button?.highlight(true) } }
        }
    }

    @objc func close() {
        hide()
        // Opened from Finder, the app is in front, and without a window the keyboard would go nowhere.
        if NSApp.isActive { NSApp.hide(nil) }
    }

    private func hide() {
        guard isOpen else { return }
        panel.orderOut(nil)
        item.button?.highlight(false)
        onClose()
    }

    /// Something else got the keyboard, for example after a click outside.
    func windowDidResignKey(_ notification: Notification) {
        // A click on the icon closes the window by itself. Closing it here first would make that click open it again.
        if let icon = item.button?.window?.frame, icon.contains(NSEvent.mouseLocation), NSEvent.pressedMouseButtons != 0 { return }
        hide()
    }

    private static let shape = RoundedRectangle(cornerRadius: 12)

    /// The top edge stays where it is when the height changes.
    private func place(_ size: NSSize) {
        guard size.width > 0, size.height > 0, let frame = WindowPlace.frame(size, under: anchor, on: screens) else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    /// Takes the keyboard without making the app the one in front.
    private final class Panel: NSPanel {
        var onEscape: () -> Void = {}
        var onKey: (NSEvent) -> Bool = { _ in false }
        /// When the window last got a click, a key or a move of the pointer.
        var lastUsed = 0.0

        private static let uses: Set<NSEvent.EventType> = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .mouseMoved, .mouseEntered]

        override var canBecomeKey: Bool { true }

        override func sendEvent(_ event: NSEvent) {
            if Self.uses.contains(event.type) { lastUsed = ProcessInfo.processInfo.systemUptime }
            // A text field gets Escape first.
            if event.type == .keyDown, !(firstResponder is NSText) {
                if event.keyCode == UInt16(kVK_Escape) { return onEscape() }
                if event.modifierFlags.isDisjoint(with: [.command, .option, .control]), onKey(event) { return }
            }
            super.sendEvent(event)
        }
    }
}

extension NSMenu {
    /// Never seen, but macOS takes the usual shortcuts, such as Command-Q and Command-V, from the main menu.
    static func shortcuts(app: String, closing window: MenuWindow) -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) -> NSMenu {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
            return menu
        }
        let own = add(app, [("Close", #selector(MenuWindow.close), "w"), ("Quit \(app)", #selector(NSApplication.terminate), "q")])
        own.items[0].target = window
        _ = add("Edit", [("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"), ("Cut", #selector(NSText.cut), "x"),
                         ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste), "v"),
                         ("Select All", #selector(NSText.selectAll), "a")])
        return main
    }
}
