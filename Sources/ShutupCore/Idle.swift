import Foundation

/// When an update may replace the app: not while someone uses it.
public enum Idle {
    /// An open window that nobody has touched for this long does not hold back an update.
    public static let patience: TimeInterval = 300

    /// `untouched` is how long ago the window was used, `isAsking` whether a question such as a file dialog is open, and
    /// `isQuietStart` whether apps are being hidden after login: ending then would let them show themselves and lose their list.
    public static func mayRestart(isWindowOpen: Bool, untouched: TimeInterval, isAsking: Bool, isQuietStart: Bool) -> Bool {
        !isAsking && !isQuietStart && (!isWindowOpen || untouched >= patience)
    }
}
