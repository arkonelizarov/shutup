import Foundation

/// An app that opens as usual, with its windows.
public struct ChosenApp: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    private static let key = "exceptions"
    /// Set when a damaged list was put aside, until the person has been told.
    static let untold = "damagedExceptionsUntold"

    /// The saved list. A damaged one is put aside, where nothing overwrites it, and counts as empty.
    public static func load(from store: any SettingsStore) -> [ChosenApp] {
        guard let saved = store.object(forKey: key) else { return [] }
        if let data = saved as? Data, let apps = try? JSONDecoder().decode([ChosenApp].self, from: data) { return apps }
        var number = 1
        while store.object(forKey: "damagedExceptions\(number)") != nil { number += 1 }
        store.set(saved, forKey: "damagedExceptions\(number)")
        store.set(true, forKey: untold)
        store.removeObject(forKey: key)
        return []
    }

    /// The saved list as it is, changing nothing. Nil if it is damaged: only the window puts a damaged list aside and says so.
    public static func read(from store: any SettingsStore) -> [ChosenApp]? {
        guard let saved = store.object(forKey: key) else { return [] }
        guard let data = saved as? Data else { return nil }
        return try? JSONDecoder().decode([ChosenApp].self, from: data)
    }

    public static func save(_ apps: [ChosenApp], to store: any SettingsStore) {
        // Encoding names and identifiers cannot fail.
        store.set(try? JSONEncoder().encode(apps), forKey: key)
    }
}
