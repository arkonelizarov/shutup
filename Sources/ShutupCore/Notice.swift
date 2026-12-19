/// What the window says when it opens and has nothing more urgent to tell.
public enum Notice {
    public static let needsLaunch = "Turn on Auto-launch, or no apps will open after a restart."
    public static let damagedExceptions = "Your exceptions could not be read. Please add them again."

    /// The one about the exceptions comes only once.
    public static func next(isOn: Bool, autoLaunch: Bool, store: any SettingsStore) -> String? {
        if store.object(forKey: ChosenApp.untold) != nil {
            store.removeObject(forKey: ChosenApp.untold)
            return damagedExceptions
        }
        return isOn && !autoLaunch ? needsLaunch : nil
    }
}
