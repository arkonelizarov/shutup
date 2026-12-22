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

final class ChoiceTests: XCTestCase {
    private func choice(_ setting: FakeSetting, _ store: FakeStore) -> Choice { Choice(reopening: Reopening(setting: setting, store: store), store: store) }

    func testTurnsOnAndOff() {
        let setting = FakeSetting(), store = FakeStore(), choice = choice(setting, store)
        XCTAssertFalse(choice.isOn)
        XCTAssertEqual(choice.set(true), .done)
        XCTAssertTrue(choice.isOn)
        XCTAssertEqual(setting.value as? Bool, false)
        store.values["lastApps"] = ["a"]
        XCTAssertEqual(choice.settle(), .done)
        XCTAssertNotNil(store.values["lastApps"])
        XCTAssertEqual(choice.set(false), .done)
        XCTAssertFalse(choice.isOn)
        XCTAssertNil(setting.value)
        XCTAssertEqual(Array(store.values.keys), ["isOn"], "The list is gone, and so is the earlier setting")
    }

    /// The person had already told macOS to open nothing, or Shutup was removed with its settings while it was on.
    func testIsOffUntilThePersonTurnsItOnWhateverMacOSDoes() {
        let setting = FakeSetting(false), store = FakeStore(), choice = choice(setting, store)
        XCTAssertEqual(choice.settle(), .kept)
        XCTAssertFalse(choice.isOn)
        XCTAssertEqual(choice.set(true), .done)
        XCTAssertTrue(choice.isOn)
        store.values["lastApps"] = ["a"]
        XCTAssertEqual(choice.set(false), .kept)
        XCTAssertFalse(choice.isOn, "It can always be turned off")
        XCTAssertNil(store.values["lastApps"])
        XCTAssertEqual(setting.value as? Bool, false, "Not Shutup's to change")
    }

    /// Tried from the disk image first, then moved to Applications. Both copies share their settings.
    func testAnotherCopyPutsBackWhatTheFirstOneFound() {
        for before in [nil, true] as [Bool?] {
            let setting = FakeSetting(before), store = FakeStore()
            XCTAssertEqual(choice(setting, store).set(true), .done)
            let moved = choice(setting, store)
            XCTAssertEqual(moved.settle(), .done)
            XCTAssertTrue(moved.isOn)
            XCTAssertEqual(moved.set(false), .done)
            XCTAssertEqual(setting.value as? Bool, before)
        }
    }

    func testCanBeTurnedOffWithDamagedSettings() {
        for damaged in ["what", 5] as [Any] {
            let setting = FakeSetting(false), store = FakeStore(["isOn": true, "reopeningBefore": damaged, "lastApps": ["a"]]), choice = choice(setting, store)
            XCTAssertEqual(choice.settle(), .done)
            XCTAssertTrue(choice.isOn)
            XCTAssertEqual(choice.set(false), .kept)
            XCTAssertFalse(choice.isOn)
            XCTAssertNil(store.values["lastApps"])
        }
        let setting = FakeSetting(true), store = FakeStore(["isOn": "what", "reopeningBefore": "what"]), choice = choice(setting, store)
        XCTAssertFalse(choice.isOn)
        XCTAssertEqual(choice.set(true), .done)
        XCTAssertEqual(choice.set(false), .done)
        XCTAssertEqual(setting.value as? Bool, true, "A damaged note is replaced by a good one")
    }

    /// The app ended right after the choice was saved.
    func testFinishesAChangeAfterACrash() {
        let setting = FakeSetting(false), store = FakeStore(["isOn": false, "reopeningBefore": [true], "lastApps": ["a"]])
        XCTAssertEqual(choice(setting, store).settle(), .done)
        XCTAssertEqual(setting.value as? Bool, true)
        XCTAssertEqual(Array(store.values.keys), ["isOn"])

        let other = FakeSetting(), new = FakeStore(["isOn": true])
        XCTAssertEqual(choice(other, new).settle(), .done)
        XCTAssertEqual(other.value as? Bool, false)
    }

    func testStaysOffWhenMacOSRefusesToTurnOn() {
        let setting = FakeSetting(), store = FakeStore(), choice = choice(setting, store)
        setting.isLocked = true
        XCTAssertEqual(choice.set(true), .refused)
        XCTAssertFalse(choice.isOn)
        XCTAssertEqual(Array(store.values.keys), ["isOn"])
    }

    func testIsOffEvenIfMacOSDoesNotTakeTheSettingBack() {
        let setting = FakeSetting(), store = FakeStore(), choice = choice(setting, store)
        XCTAssertEqual(choice.set(true), .done)
        setting.isLocked = true
        XCTAssertEqual(choice.set(false), .refused)
        XCTAssertFalse(choice.isOn)
        setting.isLocked = false
        XCTAssertEqual(choice.settle(), .done, "Tried again later")
        XCTAssertNil(setting.value)
    }

    /// Someone has changed the setting since, and theirs stays.
    func testLeavesANewerSettingAlone() {
        let setting = FakeSetting(), store = FakeStore(), choice = choice(setting, store)
        XCTAssertEqual(choice.set(true), .done)
        setting.value = true
        XCTAssertEqual(choice.set(false), .done)
        XCTAssertEqual(setting.value as? Bool, true)
        XCTAssertNil(store.values["reopeningBefore"])
    }
}

final class NoticeTests: XCTestCase {
    func testAsksForAutoLaunchOnlyWhileItIsNeeded() {
        let store = FakeStore()
        XCTAssertEqual(Notice.next(isOn: true, autoLaunch: false, isPassing: false, store: store), Notice.needsLaunch)
        XCTAssertNil(Notice.next(isOn: true, autoLaunch: true, isPassing: false, store: store))
        XCTAssertNil(Notice.next(isOn: false, autoLaunch: false, isPassing: false, store: store))
    }
}

final class PlaceTests: XCTestCase {
    private func hdiutil(_ arguments: String...) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        guard finish(process) else { process.terminate(); return -1 }
        return process.terminationStatus
    }

    func testKnowsADiskImage() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ShutupTests-\(UUID().uuidString).noindex")
        let inside = folder.appending(path: "inside"), image = folder.appending(path: "Test.dmg"), mount = folder.appending(path: "mount")
        for one in [inside.appending(path: "Shutup"), mount] { try FileManager.default.createDirectory(at: one, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: folder) }
        XCTAssertFalse(Place.isPassing(inside.appending(path: "Shutup")))
        XCTAssertEqual(try hdiutil("create", "-srcfolder", inside.path, "-volname", "ShutupTest", image.path), 0)
        XCTAssertEqual(try hdiutil("attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path), 0)
        // Runs before the folder is removed.
        defer { XCTAssertEqual(try? hdiutil("detach", mount.path, "-force"), 0) }
        XCTAssertTrue(Place.isPassing(mount.appending(path: "Shutup")))
        XCTAssertFalse(Place.isPassing(URL(filePath: "/Applications")))
        XCTAssertFalse(Place.isPassing(URL(filePath: "/nowhere/Shutup.app")))
    }

    func testAsksToMoveBeforeAnythingElseButAProblem() {
        for isOn in [false, true] {
            for autoLaunch in [false, true] {
                XCTAssertEqual(Notice.next(isOn: isOn, autoLaunch: autoLaunch, isPassing: true, store: FakeStore()), Notice.move)
            }
        }
        let store = FakeStore([ChosenApp.untold: true])
        XCTAssertEqual(Notice.next(isOn: true, autoLaunch: true, isPassing: true, store: store), Notice.damagedExceptions)
    }
}

final class WindowPlaceTests: XCTestCase {
    private let size = CGSize(width: 290, height: 200)
    private let main = WindowPlace.Screen(frame: CGRect(x: 0, y: 0, width: 1500, height: 1000), visible: CGRect(x: 0, y: 80, width: 1500, height: 880))
    /// To the left of the main screen and lower.
    private let second = WindowPlace.Screen(frame: CGRect(x: -1000, y: -300, width: 1000, height: 800), visible: CGRect(x: -1000, y: -300, width: 1000, height: 770))

    private func frame(_ icon: CGRect?, height: Double = 200) -> CGRect? {
        WindowPlace.frame(CGSize(width: 290, height: height), under: icon, on: [main, second])
    }

    func testHangsUnderTheMiddleOfTheIcon() {
        XCTAssertEqual(frame(CGRect(x: 800, y: 965, width: 30, height: 30)), CGRect(x: 670, y: 759, width: 290, height: 200))
        XCTAssertEqual(frame(CGRect(x: -500, y: 472, width: 30, height: 26)), CGRect(x: -630, y: 266, width: 290, height: 200))
        // At the edges it moves inside.
        XCTAssertEqual(frame(CGRect(x: 1465, y: 965, width: 30, height: 30))?.maxX, 1492)
        XCTAssertEqual(frame(CGRect(x: 5, y: 965, width: 30, height: 30))?.minX, 8)
    }

    func testOpensInTheCornerOfTheMainScreenWithoutAnIcon() {
        let corner = CGRect(x: 1202, y: 754, width: 290, height: 200)
        XCTAssertEqual(frame(nil), corner)
        // Above the screen, beside it, and in the bottom corner, where macOS makes a new one.
        for hidden in [CGRect(x: 800, y: 1010, width: 30, height: 30), CGRect(x: 1600, y: 965, width: 30, height: 30), CGRect(x: 0, y: 0, width: 30, height: 24)] {
            XCTAssertNil(WindowPlace.screen(of: hidden, in: [main, second]))
            XCTAssertEqual(frame(hidden), corner)
        }
        XCTAssertNil(WindowPlace.frame(size, under: nil, on: []))
    }

    func testStaysInsideTheScreenAndKeepsItsTopEdge() {
        for icon in [nil, CGRect(x: 800, y: 965, width: 30, height: 30), CGRect(x: 1490, y: 970, width: 10, height: 24)] {
            for height in [100.0, 450, 860] {
                let place = frame(icon, height: height)
                XCTAssertTrue(main.visible.contains(place ?? .infinite))
                XCTAssertEqual(place?.maxY, frame(icon)?.maxY)
            }
        }
        XCTAssertEqual(frame(nil, height: 875)?.minY, 80, "Not under the Dock")
    }
}

final class AnnouncementsTests: XCTestCase {
    func testSaysEveryMessageOnce() {
        var announcements = Announcements()
        XCTAssertNil(announcements.next(nil))
        XCTAssertEqual(announcements.next("a"), "a")
        XCTAssertNil(announcements.next("a"))
        XCTAssertEqual(announcements.next("b"), "b")
        XCTAssertNil(announcements.next(nil))
        XCTAssertEqual(announcements.next("b"), "b", "It was gone, so it is new")
    }
}

final class SelectionTests: XCTestCase {
    func testMovesWithinTheList() {
        let ids = ["a", "b", "c"]
        for step in [1, -1] { XCTAssertEqual(Selection.move(nil, by: step, in: ids), "a") }
        XCTAssertEqual(Selection.move("a", by: 1, in: ids), "b")
        XCTAssertEqual(Selection.move("c", by: 1, in: ids), "c")
        XCTAssertEqual(Selection.move("b", by: -1, in: ids), "a")
        XCTAssertEqual(Selection.move("a", by: -1, in: ids), "a")
        XCTAssertEqual(Selection.move("gone", by: 1, in: ids), "a")
        XCTAssertNil(Selection.move("a", by: 1, in: []))
    }

    func testChoosesTheNextRowAfterDeleting() {
        XCTAssertEqual(Selection.afterDeleting("a", in: ["a", "b", "c"]), "b")
        XCTAssertEqual(Selection.afterDeleting("c", in: ["a", "b", "c"]), "b")
        XCTAssertNil(Selection.afterDeleting("a", in: ["a"]))
        XCTAssertNil(Selection.afterDeleting("x", in: ["a"]))
    }
}

final class CopyTests: XCTestCase {
    private func start(_ script: String) throws -> (process: Process, copy: Copy) {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script + "; echo ready; while :; do /bin/sleep 0.1; done"]
        process.standardOutput = output
        try process.run()
        addTeardownBlock { kill(process.processIdentifier, SIGKILL) }
        XCTAssertEqual(output.fileHandleForReading.readData(ofLength: 5), Data("ready".utf8))
        return (process, try XCTUnwrap(Copy(pid: process.processIdentifier)))
    }

    func testTheCopyStartedLastStays() {
        let first = Copy(pid: 900, started: 1), second = Copy(pid: 50, started: 2), third = Copy(pid: 60, started: 2)
        XCTAssertEqual(first.toQuit(among: []), [])
        XCTAssertEqual(first.toQuit(among: [first]), [], "macOS lists this copy too")
        XCTAssertEqual(second.toQuit(among: [first, second]), [first])
        XCTAssertNil(first.toQuit(among: [first, second]))
        // Whatever they see of each other, in any order, exactly one stays.
        let all = [first, second, third]
        for copies in [all, all.reversed(), [second, third, first]] {
            XCTAssertEqual(copies.filter { $0.toQuit(among: copies) != nil }, [third])
        }
        XCTAssertEqual(third.toQuit(among: all), [first, second])
    }

    func testReadsWhenAProcessWasStarted() throws {
        let first = try start(":").copy, second = try start(":").copy
        XCTAssertEqual(second.toQuit(among: [first, second]), [first])
        XCTAssertNil(first.toQuit(among: [first, second]))
        XCTAssertTrue(first.isRunning)
        XCTAssertFalse(Copy(pid: first.pid, started: first.started - 1).isRunning, "another process with the same number")
        XCTAssertNil(Copy(pid: 1), "not of this person")
    }

    func testAsksFirstAndForcesOnlyWhatStays() throws {
        let polite = try start(":").copy, stubborn = try start("trap '' TERM").copy
        var forced: [Copy] = []
        XCTAssertTrue(Copy.quit([polite, stubborn], patience: .milliseconds(500), ask: { kill($0.pid, SIGTERM) }, force: {
            forced.append($0)
            kill($0.pid, SIGKILL)
        }))
        XCTAssertEqual(forced, [stubborn])
        XCTAssertFalse(polite.isRunning || stubborn.isRunning)
        XCTAssertTrue(Copy.quit([], ask: { _ in XCTFail() }, force: { _ in XCTFail() }))
    }

    func testDoesNotWaitForever() throws {
        let copy = try start(":").copy, begin = ContinuousClock.now
        XCTAssertFalse(Copy.quit([copy], patience: .milliseconds(200), ask: { _ in }, force: { _ in }))
        XCTAssertLessThan(ContinuousClock.now - begin, .seconds(4))
    }
}

final class VersionTests: XCTestCase {
    func testKnowsWhichOneIsNewer() throws {
        func version(_ text: String) throws -> Version { try XCTUnwrap(Version(text)) }
        for (old, new) in [("0.1.0", "0.1.1"), ("0.9.0", "0.10.0"), ("0.9.9", "1.0.0"), ("1.0.0", "1.0.1"), ("1.9.9", "2.0.0"), ("1.0", "1.0.1")] {
            XCTAssertTrue(try version(old) < version(new), "\(old) \(new)")
            XCTAssertFalse(try version(new) < version(old), "\(new) \(old)")
            XCTAssertNotEqual(try version(old), try version(new))
        }
        XCTAssertEqual(try version("1.0.0"), try version("1.0"))
        XCTAssertFalse(try version("1.0.0") < version("1.0.0"))
        for damaged in ["", "v", "1..0", "1.0.0-beta", "one", "-1.0.0", "1.0.0.0.0", "1.0.99999999999999999999"] { XCTAssertNil(Version(damaged), damaged) }
    }
}

final class ChosenAppTests: XCTestCase {
    func testListSurvivesSaving() throws {
        let apps = [ChosenApp(id: "com.example.a", name: "A")]
        let store = FakeStore()
        ChosenApp.save(apps, to: store)
        XCTAssertEqual(ChosenApp.load(from: store), apps)
    }

    /// What Shutup 0.1.0 wrote.
    func testReadsTheListOfAnOlderVersion() {
        let saved = Data(#"[{"id":"com.apple.mail","name":"Mail"}]"#.utf8)
        XCTAssertEqual(ChosenApp.load(from: FakeStore(["exceptions": saved])), [ChosenApp(id: "com.apple.mail", name: "Mail")])
    }

    func testPutsADamagedListAsideAndSaysSoOnce() {
        let store = FakeStore()
        XCTAssertEqual(ChosenApp.load(from: store), [])
        XCTAssertNil(Notice.next(isOn: true, autoLaunch: true, isPassing: false, store: store))
        for (number, damaged) in [Data("shutup".utf8), 5].enumerated() {
            store.set(damaged, forKey: "exceptions")
            XCTAssertEqual(ChosenApp.load(from: store), [])
            XCTAssertEqual(ChosenApp.load(from: store), [], "Not put aside twice")
            ChosenApp.save([ChosenApp(id: "new", name: "New")], to: store)
            XCTAssertEqual(store.values["damagedExceptions\(number + 1)"] as? NSObject, damaged as? NSObject)
            XCTAssertEqual(Notice.next(isOn: true, autoLaunch: true, isPassing: false, store: store), Notice.damagedExceptions)
            XCTAssertNil(Notice.next(isOn: true, autoLaunch: true, isPassing: false, store: store))
        }
        XCTAssertEqual(store.values.count, 3)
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

    /// Turned off and on again after a shutdown that was cancelled.
    func testStartsAgainAfterACancelledShutdown() {
        let store = FakeStore()
        var last = LastApps(store: store)
        last.start(["a"])
        last.leave()
        last.forget()
        last.start(["b"])
        XCTAssertEqual(last.ids, ["b"])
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
    init(_ values: [String: Any] = [:]) { self.values = values }
    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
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
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: false))
        XCTAssertEqual(item.state, .on)
        // Turned off by the user, in Shutup or in System Settings. A restart or an update leaves it so.
        for state in [LoginItemState.off, .needsApproval] {
            item.state = state
            XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: false))
            XCTAssertEqual(item.state, state)
        }
        XCTAssertEqual(item.calls, 1)
    }

    func testAStartFromADiskImageIsNotTheFirst() {
        let store = FakeStore(), item = FakeItem(.off)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: true))
        XCTAssertEqual(item.calls, 0)
        XCTAssertTrue(store.values.isEmpty)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: false))
        XCTAssertEqual(item.state, .on)
    }

    func testAChoiceMadeInTheDiskImageHoldsAfterTheMove() {
        for (choices, expected) in [([false], LoginItemState.off), ([false, true], .on)] {
            let store = FakeStore(), item = FakeItem(.off)
            for on in choices { AutoLaunch.remember(on, in: store, isPassing: true) }
            XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: false))
            XCTAssertEqual(item.state, expected)
        }
        // In Applications nothing is turned on a second time, also not after it was turned off in System Settings.
        for on in [false, true] {
            let store = FakeStore(), item = FakeItem(.off)
            AutoLaunch.remember(on, in: store, isPassing: false)
            XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: false))
            XCTAssertEqual(item.calls, 0)
        }
    }

    func testTurnsOnAndOff() {
        let item = FakeItem(.off)
        XCTAssertNil(AutoLaunch.set(true, item, app: "Shutup"))
        XCTAssertEqual(item.state, .on)
        XCTAssertNil(AutoLaunch.set(true, item, app: "Shutup"))
        XCTAssertNil(AutoLaunch.set(false, item, app: "Shutup"))
        XCTAssertEqual(item.state, .off)
        XCTAssertNil(AutoLaunch.set(false, item, app: "Shutup"))
        XCTAssertEqual(item.calls, 4, "Turned on anew the second time")
    }

    /// Turned on in the disk image, so the login item may still lead there.
    func testMakesTheLoginItemAnewAfterTheMove() {
        let store = FakeStore(), item = FakeItem(.on)
        AutoLaunch.remember(true, in: store, isPassing: true)
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: false))
        XCTAssertEqual(item.state, .on)
        XCTAssertEqual(item.calls, 2, "Off and on again")
        // And only once.
        XCTAssertNil(AutoLaunch.firstStart(store, item, app: "Shutup", isPassing: false))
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
        let app = Self.app(), copy = Self.app()
        defer { for url in [app, copy] { try? FileManager.default.removeItem(at: url) } }
        XCTAssertNil(Release.version(of: app))
        XCTAssertNil(Release.build(of: app))
        for (version, number) in [("0.2.0", "5"), ("0.1.0", "3")] {
            try Self.write(version, number, to: app)
            XCTAssertEqual(Release.version(of: app), Version(version))
            XCTAssertEqual(Release.build(of: app)?.description, "\(version) (\(number))")
        }
        // The app on the disk now is 0.1.0 (3).
        func release(_ version: String) throws -> Release { try Release(location: pages + "/tag/v" + version, repository: "a/b") }
        XCTAssertTrue(try release("0.1.1").isNewer(than: app))
        XCTAssertFalse(try release("0.1.0").isNewer(than: app))
        XCTAssertFalse(try release("0.0.9").isNewer(than: app))
        let nothing = app.appending(path: "nothing")
        XCTAssertThrowsError(try release("0.1.1").isNewer(than: nothing))

        // A download replaces it only when it is the promised version and both numbers are larger.
        try Self.write("0.1.1", "4", to: copy)
        XCTAssertTrue(try release("0.1.1").mayReplace(app, with: copy))
        XCTAssertFalse(try release("0.1.2").mayReplace(app, with: copy))
        XCTAssertFalse(try release("0.1.1").mayReplace(nothing, with: copy))
        XCTAssertFalse(try release("0.1.1").mayReplace(app, with: nothing))
        for (version, number) in [("0.1.1", "3"), ("0.1.1", "2"), ("0.1.0", "4"), ("0.1.1", ""), ("0.1.1", "4a"), ("0.1.1", "+4")] {
            try Self.write(version, number, to: copy)
            XCTAssertFalse(try release(version).mayReplace(app, with: copy), "\(version) (\(number))")
        }
    }

    func testWritesTheBuildNumberInBrackets() {
        XCTAssertEqual(Build(version: "1.0.2", number: "12")?.description, "1.0.2 (12)")
        for number in ["", "0", "-1", "+1", "1.2", " 1", "١"] { XCTAssertNil(Build(version: "1.0.0", number: number), number) }
        XCTAssertNil(Build(version: "1.x", number: "4"))
        let installed = Build(version: "1.0.0", number: "4")!
        XCTAssertTrue(Build(version: "1.0.1", number: "5")!.isNewer(than: installed))
        XCTAssertFalse(Build(version: "1.0.1", number: "4")!.isNewer(than: installed))
        XCTAssertFalse(Build(version: "1.0.0", number: "5")!.isNewer(than: installed))
        XCTAssertFalse(Build(version: "0.9.0", number: "9")!.isNewer(than: installed))
        XCTAssertFalse(installed.isNewer(than: installed))
    }

    private static func app() -> URL { FileManager.default.temporaryDirectory.appending(path: "ShutupTests-\(UUID().uuidString).app") }

    private static func write(_ version: String, _ number: String, to app: URL) throws {
        try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
        let info = try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version, "CFBundleVersion": number],
                                                      format: .xml, options: 0)
        try info.write(to: app.appending(path: "Contents/Info.plist"))
    }
}

final class IdleTests: XCTestCase {
    func testAnUpdateWaitsForTheWindow() {
        XCTAssertTrue(Idle.mayRestart(isWindowOpen: false, untouched: 0, isAsking: false, isQuietStart: false))
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: true, untouched: 299, isAsking: false, isQuietStart: false))
        XCTAssertTrue(Idle.mayRestart(isWindowOpen: true, untouched: 300, isAsking: false, isQuietStart: false))
    }

    func testAnUpdateNeverInterruptsAQuietStart() {
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: false, untouched: 9999, isAsking: false, isQuietStart: true))
    }

    func testAnUpdateNeverInterruptsAQuestion() {
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: false, untouched: 9999, isAsking: true, isQuietStart: false))
        XCTAssertFalse(Idle.mayRestart(isWindowOpen: true, untouched: 9999, isAsking: true, isQuietStart: false))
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
        XCTAssertTrue(finish(shell))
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
