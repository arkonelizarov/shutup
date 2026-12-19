import AppKit
import ShutupCore

/// Keeps a single copy of Shutup running for this person.
@MainActor
enum OneCopy {
    /// Returns once the older copies have ended, so that only one ever writes the settings.
    static func quitOlder() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        let older = RunningCopy.older(than: getpid(), in: running.map { RunningCopy(process: $0.processIdentifier, started: $0.launchDate) })
        for app in running where older.contains(app.processIdentifier) {
            app.terminate()
            // Five seconds to end by itself, then one more after it was forced to.
            for tenth in 0..<60 where kill(app.processIdentifier, 0) == 0 {
                if tenth == 50 { app.forceTerminate() }
                usleep(100_000)
            }
        }
    }
}
