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
    /// Whether Claude may use Shutup, as it is written on the disk.
    @Published private(set) var claudeAccess = false
    /// The window says how to connect Claude, until the help is opened or access is turned off.
    @Published private(set) var showsConnect = false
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
    private let bundleID = Bundle.main.bundleIdentifier ?? ""
    private var listening: [NSObjectProtocol] = []
    private var lastAsked: ContinuousClock.Instant?
    /// Opens the window again after a file was chosen: it closes when the dialog takes the keyboard.
    var openWindow: () -> Void = {}

    /// Does nothing to the Mac until `start`.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        choice = Choice(reopening: Reopening(setting: ApplePersistence(), store: defaults), store: defaults)
        openApps = OpenApps(store: defaults)
        exceptions = ChosenApp.load(from: defaults)
        autoUpdate = defaults.object(forKey: "autoUpdate") as? Bool ?? true
        updater = Updater()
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
        readAccess()
        listen()
        updater.onNote = { [weak self] in self?.updateNote = $0 }
        updater.start(isEnabled: { [weak self] in self?.autoUpdate ?? false }, mayRestart: { [quietStart] in mayRestart(quietStart.isRunning) })
    }

    func setOn(_ on: Bool) {
        // One change at a time, with the program that Claude starts.
        let held = Shared.lock(Shared.settingsLock(bundleID: bundleID))
        defer { withExtendedLifetime(held) {} }
        Shared.refresh(bundleID: bundleID)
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
        readAccess()
        readExceptions()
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
        save { apps in apps.contains { $0.id == app.id } ? apps : apps + [ChosenApp(id: app.id, name: app.name)] }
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
        save { $0.filter { $0.id != app.id } }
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

    /// Changes the list as it is on the disk now, under the lock: Claude may have changed it since the window read it.
    private func save(_ edit: ([ChosenApp]) -> [ChosenApp]) {
        let held = Shared.lock(Shared.settingsLock(bundleID: bundleID))
        defer { withExtendedLifetime(held) {} }
        Shared.refresh(bundleID: bundleID)
        let new = edit(ChosenApp.load(from: defaults))
        ChosenApp.save(new, to: defaults)
        exceptions = new
    }

    private func readExceptions() {
        Shared.refresh(bundleID: bundleID)
        let saved = ChosenApp.load(from: defaults)
        if exceptions != saved { exceptions = saved }
        if let selected, !saved.contains(where: { $0.id == selected }) { self.selected = nil }
    }

    // MARK: - Claude

    /// The program that Claude starts tells the app about a change, or asks it for an update. Neither message carries
    /// anything: the app reads its own settings again, or looks for a release by its own rules.
    private func listen() {
        let center = DistributedNotificationCenter.default()
        listening = [
            center.addObserver(forName: Shared.changed, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.changedElsewhere() }
            },
            center.addObserver(forName: Shared.updateNow, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateAsked() }
            },
        ]
    }

    /// Claude changed the switch or the exceptions. Remembering which apps are open follows the switch.
    private func changedElsewhere() {
        let wasOn = isOn
        Shared.refresh(bundleID: bundleID)
        readSystem()
        readExceptions()
        guard isOn != wasOn else { return }
        if isOn {
            openApps.start()
        } else {
            quietStart.stop()
            openApps.stop()
        }
    }

    /// What is written, read again: also changed by `defaults write`, and the window shows only what is true.
    @discardableResult
    private func readAccess() -> Bool {
        let isOn = ClaudeAccess.isOn(bundleID: bundleID)
        if claudeAccess != isOn { claudeAccess = isOn }
        let connect = ConnectHint(defaults).isShown(accessOn: isOn)
        if showsConnect != connect { showsConnect = connect }
        return isOn
    }

    func setClaudeAccess(_ on: Bool) {
        defaults.set(on, forKey: ClaudeAccess.key)
        ConnectHint(defaults).accessChanged()
        let isOn = readAccess()
        // The line in the header says what to do next; it stays until the help is opened.
        message = isOn != on ? "Could not change Claude access. It stays \(isOn ? "on" : "off")." : nil
    }

    /// "Show How": the help on the website, how to connect Claude.
    func showConnectHelp() {
        ConnectHint(defaults).helpShown()
        readAccess()
        NSWorkspace.shared.open(ConnectHint.help)
    }

    /// Claude asked for an update: installed by the usual rules, also with Auto-update off, while access stays on.
    /// At most once a minute, so that a flood of requests does not send Shutup to GitHub each time.
    private func updateAsked() {
        let clock = ContinuousClock()
        if let last = lastAsked, clock.now - last < ClaudeUpdate.checkPause { return }
        guard readAccess() else { return }
        lastAsked = clock.now
        let updater = updater, stillOn: @MainActor () -> Bool = { [weak self] in self?.readAccess() ?? false }
        Task { await updater.check(asked: stillOn) }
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
