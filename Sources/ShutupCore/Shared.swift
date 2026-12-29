import CoreFoundation
import Foundation

/// What the app and the programs that Claude starts share, and how they take turns.
public enum Shared {
    /// Without content: a program that sends it can only make Shutup read its own settings again.
    public static let changed = Notification.Name("co.superdone.shutup.changed")
    /// Without content: a program that sends it can only make Shutup install a release signed by its developer, which it does anyway.
    public static let updateNow = Notification.Name("co.superdone.shutup.updateNow")

    /// Only this person's, in their own Library.
    public static func folder(bundleID: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/\(bundleID)")
    }

    /// One change of the settings at a time: the switch and the exceptions.
    public static func settingsLock(bundleID: String) -> URL { folder(bundleID: bundleID).appending(path: "settings.lock") }
    /// One update at a time, by the app or by a program that Claude started.
    public static func updateLock(bundleID: String) -> URL { folder(bundleID: bundleID).appending(path: "update.lock") }

    /// Nil if it cannot be had within `limit`.
    public static func lock(_ file: URL, waiting limit: Duration = .seconds(5)) -> FileLock? {
        _ = try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        return FileLock(file, waiting: limit)
    }

    /// Reads the settings from the disk again: another program may have written them a moment ago.
    @discardableResult
    public static func refresh(bundleID: String) -> Bool { CFPreferencesAppSynchronize(bundleID as CFString) }
}
