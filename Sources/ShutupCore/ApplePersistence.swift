import CoreFoundation

/// The user's setting for all apps, the one `defaults write -g ApplePersistence` changes.
public struct ApplePersistence: SystemSetting {
    private let key = "ApplePersistence" as CFString

    public init() {}

    public func read() -> Any? {
        // Another program may have changed it a moment ago.
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    public func write(_ value: Any?) {
        CFPreferencesSetValue(key, value as CFPropertyList?, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        // `Reopening` reads it back, so a refusal does not go unnoticed.
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }
}
