import AppKit

struct AppInfo: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    var path: String?
}

/// The apps installed on this Mac. Read only when the list is opened.
enum AppList {
    static func installed() -> [AppInfo] {
        let files = FileManager.default
        let folders = ["/Applications", "/System/Applications", files.homeDirectoryForCurrentUser.path + "/Applications"]
        var paths = ["/System/Library/CoreServices/Finder.app"]
        for folder in folders {
            for item in (try? files.contentsOfDirectory(atPath: folder)) ?? [] {
                let path = folder + "/" + item
                if item.hasSuffix(".app") {
                    paths.append(path)
                } else if !item.hasPrefix(".") {
                    // One level deeper, for Utilities and folders such as "Adobe Photoshop".
                    paths += ((try? files.contentsOfDirectory(atPath: path)) ?? []).filter { $0.hasSuffix(".app") }.map { path + "/" + $0 }
                }
            }
        }
        var seen = Set<String>()
        return paths.compactMap { app(at: $0) }
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func app(at path: String) -> AppInfo? {
        guard let id = Bundle(path: path)?.bundleIdentifier else { return nil }
        let name = FileManager.default.displayName(atPath: path)
        return AppInfo(id: id, name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name, path: path)
    }

    static func icon(_ app: String, path: String? = nil) -> NSImage {
        guard let path = path ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: app)?.path else {
            return NSWorkspace.shared.icon(for: .application)
        }
        return NSWorkspace.shared.icon(forFile: path)
    }
}
