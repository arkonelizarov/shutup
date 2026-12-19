import AppKit
import ServiceManagement
import ShutupCore
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    /// After a restart, Shutup opens the last apps instead of macOS, and all of them start hidden. Always the person's own choice.
    @Published private(set) var isOn = false
    /// These open as usual.
    @Published private(set) var exceptions: [ChosenApp]
    /// The exception chosen with the arrow keys.
    @Published var selected: String?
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
    private static let kept = "Apps will still not open after a restart. The README on GitHub can help."
    private let defaults: UserDefaults
    private let isPassing = Place.isPassing(Bundle.main.bundleURL)
    private let choice: Choice
    private let updater: Updater
    private let quietStart = QuietStart()
    private let openApps: OpenApps
    /// Opens the window again after a file was chosen: it closes when the dialog takes the keyboard.
    var openWindow: () -> Void = {}

    /// Does nothing to the Mac until `start`.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        choice = Choice(reopening: Reopening(setting: ApplePersistence(), store: defaults), store: defaults)
        openApps = OpenApps(store: defaults)
        exceptions = ChosenApp.load(from: defaults)
        autoUpdate = defaults.object(forKey: "autoUpdate") as? Bool ?? true
        func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
        updater = Updater(repository: info("ShutupUpdateRepository"), team: info("ShutupTeam"))
    }

    /// `mayRestart` says whether an update would disturb nobody, also given whether a quiet start is going on, and `atLogin`
    /// whether the user has just logged in.
    func start(atLogin: Bool, mayRestart: @escaping @MainActor (Bool) -> Bool) {
        message = AutoLaunch.firstStart(defaults, MainApp(), app: "Shutup", isPassing: isPassing)
        readSystem()
        if isOn {
            Task {
                if atLogin { await quietStart.open(openApps.ids, exceptions: Set(exceptions.map(\.id))) }
                // Only now, so that the list stays whole if the power fails in the middle. The switch may be off by now.
                if isOn { openApps.start() }
            }
        }
        updater.onNote = { [weak self] in self?.updateNote = $0 }
        updater.start(isEnabled: { [weak self] in self?.autoUpdate ?? false }, mayRestart: { [quietStart] in mayRestart(quietStart.isRunning) })
    }

    func setOn(_ on: Bool) {
        let result = choice.set(on)
        isOn = choice.isOn
        message = switch result {
        case .done: Notice.next(isOn: isOn, autoLaunch: autoLaunch, isPassing: isPassing)
        case .refused: Self.refused
        case .kept: Self.kept
        }
        if isOn {
            openApps.start()
        } else {
            quietStart.stop()
            openApps.stop()
        }
    }

    /// The window opens. Auto-launch and the setting of macOS may have been changed elsewhere meanwhile.
    func opened() {
        readSystem()
        if message == nil { message = Notice.next(isOn: isOn, autoLaunch: autoLaunch, isPassing: isPassing, store: defaults) }
    }

    private func readSystem() {
        if choice.settle() == .refused { message = Self.refused }
        isOn = choice.isOn
        autoLaunch = MainApp().state == .on
    }

    // MARK: - Apps

    /// Shows every app that is not chosen yet, the open ones first.
    func openList() {
        message = nil
        selected = nil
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
        defer { openWindow() }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let app = AppList.app(at: url.path), app.id != Bundle.main.bundleIdentifier else {
            message = "This app cannot be an exception."
            return
        }
        add(app)
    }

    func remove(_ app: ChosenApp) {
        if selected == app.id { selected = Selection.afterDeleting(app.id, in: exceptions.map(\.id)) }
        save(exceptions.filter { $0.id != app.id })
    }

    /// False if there is nothing to choose from.
    func select(_ step: Int) -> Bool {
        guard choices == nil, !exceptions.isEmpty else { return false }
        selected = Selection.move(selected, by: step, in: exceptions.map(\.id))
        return true
    }

    func deleteSelected() -> Bool {
        guard choices == nil, let app = exceptions.first(where: { $0.id == selected }) else { return false }
        remove(app)
        return true
    }

    private func save(_ new: [ChosenApp]) {
        exceptions = new
        ChosenApp.save(new, to: defaults)
    }

    // MARK: - Auto-launch

    func setAutoLaunch(_ on: Bool) {
        AutoLaunch.remember(on, in: defaults, isPassing: isPassing)
        message = AutoLaunch.set(on, MainApp(), app: "Shutup")
        readSystem()
        if message == nil { message = Notice.next(isOn: isOn, autoLaunch: autoLaunch, isPassing: isPassing) }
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
