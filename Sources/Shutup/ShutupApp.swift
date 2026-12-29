import Accessibility
import Carbon.HIToolbox
import Combine
import ShutupCore
import SwiftUI

@main
@MainActor
final class ShutupApp: NSObject, NSApplicationDelegate {
    private static let shared = ShutupApp()
    private let model = AppModel()
    private let motion = LogoMotion()
    private lazy var window = MenuWindow(title: "Shutup") { [model] in PanelView(model: model) }
    private var watching: Set<AnyCancellable> = []
    private var announcements = Announcements()

    static func main() {
        // First of all: Claude's program gets no icon, no window and no other copy closed.
        switch MCPMode.asked(CommandLine.arguments) {
        case .yes: MCPMode.run { ClaudeMode.app() }
        case .wrongly:
            FileHandle.standardError.write(Data("Shutup: --mcp takes no other arguments.\n".utf8))
            exit(64)
        case .no: break
        }
        OneCopy.keep([Bundle.main.bundleIdentifier ?? ""])
        NSApplication.shared.delegate = shared
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = .shortcuts(app: "Shutup", closing: window)
        window.onEscape = { [model] in
            defer { model.closeList() }
            return model.choices != nil
        }
        window.onKey = { [model] event in
            switch Int(event.keyCode) {
            case kVK_DownArrow: model.select(1)
            case kVK_UpArrow: model.select(-1)
            // Held down, the key would empty the whole list.
            case kVK_Delete, kVK_ForwardDelete: event.isARepeat || model.deleteSelected()
            default: false
            }
        }
        window.onOpen = { [model] in model.opened() }
        // A moment later, when the dialog is gone.
        model.openWindow = { [window] in DispatchQueue.main.async { window.open() } }
        window.onClose = { [model] in
            model.closeList()
            model.message = nil
            model.selected = nil
        }
        // Both tell about a change just before it happens.
        model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.moveLogo()
            self?.announceMessage()
        }.store(in: &watching)
        motion.$position.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.showLogo() }.store(in: &watching)
        let isLogin = openedAtLogin
        model.start(atLogin: isLogin, mayRestart: { [window] in window.mayRestart(isQuietStart: $0) })
        moveLogo()
        // At login and after an update only the icon appears. The menu bar places it a moment after launch, and the
        // window hangs under it. After a second the icon is taken for hidden.
        if !isLogin, !CommandLine.arguments.contains(Updater.quietly) {
            Task { [window] in
                try? await Task.sleep(for: .milliseconds(300))
                for _ in 0..<7 where !window.isIconVisible { try? await Task.sleep(for: .milliseconds(100)) }
                window.open()
            }
        }
    }

    /// Opened again from Finder or Spotlight.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        window.open()
        return false
    }

    private var openedAtLogin: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    /// VoiceOver says a new message by itself, but only while the window shows it.
    private func announceMessage() {
        guard let message = announcements.next(window.isOpen ? model.message : nil) else { return }
        var text = AttributedString(message)
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
    }

    private func moveLogo() {
        motion.move(to: model.isOn ? Logo.on : Logo.off)
        showLogo()
    }

    private func showLogo() {
        window.show(Logo.menuBarImage(motion.position), label: model.isOn ? "Shutup: quiet after restart" : "Shutup: off")
    }
}
