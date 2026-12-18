import Foundation

/// The apps that start after login, and which of them to hide when they show themselves.
public struct Arrivals {
    private struct App {
        let since: TimeInterval
        var hush = Hush()
    }

    private let exceptions: Set<String>
    private var apps: [Int32: App] = [:]

    public init(exceptions: Set<String>) { self.exceptions = exceptions }

    /// Returns whether this is a new app to keep hidden. One that the user has just opened is left alone from then on.
    public mutating func arrived(_ id: String, process: Int32, at now: TimeInterval, byUser: Bool) -> Bool {
        guard !exceptions.contains(id), apps[process] == nil else { return false }
        var app = App(since: now)
        if byUser { app.hush.stop() }
        apps[process] = app
        return !byUser
    }

    public mutating func hidden(process: Int32) { apps[process]?.hush.hidden() }

    /// The app has just shown itself.
    public mutating func shouldHide(process: Int32, at now: TimeInterval, sinceClick: TimeInterval) -> Bool {
        guard let app = apps[process] else { return false }
        return apps[process]?.hush.shouldHide(sinceLaunch: now - app.since, sinceClick: sinceClick) ?? false
    }
}

/// Some apps show themselves although they were opened hidden. This decides whether to hide one again.
public struct Hush: Sendable {
    /// An app that shows a window later than this has probably been asked to.
    public static let patience: TimeInterval = 20
    /// A hidden app that comes back this soon after a click was opened by the user.
    public static let click: TimeInterval = 1
    /// Never fight an app forever.
    public static let maxHides = 10
    public private(set) var hides = 0
    public private(set) var isOver = false
    /// The app has really been out of sight. Hiding one that is still starting may do nothing.
    public private(set) var wasHidden = false

    public init() {}

    public mutating func stop() { isOver = true }

    public mutating func hidden() { wasHidden = true }

    /// A click means nothing until the app was hidden: it has only just started, and the user may be clicking anywhere.
    /// A key press never counts: the user may be typing in another app, which is when a window in the way
    /// is worst.
    public mutating func shouldHide(sinceLaunch: TimeInterval, sinceClick: TimeInterval) -> Bool {
        if sinceLaunch > Self.patience || (wasHidden && sinceClick < Self.click) || hides >= Self.maxHides { isOver = true }
        guard !isOver else { return false }
        hides += 1
        return true
    }
}
