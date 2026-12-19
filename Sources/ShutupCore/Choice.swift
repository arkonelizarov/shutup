/// Whether Shutup works. Only the person decides that. The setting of macOS follows the choice and never stands for it: it may have
/// been there before Shutup, or have outlived Shutup's own settings.
public struct Choice {
    public enum Result: Sendable {
        case done
        /// macOS did not take the change.
        case refused
        /// Shutup is off, but macOS still opens nothing: someone else set that, or nobody knows any more what was there before.
        case kept
    }

    private let reopening: Reopening
    private let store: any SettingsStore
    private static let key = "isOn"

    public init(reopening: Reopening, store: any SettingsStore) {
        self.reopening = reopening
        self.store = store
    }

    public var isOn: Bool { store.object(forKey: Self.key) as? Bool ?? false }

    /// Turning it off always works, whatever macOS answers. Turning it on does not, if macOS refuses.
    public func set(_ on: Bool) -> Result {
        // Saved first: if the app ends in the middle, the next start finishes it.
        store.set(on, forKey: Self.key)
        let result = settle()
        if on, result == .refused {
            store.set(false, forKey: Self.key)
            _ = settle()
        }
        return result
    }

    /// Brings macOS and the saved list in line with the choice, also after a crash in the middle of a change.
    public func settle() -> Result {
        if isOn { return reopening.block() ? .done : .refused }
        LastApps(store: store).forget()
        if reopening.unblock() { return .done }
        return reopening.isOurs ? .refused : .kept
    }
}
