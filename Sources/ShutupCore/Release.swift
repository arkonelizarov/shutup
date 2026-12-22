import Foundation

extension Data {
    /// Collects an answer from the network and stops as soon as it is longer than it may be.
    public init<Bytes: AsyncSequence>(_ bytes: Bytes, limit: Int) async throws where Bytes.Element == UInt8 {
        self.init()
        for try await byte in bytes {
            guard count < limit else { throw ShutupError("The answer is too long.") }
            append(byte)
        }
    }
}

/// The newest release, read from where GitHub sends a visitor who asks for it.
public struct Release: Equatable, Sendable {
    public let version: Version
    public let zip: URL
    /// Shutup is about 1 MB. Anything far larger is not Shutup.
    public static let maxSize = 50_000_000

    private static func pages(of repository: String) -> String { "https://github.com/\(repository)/releases" }

    /// The page that leads to the newest release.
    public static func latest(of repository: String) throws -> URL {
        guard let url = URL(string: pages(of: repository) + "/latest") else { throw ShutupError("The repository has a wrong name.") }
        return url
    }

    /// Only the version is taken from `location`, and only if the rest is exactly as expected.
    public init(location: String, repository: String) throws {
        let start = Self.pages(of: repository) + "/tag/v", text = String(location.dropFirst(start.count))
        // Written back, the version must be the same text: no "01", no "+1" and nothing after it.
        guard location.hasPrefix(start), let version = Version(text), version.parts.count == 3, version.description == text,
              let zip = URL(string: Self.pages(of: repository) + "/download/v\(version)/Shutup.zip") else {
            throw ShutupError("GitHub named no release of Shutup.")
        }
        self.version = version
        self.zip = zip
    }

    /// Whether the app on the disk is older. Not the running one: a person may have replaced it by hand meanwhile.
    public func isNewer(than app: URL) throws -> Bool {
        guard let installed = Self.version(of: app) else { throw ShutupError("Could not read the installed version.") }
        return installed < version
    }

    /// Whether the downloaded app is the version that was promised, and both its version and its build number
    /// are larger than those of the app on the disk.
    public func mayReplace(_ installed: URL, with app: URL) -> Bool {
        guard let new = Self.build(of: app), let old = Self.build(of: installed) else { return false }
        return new.version == version && new.isNewer(than: old)
    }

    /// Read from the disk every time. `Bundle` remembers its first answer for a path.
    public static func version(of app: URL) -> Version? {
        (info(of: app)?["CFBundleShortVersionString"] as? String).flatMap(Version.init)
    }

    /// The version with its build number, also read from the disk every time.
    public static func build(of app: URL) -> Build? {
        guard let info = info(of: app), let version = info["CFBundleShortVersionString"] as? String,
              let number = info["CFBundleVersion"] as? String else { return nil }
        return Build(version: version, number: number)
    }

    private static func info(of app: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }
}
