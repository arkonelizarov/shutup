import AppKit
import ShutupCore

/// Remembers which apps are open, as macOS does itself, so that they can be opened again after a restart.
@MainActor
final class OpenApps {
    private var last: LastApps
    private var observers: [NSObjectProtocol] = []
    private var later: Task<Void, Never>?

    init(store: any SettingsStore) { last = LastApps(store: store) }

    var ids: [String] { last.ids }

    func start() {
        guard observers.isEmpty else { return }
        observe(NSWorkspace.didLaunchApplicationNotification) { $0.last.stay(); $0.save() }
        observe(NSWorkspace.willPowerOffNotification) { $0.last.leave() }
        observe(NSWorkspace.didTerminateApplicationNotification) { apps in
            // When the Mac shuts down, the apps close one after another, and Shutup is gone before this time is over.
            apps.later?.cancel()
            apps.later = Task { [weak apps] in
                try? await Task.sleep(for: .seconds(10))
                if !Task.isCancelled { apps?.save() }
            }
        }
        last.start(open)
    }

    /// The list itself is deleted by `Choice`.
    func stop() {
        later?.cancel()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
    }

    /// The ones with an icon in the Dock. Finder is always there.
    private var open: Set<String> { Set(NSWorkspace.shared.runningApplications.compactMap(\.idInDock)) }

    private func save() { last.save(open) }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor (OpenApps) -> Void) {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        })
    }
}

extension NSRunningApplication {
    /// The bundle identifier of an app with an icon in the Dock, except Finder.
    var idInDock: String? {
        guard activationPolicy == .regular, let id = bundleIdentifier, id != "com.apple.finder", id != Bundle.main.bundleIdentifier else { return nil }
        return id
    }
}
