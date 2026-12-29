import AppKit
import ShutupCore

/// Made-up data for pictures of the window. Changes nothing on the Mac.
@MainActor final class AppModel: ObservableObject {
    static var sample = (isOn: true, apps: true)
    @Published var isOn = AppModel.sample.isOn
    @Published var autoLaunch = true
    @Published var autoUpdate = true
    @Published var claudeAccess = CommandLine.arguments.contains("claude")
    @Published var showsConnect = CommandLine.arguments.contains("claude")
    @Published var updateNote: String?
    @Published var selected = CommandLine.arguments.contains("chosen") ? "com.apple.iCal" : nil
    @Published var message: String?
    @Published var choices: [AppInfo]?
    @Published var exceptions = AppModel.sample.apps ? [
        ChosenApp(id: "com.apple.mail", name: "Mail"), ChosenApp(id: "com.apple.iCal", name: "Calendar"), ChosenApp(id: "com.apple.Notes", name: "Notes"),
    ] : []
    init() {
        if CommandLine.arguments.contains("message") { message = "Allow Shutup in System Settings → General → Login Items." }
        if CommandLine.arguments.contains("kept") { message = "Apps will still not open after a restart. The README on GitHub can help." }
        if CommandLine.arguments.contains("damaged") { message = Notice.damagedExceptions }
        if CommandLine.arguments.contains("image") { message = Notice.move }
        if CommandLine.arguments.contains("move") { updateNote = "Move Shutup to Applications to update" }
        if CommandLine.arguments.contains("list") {
            choices = AppList.installed().filter { $0.path?.hasPrefix("/System/Applications/") == true }
        }
    }
    func setOn(_ on: Bool) { isOn = on }
    func setAutoLaunch(_ on: Bool) { autoLaunch = on }
    func setClaudeAccess(_ on: Bool) { claudeAccess = on }
    func showConnectHelp() {}
    func openList() {}
    func closeList() {}
    func chooseApp() {}
    func add(_ app: AppInfo) {}
    func remove(_ app: ChosenApp) {}
}
