import AppKit
import ServiceManagement
import ShutupCore
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    /// After a restart, Shutup opens the last apps instead of macOS, and all of them start hidden.
    @Published private(set) var isOn = false
    /// These open as usual.
    @Published private(set) var exceptions: [ChosenApp]
    @Published var message: String?
    /// The apps to choose from, while the list is open.
    @Published private(set) var choices: [AppInfo]?
    @Published private(set) var updateNote: String?
    /// Always what macOS says, because it can also be changed in System Settings.
    @Published private(set) var autoLaunch = false
    /// Install new versions by itself. Turning it on checks at once.
    @Published var autoUpdate: Bool {
        didSet {
            defaults.set(autoUpdate, forKey: "autoUpdate")
            if autoUpdate, !oldValue { Task { await updater.check() } }
        }
    }

    private static let refused = "macOS did not accept the change. Try again."
    private static let needsLaunch = "Turn on Auto-launch, or no apps will open after a restart."
    private let defaults: UserDefaults
    private let reopening: Reopening
    private let updater: Updater
    private let quietStart = QuietStart()
    private let openApps: OpenApps

    /// Does nothing to the Mac until `start`.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        reopening = Reopening(setting: ApplePersistence(), store: defaults)
        openApps = OpenApps(store: defaults)
        exceptions = ChosenApp.list(from: defaults.data(forKey: "exceptions"))
        autoUpdate = defaults.object(forKey: "autoUpdate") as? Bool ?? true
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        updater = Updater(repository: info("ShutupUpdateRepository"), team: info("ShutupTeam"))
    }

    /// `mayRestart` says whether an update would disturb nobody, `atLogin` whether the user has just logged in.
    func start(atLogin: Bool, mayRestart: @escaping @MainActor () -> Bool) {
        if defaults.object(forKey: "autoLaunch") == nil {
            // Only once. After that the user decides, here or in System Settings.
            setAutoLaunch(true)
        }
        readSystem()
        if defaults.bool(forKey: "isOn"), !isOn {
            // Not `setOn`: it would write down the open apps before the last ones are back.
            if !reopening.block() { message = Self.refused }
            readSystem()
        }
        if isOn {
            Task {
                if atLogin { await quietStart.open(openApps.ids, exceptions: Set(exceptions.map(\.id))) }
                // Only now, so that the list stays whole if the power fails in the middle. The switch may be off by now.
                if isOn { openApps.start() }
            }
        }
        updater.onNote = { [weak self] in self?.updateNote = $0 }
        updater.start(isEnabled: { [weak self] in self?.autoUpdate ?? false }, mayRestart: { [quietStart] in !quietStart.isRunning && mayRestart() })
    }

    /// The choice is saved first: if something goes wrong, the next start finishes it.
    func setOn(_ on: Bool) {
        defaults.set(on, forKey: "isOn")
        let isDone = on ? reopening.block() : reopening.unblock()
        message = isDone ? nil : on ? Self.refused : "Another app keeps this on."
        readSystem()
        if isOn {
            openApps.start()
            if !autoLaunch { message = Self.needsLaunch }
        } else {
            quietStart.stop()
            openApps.stop()
        }
    }

    /// Auto-launch and the switch may have been changed elsewhere meanwhile.
    func readSystem() {
        isOn = reopening.isBlocked
        autoLaunch = MainApp().state == .on
    }

    // MARK: - Apps

    /// Shows every app that is not chosen yet, the open ones first.
    func openList() {
        message = nil
        choices = []
        Task {
            let installed = await Task.detached { AppList.installed() }.value
            guard choices != nil else { return }
            let open = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
            let hidden = Set(exceptions.map(\.id)).union(["com.apple.finder", Bundle.main.bundleIdentifier ?? ""])
            let all = installed.filter { !hidden.contains($0.id) }
            choices = all.filter { open.contains($0.id) } + all.filter { !open.contains($0.id) }
        }
    }

    func closeList() { if choices != nil { choices = nil } }

    func add(_ app: AppInfo) {
        closeList()
        guard !exceptions.contains(where: { $0.id == app.id }) else { return }
        save(exceptions + [ChosenApp(id: app.id, name: app.name)])
    }

    /// For apps outside the usual folders.
    func chooseApp() {
        closeList()
        let panel = NSOpenPanel()
        panel.title = "Choose an App"
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let app = AppList.app(at: url.path), app.id != Bundle.main.bundleIdentifier else {
            message = "This app cannot be an exception."
            return
        }
        add(app)
    }

    func remove(_ app: ChosenApp) { save(exceptions.filter { $0.id != app.id }) }

    private func save(_ new: [ChosenApp]) {
        exceptions = new
        // Encoding names and identifiers cannot fail.
        defaults.set(try? JSONEncoder().encode(new), forKey: "exceptions")
    }

    // MARK: - Auto-launch

    func setAutoLaunch(_ on: Bool) {
        defaults.set(on, forKey: "autoLaunch")
        message = AutoLaunch.set(on, MainApp(), app: "Shutup")
        if !on, message == nil, isOn { message = Self.needsLaunch }
        readSystem()
    }

    private struct MainApp: LoginItem {
        var state: LoginItemState {
            switch SMAppService.mainApp.status {
            case .enabled: .on
            case .requiresApproval: .needsApproval
            default: .off
            }
        }

        func turnOn() throws { try logged { try SMAppService.mainApp.register() } }
        func turnOff() throws { try logged { try SMAppService.mainApp.unregister() } }

        private func logged(_ change: () throws -> Void) throws {
            do { try change() } catch {
                NSLog("Shutup could not change the login item: %@", error.localizedDescription)
                throw error
            }
        }
    }
}

/// The user's setting for all apps, the one `defaults write -g ApplePersistence` changes.
private struct ApplePersistence: SystemSetting {
    private let key = "ApplePersistence" as CFString

    func read() -> Any? {
        CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    func write(_ value: Any?) {
        CFPreferencesSetValue(key, value as CFPropertyList?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        // `Reopening` reads it back, so a refusal does not go unnoticed.
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}
