/// Choosing one row with the arrow keys.
public enum Selection {
    /// The row `step` further, without leaving the list. The first one if none was chosen.
    public static func move(_ chosen: String?, by step: Int, in ids: [String]) -> String? {
        guard !ids.isEmpty else { return nil }
        guard let index = ids.firstIndex(where: { $0 == chosen }) else { return ids[0] }
        return ids[min(max(index + step, 0), ids.count - 1)]
    }

    /// The row that takes the place of a deleted one, so that the next one can be deleted too.
    public static func afterDeleting(_ id: String, in ids: [String]) -> String? {
        guard let index = ids.firstIndex(of: id) else { return nil }
        let rest = ids.filter { $0 != id }
        return rest.isEmpty ? nil : rest[min(index, rest.count - 1)]
    }
}
