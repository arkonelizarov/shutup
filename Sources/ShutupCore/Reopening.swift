import Foundation

/// One setting of macOS. In the app it is the real one, in the tests something made up.
public protocol SystemSetting {
    /// What this user has set, or nil.
    func read() -> Any?
    /// Nil removes it.
    func write(_ value: Any?)
}

/// Whether macOS opens the apps of the last session again after a restart.
///
/// macOS writes down the open apps all the time and opens them after a restart, also when "Reopen windows when logging
/// back in" is off (seen on macOS 27.0). The login window skips this when the user's ApplePersistence setting is false.
public struct Reopening {
    private let setting: any SystemSetting
    private let store: any SettingsStore
    private static let saved = "reopeningBefore"

    public init(setting: any SystemSetting, store: any SettingsStore) {
        self.setting = setting
        self.store = store
    }

    public var isBlocked: Bool { (setting.read() as? NSNumber)?.intValue == 0 }

    /// False when macOS did not take the change.
    public func block() -> Bool {
        if isBlocked { return true }
        // Saved first, so that it can be put back even after a crash. An array, because nothing is a value too.
        if store.object(forKey: Self.saved) == nil { store.set([setting.read()].compactMap { $0 }, forKey: Self.saved) }
        setting.write(false)
        return isBlocked
    }

    /// Puts back what was there before. Does nothing to a block that someone else made.
    public func unblock() -> Bool {
        guard let before = store.object(forKey: Self.saved) as? [Any] else { return !isBlocked }
        setting.write(before.first)
        guard !isBlocked else { return false }
        store.removeObject(forKey: Self.saved)
        return true
    }
}
