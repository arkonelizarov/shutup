import Security
import XCTest
@testable import ShutupCore

private final class FakeSetting: SystemSetting {
    var value: Any?
    /// macOS refuses to change it.
    var isLocked = false
    init(_ value: Any? = nil) { self.value = value }
    func read() -> Any? { value }
    func write(_ value: Any?) { if !isLocked { self.value = value } }
}

final class ReopeningTests: XCTestCase {
    func testBlocksAndPutsBackNothing() {
        let setting = FakeSetting(), store = FakeStore(), reopening = Reopening(setting: setting, store: store)
        XCTAssertFalse(reopening.isBlocked)
        XCTAssertTrue(reopening.block())
        XCTAssertEqual(setting.value as? Bool, false)
        XCTAssertTrue(reopening.unblock())
        XCTAssertNil(setting.value)
        XCTAssertTrue(store.values.isEmpty)
    }

    func testPutsBackWhatWasThere() {
        let setting = FakeSetting(true), reopening = Reopening(setting: setting, store: FakeStore())
        XCTAssertTrue(reopening.block())
        XCTAssertTrue(reopening.block())
        XCTAssertTrue(reopening.unblock())
        XCTAssertEqual(setting.value as? Bool, true)
    }

    /// The app ended between saving and writing, or something else turned the setting on again.
    func testRemembersTheFirstValueAfterACrash() {
        let setting = FakeSetting(), store = FakeStore(["reopeningBefore": [Any]()]), reopening = Reopening(setting: setting, store: store)
        setting.value = true
        XCTAssertTrue(reopening.block())
        XCTAssertTrue(reopening.unblock())
        XCTAssertNil(setting.value)
    }

    func testLeavesSomeoneElsesBlockAlone() {
        let setting = FakeSetting(false), store = FakeStore(), reopening = Reopening(setting: setting, store: store)
        XCTAssertTrue(reopening.block())
        XCTAssertTrue(store.values.isEmpty)
        XCTAssertFalse(reopening.unblock())
        XCTAssertEqual(setting.value as? Bool, false)
    }

    func testSaysWhenMacOSRefuses() {
        let setting = FakeSetting(), store = FakeStore(), reopening = Reopening(setting: setting, store: store)
        setting.isLocked = true
        XCTAssertFalse(reopening.block())
        setting.value = false
        XCTAssertFalse(reopening.unblock())
        XCTAssertNotNil(store.values["reopeningBefore"], "Kept for another try")
    }

    func testUnderstandsWhatPeopleTypeInTerminal() {
        XCTAssertTrue(Reopening(setting: FakeSetting(0), store: FakeStore()).isBlocked)
        XCTAssertFalse(Reopening(setting: FakeSetting(1), store: FakeStore()).isBlocked)
        XCTAssertFalse(Reopening(setting: FakeSetting("what"), store: FakeStore()).isBlocked)
    }
}

final class ChosenAppTests: XCTestCase {
    func testListSurvivesSaving() throws {
        let apps = [ChosenApp(id: "com.example.a", name: "A")]
        XCTAssertEqual(ChosenApp.list(from: try JSONEncoder().encode(apps)), apps)
    }

    /// What Shutup 0.1.0 wrote.
    func testReadsTheListOfAnOlderVersion() {
        let saved = Data(#"[{"id":"com.apple.mail","name":"Mail"}]"#.utf8)
        XCTAssertEqual(ChosenApp.list(from: saved), [ChosenApp(id: "com.apple.mail", name: "Mail")])
    }

    func testDamagedListIsEmpty() {
        XCTAssertEqual(ChosenApp.list(from: nil), [])
        XCTAssertEqual(ChosenApp.list(from: Data("shutup".utf8)), [])
    }
}

final class LastAppsTests: XCTestCase {
    func testKeepsTheListWhileTheMacShutsDown() {
        let store = FakeStore()
        var last = LastApps(store: store)
        last.save(["b", "a"])
        XCTAssertEqual(last.ids, ["a", "b"])
        last.leave()
        last.save([])
        XCTAssertEqual(last.ids, ["a", "b"])
        last.stay()
        last.save(["c"])
        XCTAssertEqual(last.ids, ["c"])
    }

    func testForgetsWhenTurnedOff() {
        let store = FakeStore(), last = LastApps(store: store)
        last.save(["a"])
        last.forget()
        XCTAssertTrue(store.values.isEmpty)
    }

    func testDamagedListIsEmpty() {
        XCTAssertEqual(LastApps(store: FakeStore(["lastApps": 5])).ids, [])
    }
}

final class ArrivalsTests: XCTestCase {
    func testHidesEveryAppButTheExceptions() {
        var arrivals = Arrivals(exceptions: ["loud"])
        XCTAssertTrue(arrivals.arrived("quiet", process: 1, at: 100, byUser: false))
        XCTAssertFalse(arrivals.arrived("quiet", process: 1, at: 101, byUser: false), "Already known")
        XCTAssertFalse(arrivals.arrived("loud", process: 2, at: 100, byUser: false))
        XCTAssertTrue(arrivals.shouldHide(process: 1, at: 101, sinceClick: 60))
        XCTAssertFalse(arrivals.shouldHide(process: 2, at: 101, sinceClick: 60))
        XCTAssertFalse(arrivals.shouldHide(process: 1, at: 101 + Hush.patience, sinceClick: 60), "Counted from the start of the app")
    }

    func testLeavesAloneWhatTheUserOpened() {
        var arrivals = Arrivals(exceptions: [])
        XCTAssertFalse(arrivals.arrived("app", process: 1, at: 100, byUser: true))
        XCTAssertFalse(arrivals.arrived("app", process: 1, at: 103, byUser: false), "The same app, told again later")
        XCTAssertFalse(arrivals.shouldHide(process: 1, at: 103, sinceClick: 60))
    }
}

private final class Watched: NSObject {
    @objc dynamic var isHidden = true
}

final class WatchTests: XCTestCase {
    /// Shutup once crashed right after login, because nothing else kept the apps it watched.
    func testKeepsTheObjectWhileItWatches() {
        weak var object: Watched?
        var watch: Watch<Watched>?
        let told = expectation(description: "Told about the change")
        autoreleasepool {
            let new = Watched()
            object = new
            watch = Watch(new, \.isHidden) { _ in told.fulfill() }
        }
        XCTAssertNotNil(object)
        object?.isHidden = false
        wait(for: [told], timeout: 1)
        watch = nil
        XCTAssertNil(object, "Let go together with the watch")
        XCTAssertNil(watch)
    }
}

final class HushTests: XCTestCase {
    func testHidesAnAppThatShowsItself() {
        var hush = Hush()
        XCTAssertTrue(hush.shouldHide(sinceLaunch: 0.4, sinceClick: 60))
        XCTAssertTrue(hush.shouldHide(sinceLaunch: 2, sinceClick: 60))
    }

    func testLeavesAnAppTheUserClicked() {
        var hush = Hush()
        XCTAssertTrue(hush.shouldHide(sinceLaunch: 1, sinceClick: 0.2), "Just started, the click was for something else")
        XCTAssertTrue(hush.shouldHide(sinceLaunch: 1.2, sinceClick: 0.2), "The first try may do nothing while the app starts")
        hush.hidden()
        XCTAssertFalse(hush.shouldHide(sinceLaunch: 3, sinceClick: 0.2))
        XCTAssertFalse(hush.shouldHide(sinceLaunch: 8, sinceClick: 5), "Stays with the user from then on")
    }

    func testEndsInTime() {
        var hush = Hush()
        XCTAssertFalse(hush.shouldHide(sinceLaunch: Hush.patience + 0.1, sinceClick: 60))
    }

    func testDoesNotFightForever() {
        var hush = Hush()
        XCTAssertEqual((0..<50).filter { _ in hush.shouldHide(sinceLaunch: 1, sinceClick: 60) }.count, Hush.maxHides)
    }
}

private final class FakeStore: SettingsStore {
    var values: [String: Any]
    /// A key that cannot be written.
    var broken: String?
    init(_ values: [String: Any] = [:]) { self.values = values }
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { if key != broken { values[key] = value } }
    func removeObject(forKey key: String) { values[key] = nil }
}

private final class FakeItem: LoginItem {
    var state: LoginItemState
    /// What macOS makes of `turnOn`, and whether it reports an error.
    var answer = LoginItemState.on, fails = false, calls = 0
    init(_ state: LoginItemState) { self.state = state }
    func turnOn() throws { calls += 1; state = answer; if fails { throw ShutupError("No") } }
    func turnOff() throws { calls += 1; if fails { throw ShutupError("No") }; state = .off }
}

final class AutoLaunchTests: XCTestCase {
    func testTurnsOnOnlyAtTheVeryFirstStart() {
        let store = FakeStore(), item = FakeItem(.off)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup"))
        XCTAssertEqual(item.state, .on)
        // Turned off by the user, in Shutup or in System Settings. A restart or an update leaves it so.
        for state in [LoginItemState.off, .needsApproval] {
            item.state = state
            XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup"))
            XCTAssertEqual(item.state, state)
        }
        XCTAssertEqual(item.calls, 1)
    }

    func testTurnsOnAndOff() {
        let item = FakeItem(.off)
        XCTAssertNil(AutoLaunch.set(true, item, app: "Shutup"))
        XCTAssertEqual(item.state, .on)
        XCTAssertNil(AutoLaunch.set(true, item, app: "Shutup"))
        XCTAssertNil(AutoLaunch.set(false, item, app: "Shutup"))
        XCTAssertEqual(item.state, .off)
        XCTAssertNil(AutoLaunch.set(false, item, app: "Shutup"))
        XCTAssertEqual(item.calls, 2)
    }

    func testSaysWhereToAllowIt() {
        for fails in [false, true] {
            let item = FakeItem(.needsApproval)
            item.answer = .needsApproval
            item.fails = fails
            XCTAssertEqual(AutoLaunch.set(true, item, app: "Shutup"), "Allow Shutup in System Settings → General → Login Items.")
        }
    }

    func testSaysWhenMacOSRefuses() {
        let off = FakeItem(.off), on = FakeItem(.on)
        off.answer = .off
        on.fails = true
        XCTAssertEqual(AutoLaunch.set(true, off, app: "Shutup"), "Could not change Auto-launch.")
        off.fails = true
        XCTAssertEqual(AutoLaunch.set(true, off, app: "Shutup"), "Could not change Auto-launch.")
        XCTAssertEqual(AutoLaunch.set(false, on, app: "Shutup"), "Could not change Auto-launch.")
    }
}

final class SignatureTests: XCTestCase {
    func testChecksEverything() {
        let text = Signature.requirement(identifier: "com.example.app", team: "ABCDE12345")
        var requirement: SecRequirement?
        XCTAssertEqual(SecRequirementCreateWithString(text as CFString, [], &requirement), errSecSuccess)
        XCTAssertFalse(text.contains(" or "))
        for part in ["anchor apple generic", "identifier \"com.example.app\"", "subject.OU] = \"ABCDE12345\"", "1.2.840.113635.100.6.2.6", "notarized"] {
            XCTAssertTrue(text.contains(part))
        }
    }

    func testAnotherAppFromAppleIsRefused() throws {
        var code: SecStaticCode?, requirement: SecRequirement?
        let app = URL(filePath: "/System/Applications/Calculator.app")
        XCTAssertEqual(SecStaticCodeCreateWithPath(app as CFURL, [], &code), errSecSuccess)
        for name in ["com.example.app", "com.apple.calculator"] {
            let text = Signature.requirement(identifier: name, team: "ABCDE12345")
            XCTAssertEqual(SecRequirementCreateWithString(text as CFString, [], &requirement), errSecSuccess)
            XCTAssertNotEqual(SecStaticCodeCheckValidity(try XCTUnwrap(code), [], requirement), errSecSuccess)
        }
    }
}

final class SearchTests: XCTestCase {
    private let apps = ["Google Chrome", "Telegram", "Warp", "Заметки", "Xcode"]
    private func find(_ text: String) -> [String] { Search.filter(apps, text) { $0 } }

    func testFindsByPartOfTheName() {
        XCTAssertEqual(find("chr"), ["Google Chrome"])
        XCTAssertEqual(find(" WARP "), ["Warp"])
        XCTAssertEqual(find(""), apps)
        XCTAssertEqual(find("photoshop"), [])
    }

    func testWordStartsComeFirst() {
        XCTAssertEqual(Search.filter(["Telegram", "Grammar", "Big Gram"], "gram") { $0 }, ["Grammar", "Big Gram", "Telegram"])
    }

    func testFindsInTheWrongLayout() {
        XCTAssertEqual(find("цфкз"), ["Warp"])
        XCTAssertEqual(find("pfvtn"), ["Заметки"])
    }
}

final class ReleaseTests: XCTestCase {
    private let pages = "https://github.com/a/b/releases"

    func testReadsTheVersionFromTheAddress() throws {
        XCTAssertEqual(try Release.latest(of: "a/b").absoluteString, pages + "/latest")
        let release = try Release(location: pages + "/tag/v0.2.10", repository: "a/b")
        XCTAssertEqual(release.version, Version("0.2.10"))
        XCTAssertEqual(release.zip.absoluteString, pages + "/download/v0.2.10/Shutup.zip")
    }

    func testRefusesAnyOtherAddress() {
        for location in [
            "https://github.com/x/b/releases/tag/v0.2.0", "https://github.com/a/x/releases/tag/v0.2.0", "https://github.com/a/bb/releases/tag/v0.2.0",
            "http://github.com/a/b/releases/tag/v0.2.0", "https://example.com/a/b/releases/tag/v0.2.0", "https://github.com.example.com/a/b/releases/tag/v0.2.0",
            "https://x@github.com/a/b/releases/tag/v0.2.0", "https://github.com:444/a/b/releases/tag/v0.2.0", "/a/b/releases/tag/v0.2.0", "", pages,
            pages + "/tag/v0.2.0/", pages + "/tag/v0.2.0/more", pages + "/tag/v0.2.0?x", pages + "/tag/v0.2.0#x", pages + "/tag/v0.2.0\n", pages + "/tag/../tag/v0.2.0",
            pages + "/tag/0.2.0", pages + "/tag/vv0.2.0", pages + "/tag/v", pages + "/tag/vlatest", pages + "/tag/v0.2", pages + "/tag/v0.2.0.1", pages + "/tag/v0.2.0-beta",
            pages + "/tag/v00.2.0", pages + "/tag/v+0.2.0", pages + "/tag/v0.-2.0", pages + "/tag/v0..0", pages + "/tag/v0.2.99999999999999999999",
        ] {
            XCTAssertThrowsError(try Release(location: location, repository: "a/b"), location)
        }
    }

    func testStopsReadingAnAnswerThatIsTooLong() async throws {
        let exact = AsyncStream<UInt8> { for byte in 1...3 { $0.yield(UInt8(byte)) }; $0.finish() }
        let data = try await Data(exact, limit: 3)
        XCTAssertEqual(data, Data([1, 2, 3]))

        // Without the limit, this would never end.
        let endless = AsyncStream<UInt8> { 0 }
        do {
            _ = try await Data(endless, limit: 3)
            XCTFail("It must stop")
        } catch is ShutupError {}
    }

    func testReadsTheVersionFromTheDiskEveryTime() throws {
        let app = FileManager.default.temporaryDirectory.appending(path: "ShutupTests-\(UUID().uuidString).app")
        defer { try? FileManager.default.removeItem(at: app) }
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        XCTAssertNil(Release.version(of: app))
        for version in ["0.2.0", "0.1.0"] {
            let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version], format: .xml, options: 0)
            try info.write(to: app.appending(path: "Contents/Info.plist"))
            XCTAssertEqual(Release.version(of: app), Version(version))
        }
    }
}

final class IdleTests: XCTestCase {
    func testAnUpdateWaitsForTheWindow() {
        XCTAssertTrue(Idle.mayRestart(isWindowOpen: false, untouched: 0, isAsking: false))
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: true, untouched: 299, isAsking: false))
        XCTAssertTrue(Idle.mayRestart(isWindowOpen: true, untouched: 300, isAsking: false))
    }

    func testAnUpdateNeverInterruptsAQuestion() {
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: false, untouched: 9999, isAsking: true))
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: true, untouched: 9999, isAsking: true))
    }
}

final class ReopenTests: XCTestCase {
    /// Runs the script with a stand-in for `open` that starts Shutup only at the given try, and returns the tries made.
    private func tries(startsAt start: Int) throws -> (count: Int, arguments: String, status: Int32) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ShutupTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let open = folder.appending(path: "open"), log = folder.appending(path: "log"), running = folder.appending(path: "running")
        try """
        #!/bin/sh
        echo "$@" >> '\(log.path)'
        [ "$(wc -l < '\(log.path)')" -lt \(start) ] || touch '\(running.path)'
        """.write(to: open, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: open.path)

        let ending = Process()
        ending.executableURL = URL(filePath: "/bin/sleep")
        ending.arguments = ["0.3"]
        try ending.run()
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", Reopen.script(open: "'\(open.path)'", isRunning: "test -e '\(running.path)'"),
                           "/My Apps/Shutup.app", String(ending.processIdentifier), "--quietly"]
        try shell.run()
        shell.waitUntilExit()
        XCTAssertFalse(ending.isRunning, "The old copy must be gone first")
        let lines = try String(contentsOf: log, encoding: .utf8).split(separator: "\n")
        return (lines.count, String(lines[0]), shell.terminationStatus)
    }

    func testOpensTheNewCopyOnceIfItStarts() throws {
        let result = try tries(startsAt: 1)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.arguments, "-g /My Apps/Shutup.app --args --quietly")
        XCTAssertEqual(result.status, 0)
    }

    func testTriesAgainIfMacOSStartedNothing() throws {
        let result = try tries(startsAt: 2)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.status, 0)
    }
}
