/// What the window says when it opens and has nothing more urgent to tell.
public enum Notice {
    public static let needsLaunch = "Turn on Auto-launch, or no apps will open after a restart."
    public static let move = "Move Shutup to Applications."
    public static let damagedExceptions = "Your exceptions could not be read. Please add them again."

    /// The one about the exceptions comes only once.
    public static func next(isOn: Bool, autoLaunch: Bool, isPassing: Bool, store: any SettingsStore) -> String? {
        if store.object(forKey: ChosenApp.untold) != nil {
            store.removeObject(forKey: ChosenApp.untold)
            return damagedExceptions
        }
        return next(isOn: isOn, autoLaunch: autoLaunch, isPassing: isPassing)
    }

    /// Moving comes first, because Auto-launch is worth turning on only after it.
    public static func next(isOn: Bool, autoLaunch: Bool, isPassing: Bool) -> String? {
        if isPassing { return move }
        return isOn && !autoLaunch ? needsLaunch : nil
    }
}
