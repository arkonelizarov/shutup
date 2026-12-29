import AppKit
import ServiceManagement
import ShutupCore

/// Shutup as Claude starts it, with `--mcp`: no icon, no window, no model of the app. It changes the switch and the
/// exceptions itself, with the same code as the window and under the same lock, and then tells the open app to read them
/// again. For an update it asks the open app, or installs by itself when Shutup is closed.
@MainActor
enum ClaudeMode {
    private static let steps = UpdateSteps.standard
    private static let session = URLSession(configuration: Download.settings)
    private static var bundleID: String { steps.bundleID }

    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    /// This program's own version, as it was started.
    private static let own = Build(version: info("CFBundleShortVersionString"), number: info("CFBundleVersion"))
    static var shown: String { own?.description ?? info("CFBundleShortVersionString") }

    private static func isAllowed() -> Bool { ClaudeAccess.isOn(bundleID: bundleID) }

    static func app() -> MCPApp {
        let tools = ShutupTools.tools(
            status: { limit, offset in settings.status(limit: limit, offset: offset) },
            setQuiet: { settings.setQuiet($0) },
            add: { settings.add($0) },
            remove: { settings.remove($0) },
            check: { await updates.check($0) },
            update: { await updates.update($0) })
        return ShutupTools.app(version: shown, tools: tools, isAllowed: { isAllowed() }, replacedBy: replacedBy)
    }

    /// The version on the disk, if an update has put another build there since this program started.
    private static func replacedBy() -> String? {
        guard let build = Release.build(of: steps.installed), build != own else { return nil }
        return build.description
    }

    /// The app that a person opened. This program never counts: it has no `NSApplication`, so macOS does not list it.
    private static var isAppOpen: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { $0.processIdentifier != getpid() }
    }

    private static func tell(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
    }

    // MARK: - The switch and the exceptions

    private static let settings = makeSettings()

    private static func makeSettings() -> ClaudeSettings {
        ClaudeSettings(ClaudeSettings.World(
        store: UserDefaults.standard,
        setting: ApplePersistence(),
        refresh: { Shared.refresh(bundleID: bundleID) },
        lock: { Shared.lock(Shared.settingsLock(bundleID: bundleID)) },
        autoLaunch: {
            switch SMAppService.mainApp.status {
            case .enabled: .on
            case .requiresApproval: .needsApproval
            default: .off
            }
        },
        isAppOpen: { isAppOpen },
        installed: {
            AppList.installed().filter { $0.id != "com.apple.finder" && $0.id != bundleID }.map { ChosenApp(id: $0.id, name: $0.name) }
        },
        tellApp: { tell(Shared.changed) },
        isAllowed: { isAllowed() },
        version: shown))
    }

    // MARK: - Update

    private static let updates = makeUpdates()

    private static func makeUpdates() -> ClaudeUpdate {
        ClaudeUpdate(ClaudeUpdate.World(
        isSet: steps.isSet,
        installed: { Release.version(of: steps.installed) },
        shown: { Release.build(of: steps.installed)?.description ?? Release.version(of: steps.installed)?.description ?? "" },
        latest: { try await steps.latest(session: session) },
        canReplace: { steps.canReplace },
        isAppOpen: { isAppOpen },
        isAllowed: { isAllowed() },
        askApp: { tell(Shared.updateNow) },
        fetch: { try await steps.fetch($0, session: session, to: folder) },
        verify: { try await steps.verify($0, $1) },
        replace: { try steps.replace(with: $0, check: $1) },
        isInstalledSigned: { steps.isSigned(steps.installed) },
        cleanUp: { Unpack.remove(folder) }))
    }

    /// One per program; removed after every update.
    private static let folder = FileManager.default.temporaryDirectory.appending(path: "Shutup-update-" + UUID().uuidString)
}
