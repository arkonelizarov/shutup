import XCTest
@testable import ShutupCore

/// Answers instead of the network.
private final class FakeGitHub: URLProtocol {
    struct Answer { var status = 200; var body = Data(); var breaks: URLError.Code? }
    nonisolated(unsafe) static var answer = Answer()

    static var session: URLSession {
        let settings = Download.settings
        settings.protocolClasses = [FakeGitHub.self]
        return URLSession(configuration: settings)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let answer = Self.answer
        if answer.breaks == nil || !answer.body.isEmpty {
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: answer.body)
        }
        if let code = answer.breaks { client?.urlProtocol(self, didFailWithError: URLError(code)) } else { client?.urlProtocolDidFinishLoading(self) }
    }
}

/// The same numbers again for the same seed, so that a failure can be repeated.
private struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// Changes, drops or repeats some bytes.
    mutating func damage(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        for _ in 0..<Int.random(in: 1...6, using: &self) where !bytes.isEmpty {
            let place = Int.random(in: bytes.indices, using: &self)
            switch Int.random(in: 0...3, using: &self) {
            case 0: bytes[place] = .random(in: 0...255, using: &self)
            case 1: bytes.removeSubrange(place..<min(bytes.count, place + .random(in: 1...9, using: &self)))
            case 2: bytes.insert(contentsOf: bytes[place..<min(bytes.count, place + 9)], at: place)
            default: bytes.removeSubrange(place...)
            }
        }
        return Data(bytes)
    }
}

final class UpdateTests: XCTestCase {
    private let files = FileManager.default
    private var folder = URL(filePath: "/")

    override func setUpWithError() throws {
        folder = files.temporaryDirectory.appending(path: "ShutupTests-\(UUID().uuidString)")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { Unpack.remove(folder) }

    /// A folder that looks like an app.
    @discardableResult
    private func makeApp(_ path: String, _ content: Data = Data("new".utf8)) throws -> URL {
        let app = folder.appending(path: path)
        try files.createDirectory(at: app, withIntermediateDirectories: true)
        try content.write(to: app.appending(path: "content"))
        return app
    }

    private func pack(_ app: URL, keepParent: Bool = true) throws -> Data {
        let zip = folder.appending(path: UUID().uuidString + ".zip"), ditto = Process()
        ditto.executableURL = URL(filePath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc"] + (keepParent ? ["--keepParent"] : []) + [app.path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        return try Data(contentsOf: zip)
    }

    private func release(size: Int) throws -> Release {
        try Release(json: Data(#"{"tag_name":"v9.0","assets":[{"name":"Shutup.zip","size":\#(size),"browser_download_url":"https://example.com/Shutup.zip"}]}"#.utf8))
    }

    private func content(_ app: URL) -> String? { try? String(contentsOf: app.appending(path: "content"), encoding: .utf8) }

    private func fails<T>(_ what: String, _ action: () async throws -> T) async {
        do {
            _ = try await action()
            XCTFail("\(what) must fail")
        } catch {}
    }

    // MARK: - Download

    func testDownloadsAndUnpacksTheApp() async throws {
        let zip = try pack(makeApp("source/Shutup.app"))
        FakeGitHub.answer = .init(body: zip)
        let app = try await Download.app(release(size: zip.count), session: FakeGitHub.session, to: folder.appending(path: "update"))
        XCTAssertEqual(content(app), "new")
    }

    func testRefusesABrokenDownload() async throws {
        let zip = try pack(makeApp("source/Shutup.app")), to = folder.appending(path: "update")
        let size = zip.count
        for (what, answer) in [
            ("No network", FakeGitHub.Answer(breaks: .notConnectedToInternet)),
            ("A lost connection", .init(body: zip.prefix(size / 2), breaks: .networkConnectionLost)),
            ("A page that is not there", .init(status: 404, body: zip)),
            ("Half a file", .init(body: zip.prefix(size / 2))),
            ("Too much", .init(body: zip + [0])),
            ("No zip", .init(body: Data(count: size))),
        ] {
            FakeGitHub.answer = answer
            await fails(what) { try await Download.app(self.release(size: size), session: FakeGitHub.session, to: to) }
        }
    }

    func testTakesOnlyTheAppAlone() throws {
        let alone = folder.appending(path: "alone"), more = folder.appending(path: "more"), link = folder.appending(path: "link"), file = folder.appending(path: "file")
        try makeApp("alone/Shutup.app")
        XCTAssertNoThrow(try Download.onlyApp(in: alone))
        try makeApp("more/Shutup.app")
        try makeApp("more/Other.app")
        XCTAssertThrowsError(try Download.onlyApp(in: more))
        for empty in [link, file] { try files.createDirectory(at: empty, withIntermediateDirectories: true) }
        XCTAssertThrowsError(try Download.onlyApp(in: link))
        try files.createSymbolicLink(at: link.appending(path: "Shutup.app"), withDestinationURL: alone.appending(path: "Shutup.app"))
        XCTAssertThrowsError(try Download.onlyApp(in: link))
        try Data().write(to: file.appending(path: "Shutup.app"))
        XCTAssertThrowsError(try Download.onlyApp(in: file))
    }

    // MARK: - Unpack

    private func unpack(_ zip: URL, _ name: String, maxSize: Int = 3_000_000, timeout: Duration = .seconds(60)) async -> Unpack.Failure? {
        do { try await Unpack.zip(zip, to: folder.appending(path: name), maxSize: maxSize, timeout: timeout) } catch { return error as? Unpack.Failure }
        return nil
    }

    func testUnpacksOnlyWithinItsLimits() async throws {
        let data = try pack(makeApp("Some.app", Data(count: 3_000_000))), zip = folder.appending(path: "Some.zip")
        // The archive itself is tiny: only its contents are large.
        XCTAssertLessThan(data.count, 100_000)
        try data.write(to: zip)
        var failure = await unpack(zip, "good")
        XCTAssertNil(failure)
        XCTAssertTrue(files.fileExists(atPath: folder.appending(path: "good/Some.app/content").path))
        failure = await unpack(zip, "large", maxSize: 2_999_999)
        XCTAssertEqual(failure, .tooLarge)
        try Data("no zip".utf8).write(to: zip)
        failure = await unpack(zip, "bad")
        XCTAssertEqual(failure, .damaged)
        // Nobody ever writes to this pipe, so reading it never ends by itself.
        let pipe = folder.appending(path: "Never.zip")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        failure = await unpack(pipe, "slow", timeout: .milliseconds(200))
        XCTAssertEqual(failure, .tooSlow)
    }

    func testRefusesAndRemovesALockedFolder() async throws {
        let inner = folder.appending(path: "inner"), locked = inner.appending(path: "locked"), zip = folder.appending(path: "locked.zip")
        try files.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data(count: 100_000).write(to: locked.appending(path: "large"))
        try files.setAttributes([.posixPermissions: 0o300], ofItemAtPath: locked.path)
        let pack = Process()
        pack.executableURL = URL(filePath: "/usr/bin/zip")
        pack.currentDirectoryURL = inner
        // Named one by one, because the folder cannot be listed.
        pack.arguments = ["-q", zip.path, "locked", "locked/large"]
        try pack.run()
        pack.waitUntilExit()
        // Nobody can see how large it is, so it must not pass as small.
        let failure = await unpack(zip, "out", maxSize: 1000), out = folder.appending(path: "out")
        XCTAssertEqual(failure, .damaged)
        XCTAssertTrue(files.fileExists(atPath: out.path))
        Unpack.remove(out)
        XCTAssertFalse(files.fileExists(atPath: out.path))
    }

    /// Waiting for a stopped unpacker once hung now and then, and no update came any more until Shutup was started again.
    func testNeverHangsAfterStopping() async {
        let pipe = folder.appending(path: "Never.zip"), folder = folder
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        // One thread stays free, so that the test can end even if all others hang.
        let count = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount - 1))
        let lanes = (0..<count).map { lane in
            let ended = expectation(description: "Lane \(lane)")
            Task.detached {
                for round in 0..<300 / count {
                    try? await Unpack.zip(pipe, to: folder.appending(path: "\(lane)-\(round)"), maxSize: 1000, timeout: .milliseconds(5))
                }
                ended.fulfill()
            }
            return ended
        }
        await fulfillment(of: lanes, timeout: 60)
    }

    /// A zip with one stored file whose name leads out of the folder.
    func testWritesNothingOutsideItsFolder() async throws {
        let name = Data("../outside".utf8), text = Data("x".utf8)
        func bytes(_ numbers: [(Int, Int)]) -> Data { Data(numbers.flatMap { value, count in (0..<count).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }) }
        let facts = [(10, 2), (0, 2), (0, 2), (0, 2), (0x21, 2), (0x8CDC_1683, 4), (1, 4), (1, 4), (name.count, 2), (0, 2)]
        let file = bytes([(0x0403_4B50, 4)] + facts) + name + text
        let list = bytes([(0x0201_4B50, 4), (20, 2)] + facts + [(0, 2), (0, 2), (0, 2), (0, 4), (0, 4)]) + name
        let end = bytes([(0x0605_4B50, 4), (0, 2), (0, 2), (1, 2), (1, 2), (list.count, 4), (file.count, 4), (0, 2)])
        let zip = folder.appending(path: "out.zip")
        try (file + list + end).write(to: zip)
        let failure = await unpack(zip, "inside")
        XCTAssertNil(failure)
        XCTAssertTrue(files.fileExists(atPath: folder.appending(path: "inside/outside").path), "The test zip must be a good one")
        XCTAssertFalse(files.fileExists(atPath: folder.appending(path: "outside").path))
    }

    // MARK: - Damaged data

    func testAnyAnswerFromGitHubIsReadOrRefused() {
        let seed = UInt64.random(in: 0 ... .max)
        var dice = Dice(state: seed)
        let good = Data(#"{"tag_name":"v0.2.0","assets":[{"name":"Shutup.zip","size":900000,"browser_download_url":"https://github.com/a/Shutup.zip"}]}"#.utf8)
        for _ in 0..<5000 {
            guard let release = try? Release(json: dice.damage(good)) else { continue }
            XCTAssertTrue((1...Release.maxSize).contains(release.size) && release.zip.scheme == "https" && (1...4).contains(release.version.parts.count), "Seed \(seed)")
        }
    }

    func testAnyArchiveIsUnpackedWithinLimitsOrRefused() async throws {
        let seed = UInt64.random(in: 0 ... .max)
        var dice = Dice(state: seed)
        let good = try pack(makeApp("Shutup.app", Data((0..<20_000).map { UInt8(truncatingIfNeeded: $0 &* $0) })))
        for round in 0..<40 {
            let zip = folder.appending(path: "damaged.zip"), to = folder.appending(path: "round-\(round)")
            try dice.damage(good).write(to: zip)
            let before = try files.contentsOfDirectory(atPath: folder.path).count
            do {
                try await Unpack.zip(zip, to: to, maxSize: 1_000_000, timeout: .seconds(20))
            } catch {
                XCTAssertNotEqual(error as? Unpack.Failure, .tooSlow, "Seed \(seed)")
            }
            XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).count, before + 1, "Seed \(seed)")
        }
    }

    // MARK: - Install

    @MainActor
    func testInstallsOnceWhenNobodyIsDisturbed() async throws {
        var asked = 0, steps: [String] = []
        try await Install.whenAllowed(isEnabled: { true }, mayRestart: { asked += 1; return asked > 2 }, pause: .zero,
                                      verify: { steps.append("verify") }, install: { steps.append("install") })
        XCTAssertEqual(steps, ["verify", "install"])
    }

    @MainActor
    func testInstallsNothingOnceAutoUpdateIsOff() async throws {
        var isEnabled = true, asked = 0
        try await Install.whenAllowed(isEnabled: { isEnabled }, mayRestart: { asked += 1; isEnabled = asked < 3; return false }, pause: .zero,
                                      verify: { XCTFail("Nothing to check") }, install: { XCTFail("Turned off while waiting") })
        isEnabled = true
        try await Install.whenAllowed(isEnabled: { isEnabled }, mayRestart: { true }, pause: .zero,
                                      verify: { isEnabled = false }, install: { XCTFail("Turned off during the check") })
    }

    @MainActor
    func testWaitsAgainIfTheWindowWasOpenedDuringTheCheck() async throws {
        var isOpen = false, checks = 0, installed = 0
        try await Install.whenAllowed(isEnabled: { true }, mayRestart: { defer { isOpen = false }; return !isOpen }, pause: .zero,
                                      verify: { checks += 1; isOpen = checks == 1 }, install: { installed += 1 })
        XCTAssertEqual(checks, 2)
        XCTAssertEqual(installed, 1)
    }

    @MainActor
    func testInstallsNothingThatChangedWhileWaiting() async {
        do {
            try await Install.whenAllowed(isEnabled: { true }, mayRestart: { true }, pause: .zero,
                                          verify: { throw ShutupError("Changed") }, install: { XCTFail("It was not checked") })
            XCTFail("It must fail")
        } catch {}
    }

    func testReplacesTheAppOrKeepsTheOldOne() throws {
        let installed = try makeApp("Applications/Shutup.app", Data("old".utf8)), new = try makeApp("update/Shutup.app")
        XCTAssertThrowsError(try Install.replace(installed, with: folder.appending(path: "nothing/Shutup.app")))
        XCTAssertEqual(content(installed), "old")

        let applications = installed.deletingLastPathComponent().path
        try files.setAttributes([.posixPermissions: 0o555], ofItemAtPath: applications)
        XCTAssertThrowsError(try Install.replace(installed, with: new))
        XCTAssertEqual(content(installed), "old")

        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: applications)
        try Install.replace(installed, with: new)
        XCTAssertEqual(content(installed), "new")
        XCTAssertEqual(try files.contentsOfDirectory(atPath: applications), ["Shutup.app"])
    }
}
