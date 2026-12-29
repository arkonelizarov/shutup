import Foundation

/// The switch and the exceptions for Claude, decided here and tested with a made-up Mac. The program that Claude starts
/// changes them itself, with the same `Choice` as the window, under the same lock; the open app then reads them again.
@MainActor
public final class ClaudeSettings {
    /// What it needs from the Mac.
    public struct World {
        public var store: any SettingsStore
        public var setting: any SystemSetting
        /// Reads the settings from the disk again: the window may have changed them.
        public var refresh: @MainActor () -> Void
        /// Held while the settings change; nil if it cannot be had now.
        public var lock: @MainActor () -> AnyObject?
        public var autoLaunch: @MainActor () -> LoginItemState
        /// A person opened Shutup. This program never counts.
        public var isAppOpen: @MainActor () -> Bool
        /// Every app that can be an exception: not Finder and not Shutup.
        public var installed: @MainActor () -> [ChosenApp]
        /// Tells the open app to read the settings again, without content.
        public var tellApp: @MainActor () -> Void
        public var isAllowed: @MainActor () -> Bool
        /// "1.1.0 (5)".
        public var version: String

        public init(store: any SettingsStore, setting: any SystemSetting, refresh: @escaping @MainActor () -> Void,
                    lock: @escaping @MainActor () -> AnyObject?, autoLaunch: @escaping @MainActor () -> LoginItemState,
                    isAppOpen: @escaping @MainActor () -> Bool, installed: @escaping @MainActor () -> [ChosenApp],
                    tellApp: @escaping @MainActor () -> Void, isAllowed: @escaping @MainActor () -> Bool, version: String) {
            (self.store, self.setting, self.refresh, self.lock, self.autoLaunch, self.isAppOpen) = (store, setting, refresh, lock, autoLaunch, isAppOpen)
            (self.installed, self.tellApp, self.isAllowed, self.version) = (installed, tellApp, isAllowed, version)
        }
    }

    private let world: World
    public init(_ world: World) { self.world = world }

    private var choice: Choice { Choice(reopening: reopening, store: world.store) }
    private var reopening: Reopening { Reopening(setting: world.setting, store: world.store) }

    static let busy = MCPResult.message("Shutup is changing its settings right now. Try again in a moment. Nothing was done.", isError: true)
    static let damaged = MCPResult.message("Shutup's list of exceptions could not be read. The person can open the Shutup window, "
                                           + "which puts the damaged list aside and says so. Nothing was done.", isError: true)
    static let accessOff = MCPResult.message(ShutupTools.whereToAllow, isError: true)

    // MARK: - Status

    public func status(limit: Int, offset: Int) -> MCPResult {
        world.refresh()
        let isOn = choice.isOn, isBlocked = reopening.isBlocked, autoLaunch = world.autoLaunch(), isAppOpen = world.isAppOpen()
        var content: [String: MCPValue] = [
            "quiet_after_restart": .bool(isOn),
            "macos_reopens_windows": .bool(!isBlocked),
            "auto_launch": .string(Self.name(of: autoLaunch)),
            "shutup_open": .bool(isAppOpen),
            "auto_update": .bool(world.store.object(forKey: "autoUpdate") as? Bool ?? true),
            "version": .string(world.version),
        ]
        var words = Self.state(isOn: isOn, isBlocked: isBlocked, autoLaunch: autoLaunch, isAppOpen: isAppOpen)
        if let apps = ChosenApp.read(from: world.store) {
            let page = apps.dropFirst(offset).prefix(limit)
            content["exceptions"] = .array(page.map { .string($0.name) })
            content["exceptions_total"] = .int(apps.count)
            content["has_more"] = .bool(offset + page.count < apps.count)
            if isOn { words += apps.isEmpty ? " There are no exceptions." : (apps.count == 1 ? " 1 exception opens as usual." : " \(apps.count) exceptions open as usual.") }
        } else {
            words += " Shutup's list of exceptions could not be read; the Shutup window puts it aside and says so."
        }
        content["message"] = .string(words)
        return MCPResult(content)
    }

    static func name(of state: LoginItemState) -> String {
        switch state {
        case .on: "on"
        case .off: "off"
        case .needsApproval: "needs_approval"
        }
    }

    /// In words, also when macOS does not do what Shutup was told.
    static func state(isOn: Bool, isBlocked: Bool, autoLaunch: LoginItemState, isAppOpen: Bool) -> String {
        var words: String
        switch (isOn, isBlocked) {
        case (true, true): words = "After a restart, the apps that were open start hidden, and no windows come back."
        case (true, false): words = "Quiet after restart is on in Shutup, but macOS will still reopen windows after a restart: its setting "
            + "was changed elsewhere. Opening the Shutup window sets it again."
        case (false, true): words = "Quiet after restart is off in Shutup, but macOS still reopens no windows after a restart: something "
            + "else set this. The README of Shutup tells how to undo it."
        case (false, false): words = "Quiet after restart is off: macOS reopens windows after a restart as usual."
        }
        guard isOn else { return words }
        switch autoLaunch {
        case .on: break
        case .off: words += " Auto-launch is off, so Shutup does not start after a restart, and the apps that were open do not open at all."
        case .needsApproval: words += " Auto-launch waits for approval in System Settings → General → Login Items; until then Shutup does not "
            + "start after a restart."
        }
        if !isAppOpen { words += " Shutup is not open now, so it does not see which apps are open: after a restart it opens the ones it saw last." }
        return words
    }

    // MARK: - The switch

    public func setQuiet(_ on: Bool) -> MCPResult {
        guard let held = world.lock() else { return Self.busy }
        defer { withExtendedLifetime(held) {} }
        // Under the lock, because the person may have turned access off while it was waited for.
        guard world.isAllowed() else { return Self.accessOff }
        world.refresh()
        let result = choice.set(on)
        defer { world.tellApp() }
        // Said only from what is read back.
        world.refresh()
        let isOn = choice.isOn, isBlocked = reopening.isBlocked, autoLaunch = world.autoLaunch()
        let content: [String: MCPValue] = ["quiet_after_restart": .bool(isOn), "macos_reopens_windows": .bool(!isBlocked),
                                           "auto_launch": .string(Self.name(of: autoLaunch))]
        let words = Self.state(isOn: isOn, isBlocked: isBlocked, autoLaunch: autoLaunch, isAppOpen: world.isAppOpen())
        switch result {
        case .done where isOn == on:
            return MCPResult(content.merging(["message": .string(words)]) { $1 })
        case .kept where !on:
            return MCPResult(content.merging(["message": .string(words)]) { $1 })
        default:
            let failed = on ? "macOS did not accept the change, so quiet after restart is off." : "macOS did not take back its setting. Try again."
            return MCPResult(content.merging(["message": .string(failed + " " + words)]) { $1 }, isError: true)
        }
    }

    // MARK: - Exceptions

    public func add(_ name: String) -> MCPResult {
        // Read before the lock: looking through the folders takes a moment.
        let found = world.installed().filter { $0.name == name }
        guard !found.isEmpty else {
            return .message("No installed app has this exact name. Use the name as Finder shows it, such as \"Mail\". Nothing was done.", isError: true)
        }
        guard found.count == 1, let app = found.first else {
            return .message("\(found.count) installed apps have this name. The person can add the right one in the Shutup window. Nothing was done.", isError: true)
        }
        return change { apps in
            if apps.contains(where: { $0.id == app.id }) { return (apps, "\(app.name) is an exception already: it opens as usual after a restart.") }
            return (apps + [app], "\(app.name) now opens as usual after a restart.")
        } check: { $0.contains { $0.id == app.id } }
    }

    public func remove(_ name: String) -> MCPResult {
        var gone: String?
        return change { apps in
            let found = apps.filter { $0.name == name }
            guard !found.isEmpty else { return nil }
            guard found.count == 1, let app = found.first else { return (apps, nil) }
            gone = app.id
            return (apps.filter { $0.id != app.id }, "\(app.name) is no longer an exception: after a restart it starts hidden like the other apps.")
        } check: { apps in gone.map { id in !apps.contains { $0.id == id } } ?? false }
    }

    /// Under the lock, from the list as it is on the disk now, so that nothing the window added meanwhile is lost.
    /// `edit` gives nil when nothing has this name, and no words when two have it.
    private func change(_ edit: ([ChosenApp]) -> (apps: [ChosenApp], words: String?)?, check: ([ChosenApp]) -> Bool) -> MCPResult {
        guard let held = world.lock() else { return Self.busy }
        defer { withExtendedLifetime(held) {} }
        guard world.isAllowed() else { return Self.accessOff }
        world.refresh()
        guard let apps = ChosenApp.read(from: world.store) else { return Self.damaged }
        guard let (new, words) = edit(apps) else {
            return .message("No exception has this exact name. get_status lists them. Nothing was done.", isError: true)
        }
        guard let words else {
            return .message("Two exceptions have this name. The person can remove the right one in the Shutup window. Nothing was done.", isError: true)
        }
        if new != apps {
            ChosenApp.save(new, to: world.store)
            world.tellApp()
        }
        // Said only from what is read back.
        world.refresh()
        guard let saved = ChosenApp.read(from: world.store), check(saved) else {
            return .message("Shutup could not save its list of exceptions.", isError: true)
        }
        return MCPResult(["message": .string(words), "exceptions_total": .int(saved.count)])
    }
}
