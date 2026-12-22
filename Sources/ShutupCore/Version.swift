import Foundation

/// A release number such as "0.4.0" or a tag such as "v0.4.0".
public struct Version: Comparable, CustomStringConvertible, Sendable {
    public let parts: [Int]

    public init?(_ text: String) {
        let trimmed = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.count <= 4, parts.allSatisfy({ ($0 ?? -1) >= 0 }) else { return nil }
        self.parts = parts.compactMap { $0 }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    public static func < (a: Version, b: Version) -> Bool {
        for index in 0..<max(a.parts.count, b.parts.count) {
            let x = index < a.parts.count ? a.parts[index] : 0
            let y = index < b.parts.count ? b.parts[index] : 0
            if x != y { return x < y }
        }
        return false
    }

    public static func == (a: Version, b: Version) -> Bool { !(a < b) && !(b < a) }
}

/// A version with its build number, written as Apple does: "1.0.2 (12)".
/// Every release adds one to the build number, so it only ever grows.
public struct Build: Equatable, CustomStringConvertible, Sendable {
    public let version: Version
    public let number: Int

    public init?(version: String, number: String) {
        guard let version = Version(version), !number.isEmpty, number.utf8.allSatisfy({ (48...57).contains($0) }),
              let number = Int(number), number > 0 else { return nil }
        self.version = version
        self.number = number
    }

    public var description: String { "\(version) (\(number))" }

    /// Both must be larger, so that an old build cannot pass for a new one.
    public func isNewer(than other: Build) -> Bool { other.version < version && other.number < number }
}
