import Foundation

/// An app that opens as usual, with its windows.
public struct ChosenApp: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// A damaged list is an empty one; it must not stop the start.
    public static func list(from data: Data?) -> [ChosenApp] {
        data.flatMap { try? JSONDecoder().decode([ChosenApp].self, from: $0) } ?? []
    }
}
