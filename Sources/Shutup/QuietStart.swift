import AppKit
import ShutupCore

/// Opens the last apps after login, hidden, and keeps every app hidden that starts in the first two minutes.
/// The exceptions open as usual.
@MainActor
final class QuietStart {
    /// After this, an app that starts was opened by the user.
    private static let duration: Duration = .seconds(120)
    /// An app that starts this soon after a click or a key press was opened by the user.
    private static let reaction: TimeInterval = 2

    private var arrivals = Arrivals(exceptions: [])
    private var ours: Set<String> = []
    private var watching: [Watch<NSRunningApplication>] = []
    private var observers: [NSObjectProtocol] = []
    /// An update must wait until this is over, or the apps would show themselves and their list would be lost.
    private(set) var isRunning = false

    func open(_ ids: [String], exceptions: Set<String>) async {
        isRunning = true
        defer { stop() }
        arrivals = Arrivals(exceptions: exceptions)
        ours = Set(ids)
        // These started before Shutup, by themselves.
        for app in NSWorkspace.shared.runningApplications { appeared(app, byUser: false) }
        for name in [NSWorkspace.willLaunchApplicationNotification, NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { self?.appeared(app) }
            })
        }
        // All at once, as macOS does: one that hangs must not hold back the others.
        for id in ids where NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
            // Removed from the Mac since: nothing to open.
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            let how = NSWorkspace.OpenConfiguration()
            how.hides = !exceptions.contains(id)
            how.activates = false
            how.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: how) { _, error in
                // Only the number: the description names the app.
                if let error = error as NSError? { NSLog("Shutup could not open an app: %@ %ld", error.domain, error.code) }
            }
        }
        try? await Task.sleep(for: Self.duration)
    }

    /// Leaves all apps alone from now on.
    func stop() {
        guard isRunning else { return }
        isRunning = false
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
        watching = []
        arrivals = Arrivals(exceptions: [])
    }

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func since(_ event: CGEventType) -> TimeInterval { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: event) }

    private func appeared(_ app: NSRunningApplication?, byUser: Bool? = nil) {
        guard isRunning, let app, let id = app.idInDock else { return }
        let byUser = byUser ?? (!ours.contains(id) && min(since(.leftMouseDown), since(.keyDown)) < Self.reaction)
        if arrivals.arrived(id, process: app.processIdentifier, at: now, byUser: byUser) {
            // Told the moment the app stops being hidden, so nothing has to be asked over and over.
            watching.append(Watch(app, \.isHidden) { [weak self] app in
                DispatchQueue.main.async { self?.hide(app) }
            })
        }
        hide(app)
    }

    private func hide(_ app: NSRunningApplication) {
        guard isRunning else { return }
        if app.isHidden { return arrivals.hidden(process: app.processIdentifier) }
        if arrivals.shouldHide(process: app.processIdentifier, at: now, sinceClick: since(.leftMouseDown)) { app.hide() }
    }
}
