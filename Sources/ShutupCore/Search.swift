import Foundation

/// Finds apps by name, also when the search was typed in the wrong layout: "цфкз" finds Warp.
public enum Search {
    private static let latin = Array("qwertyuiop[]asdfghjkl;'zxcvbnm,.`")
    private static let cyrillic = Array("йцукенгшщзхъфывапролджэячсмитьбюё")
    private static let swap: [Character: Character] = Dictionary(uniqueKeysWithValues: zip(latin, cyrillic) ).merging(zip(cyrillic, latin)) { $1 }

    /// The same keys pressed in the other layout.
    public static func otherLayout(_ text: String) -> String {
        String(text.lowercased().map { swap[$0] ?? $0 })
    }

    /// Names where a word starts with the text come first; the order is kept otherwise.
    public static func filter<Item>(_ items: [Item], _ text: String, name: (Item) -> String) -> [Item] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return items }
        let queries = [text, otherLayout(text)]
        var first: [Item] = [], rest: [Item] = []
        for item in items {
            let name = name(item)
            let found = queries.compactMap { name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) }
            if found.contains(where: { $0.lowerBound == name.startIndex || name[name.index(before: $0.lowerBound)] == " " }) {
                first.append(item)
            } else if !found.isEmpty {
                rest.append(item)
            }
        }
        return first + rest
    }
}
