import Foundation

/// Gets a new version from GitHub. Nothing here is trusted yet: the signature is checked afterwards.
public enum Download {
    /// Keeps no cache or cookies on the Mac.
    public static var settings: URLSessionConfiguration {
        let settings = URLSessionConfiguration.ephemeral
        // Ten minutes for a whole answer, so a slow download cannot keep an update waiting for days.
        settings.timeoutIntervalForResource = 600
        return settings
    }

    public static func data(_ request: URLRequest, session: URLSession, limit: Int) async throws -> Data {
        var request = request
        // Otherwise an answer up to a minute old may come from the cache.
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.httpShouldHandleCookies = false
        let (bytes, response) = try await session.bytes(for: request)
        // Leaving early, for any reason, also ends the download.
        defer { bytes.task.cancel() }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ShutupError("GitHub did not answer.") }
        return try await Data(bytes, limit: limit)
    }

    /// Returns the app inside `folder`.
    public static func app(_ release: Release, session: URLSession, to folder: URL) async throws -> URL {
        let zip = try await data(URLRequest(url: release.zip), session: session, limit: release.size)
        guard zip.count == release.size else { throw ShutupError("The download failed.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "Shutup.zip")
        try zip.write(to: file)
        let unpacked = folder.appending(path: "unpacked")
        try await Unpack.zip(file, to: unpacked, maxSize: Release.maxSize)
        return try onlyApp(in: unpacked)
    }

    /// The app itself and nothing next to it. A link could lead to another app on this Mac.
    static func onlyApp(in folder: URL) throws -> URL {
        let app = folder.appending(path: "Shutup.app")
        guard try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Shutup.app"],
              try FileManager.default.attributesOfItem(atPath: app.path)[.type] as? FileAttributeType == .typeDirectory else {
            throw ShutupError("The download is not a Shutup app.")
        }
        return app
    }
}
