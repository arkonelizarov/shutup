import Combine
import SwiftUI

@main
@MainActor
final class ShutupApp: NSObject, NSApplicationDelegate {
    private static let shared = ShutupApp()
    /// Made only once the older copies have ended, because it reads the settings.
    private lazy var model = AppModel()
    private let motion = LogoMotion()
    private lazy var window = MenuWindow(title: "Shutup") { [model] in PanelView(model: model) }
    private var watching: Set<AnyCancellable> = []

    static func main() {
        NSApplication.shared.delegate = shared
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        OneCopy.quitOlder()
        NSApp.mainMenu = .shortcuts(app: "Shutup", closing: window)
        window.onEscape = { [model] in
            defer { model.closeList() }
            return model.choices != nil
        }
        window.onOpen = { [model] in model.opened() }
        // A moment later, when the dialog is gone.
        model.openWindow = { [window] in DispatchQueue.main.async { window.open() } }
        window.onClose = { [model] in
            model.closeList()
            model.message = nil
        }
        // Both tell about a change just before it happens.
        model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.moveLogo() }.store(in: &watching)
        motion.$position.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.showLogo() }.store(in: &watching)
        let isLogin = openedAtLogin
        model.start(atLogin: isLogin, mayRestart: { [window] in window.mayRestart(isQuietStart: $0) })
        moveLogo()
        // At login and after an update only the icon appears. The menu bar places it a moment after launch, and the
        // window hangs under it.
        if !isLogin, !CommandLine.arguments.contains(Updater.quietly) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [window] in window.open() }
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

    private func moveLogo() {
        motion.move(to: model.isOn ? Logo.on : Logo.off)
        showLogo()
    }

    private func showLogo() {
        window.show(Logo.menuBarImage(motion.position), label: model.isOn ? "Shutup: quiet after restart" : "Shutup: off")
    }
}
