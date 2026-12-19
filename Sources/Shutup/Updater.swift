import AppKit
import Security
import ShutupCore

/// Installs new releases from GitHub by itself. A download is used only if it is signed with the
/// same team's Developer ID, notarized by Apple and newer than this copy; otherwise it is ignored.
@MainActor
final class Updater {
    private let repository: String
    private let team: String
    private let bundleID = Bundle.main.bundleIdentifier ?? ""
    private let current = Version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") ?? Version("0")!
    /// Tells the new copy that an update opened it, not a person.
    static let quietly = "--quietly"
    private let session = URLSession(configuration: Download.settings)
    private var isRunning = false
    private var clearing: Task<Void, Never>?
    private var isEnabled: @MainActor () -> Bool = { false }
    private var mayRestart: @MainActor () -> Bool = { false }
    /// What the updater is doing, in a few words, or nil when there is nothing to say.
    var onNote: (String?) -> Void = { _ in }

    init(repository: String, team: String) {
        self.repository = repository
        self.team = team
    }

    /// Checks a minute after launch and then every hour, while `isEnabled` says so.
    func start(isEnabled: @escaping @MainActor () -> Bool, mayRestart: @escaping @MainActor () -> Bool) {
        self.isEnabled = isEnabled
        self.mayRestart = mayRestart
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            while let self {
                await self.check()
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }

    /// Looks for a newer release right now and installs it.
    func check() async {
        guard !repository.isEmpty, !team.isEmpty, isEnabled(), !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        clearing?.cancel()
        onNote("Checking…")
        let folder = FileManager.default.temporaryDirectory.appending(path: "Shutup-update-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let release = try await latestRelease()
            if current < release.version {
                // Also when macOS runs a fresh download from a read-only place.
                guard FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path) else {
                    onNote("Move Shutup to Applications to update")
                    return
                }
                onNote("Updating to \(release.version)…")
                let app = try await Download.app(release, session: session, to: folder)
                try await verify(app, version: release.version)
                try await Install.whenAllowed(isEnabled: isEnabled, mayRestart: mayRestart,
                                              verify: { try await self.verify(app, version: release.version) },
                                              install: { try self.install(app, from: folder) })
                onNote(nil)
                return
            }
            onNote("Up to date · \(current)")
        } catch {
            // Tried again at the next check; nothing the user must do.
            NSLog("Shutup update failed: %@", error.localizedDescription)
            onNote("Could not update")
        }
        // The result stays for a moment; a new check does not have to wait for it.
        clearing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { self?.onNote(nil) }
        }
    }

    private func latestRelease() async throws -> Release {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        return try Release(json: try await Download.data(request, session: session, limit: 1_000_000))
    }

    /// Same identifier, same team, Developer ID, notarized, every nested part intact, and the version
    /// the release promised. Off the main thread, because it takes a while.
    nonisolated private func verify(_ app: URL, version: Version) async throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let text = Signature.requirement(identifier: bundleID, team: team)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else {
            throw ShutupError("Could not check the download.")
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw ShutupError("The download is not signed by Shutup's developer.")
        }
        guard Release.version(of: app) == version else { throw ShutupError("The download is not the expected version.") }
    }

    /// Swaps the app in place and opens the new copy quietly, once this one is gone.
    private func install(_ app: URL, from folder: URL) throws {
        let installed = Bundle.main.bundleURL
        try Install.replace(installed, with: app)
        let reopen = Process()
        reopen.executableURL = URL(filePath: "/bin/sh")
        reopen.arguments = ["-c", Reopen.script(), installed.path, String(ProcessInfo.processInfo.processIdentifier), Self.quietly]
        try reopen.run()
        // Quitting skips the usual cleanup.
        try? FileManager.default.removeItem(at: folder)
        NSApp.terminate(nil)
    }
}
