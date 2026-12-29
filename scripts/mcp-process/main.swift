// A stand-in for Shutup, built from the shared MCP file and ShutupCore, to test the processes: what stays after SIGKILL,
// a closed input, signals, and several writers of one list at once. It never touches Shutup's own settings or the setting
// of macOS: every path comes in the request, and the list is a file there. Built and run by scripts/test-mcp-process.sh.
import Foundation

/// Settings in one file of the folder, read again on `refresh` and written whole in one step.
final class FileStore: SettingsStore {
    private let file: URL
    private var values: [String: Any] = [:]
    init(_ folder: URL) { file = folder.appending(path: "settings.plist") }
    func refresh() {
        values = (try? Data(contentsOf: file)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
    }
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value; save() }
    func removeObject(forKey key: String) { values[key] = nil; save() }
    private func save() {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0) else { return }
        try? data.write(to: file, options: .atomic)
    }
}

/// Never the real one.
final class NoSetting: SystemSetting {
    func read() -> Any? { nil }
    func write(_ value: Any?) {}
}

@MainActor
func settings(_ folder: URL, apps: [ChosenApp]) -> ClaudeSettings {
    let store = FileStore(folder)
    return ClaudeSettings(ClaudeSettings.World(
        store: store, setting: NoSetting(), refresh: { store.refresh() },
        lock: { Shared.lock(folder.appending(path: "settings.lock"), waiting: .seconds(30)) },
        autoLaunch: { .on }, isAppOpen: { false }, installed: { apps }, tellApp: {}, isAllowed: { true }, version: "1"))
}

@MainActor
func app() -> MCPApp {
    let folder = MCPArgument("folder", "The settings' folder.", .string(minLength: 2, maxLength: 1024, prefix: "/"), isRequired: true)
    let add = MCPTool(name: "add_exceptions", title: "Add exceptions", description: "Waits, then adds exceptions one after another.",
                      hints: .init(readOnly: false, destructive: false, idempotent: false, openWorld: false),
                      arguments: [folder,
                                  MCPArgument("count", "How many.", .integer(minimum: 1, maximum: 200), isRequired: true),
                                  MCPArgument("name", "Their name.", .string(minLength: 1, maxLength: 20), isRequired: true),
                                  MCPArgument("wait", "Milliseconds before it begins.", .integer(minimum: 0, maximum: 10_000)),
                                  MCPArgument("pause", "Milliseconds between two.", .integer(minimum: 0, maximum: 1_000))]) { arguments, call in
        try? await Task.sleep(for: .milliseconds(arguments["wait"]?.int ?? 0))
        let count = arguments["count"]?.int ?? 0, name = arguments["name"]?.string ?? ""
        let apps = (0..<count).map { ChosenApp(id: "co.example.\(name).\($0)", name: "\(name)-\($0)") }
        let place = settings(URL(filePath: arguments["folder"]?.string ?? "/nonexistent"), apps: apps)
        var added = 0
        for app in apps {
            guard !call.isStopped else { break }
            if !place.add(app.name).isError { added += 1 }
            try? await Task.sleep(for: .milliseconds(arguments["pause"]?.int ?? 0))
        }
        return MCPResult(["added": .int(added)])
    }
    return MCPApp(name: "test", title: "Test", version: "1", instructions: "", tools: [add], isAllowed: { true },
                  whereToAllow: "", replacedBy: { nil })
}

switch MCPMode.asked(CommandLine.arguments) {
case .yes: MCPMode.run { app() }
case .wrongly, .no:
    FileHandle.standardError.write(Data("Usage: mcp-process --mcp\n".utf8))
    exit(64)
}
