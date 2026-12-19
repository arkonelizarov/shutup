/// The apps that were open last, to open them again after a restart.
public struct LastApps {
    private let store: any SettingsStore
    private static let key = "lastApps"
    /// The Mac is shutting down: apps are closing because of that, not because the user closed them.
    private var isLeaving = false

    public init(store: any SettingsStore) { self.store = store }

    public var ids: [String] { store.object(forKey: Self.key) as? [String] ?? [] }

    public mutating func leave() { isLeaving = true }

    /// An app was opened, so the Mac is not shutting down after all.
    public mutating func stay() { isLeaving = false }

    /// Writing down begins, perhaps again. A shutdown that was cancelled before no longer counts.
    public mutating func start(_ ids: Set<String>) {
        stay()
        save(ids)
    }

    public func save(_ ids: Set<String>) {
        let new = ids.sorted()
        if !isLeaving, new != self.ids { store.set(new, forKey: Self.key) }
    }

    public func forget() { store.removeObject(forKey: Self.key) }
}
