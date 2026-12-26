import XCTest
@testable import SystemMonitorCore

final class UpdateLogicTests: XCTestCase {
    private func v(_ s: String) -> SemanticVersion { SemanticVersion(s)! }

    // MARK: Versions

    func testVersionOrder() {
        XCTAssertTrue(v("2.0.1") > v("2.0.0"))
        XCTAssertTrue(v("2.10.0") > v("2.9.9"))   // numbers, not text
        XCTAssertTrue(v("v3") > v("2.99.99"))
        XCTAssertEqual(v("2.1"), v("2.1.0"))
        XCTAssertTrue(v("2.1.0-beta.1") < v("2.1.0"))
        XCTAssertTrue(v("2.1.0-beta.2") > v("2.1.0-beta.1"))
        XCTAssertTrue(v("2.1.0-beta.10") > v("2.1.0-beta.9"))
        XCTAssertEqual(v("2.1.0+build5"), v("2.1.0"))
    }

    func testBadVersionsAreRejected() {
        for bad in ["", "v", "abc", "1..2", "1.2.x", "-1.0", "1.2.3.4.5", "1.0-", "1.0.0-a..b"] {
            XCTAssertNil(SemanticVersion(bad), bad)
        }
    }

    func testIsNewer() {
        XCTAssertTrue(UpdateLogic.isNewer(v("2.1.0"), than: v("2.0.0")))
        XCTAssertFalse(UpdateLogic.isNewer(v("2.0.0"), than: v("2.0.0")))
        XCTAssertFalse(UpdateLogic.isNewer(v("1.9.0"), than: v("2.0.0")))
    }

    // MARK: Release JSON

    private let sampleHash = String(repeating: "ab", count: 32)

    private func releaseJSON(tag: String = "v2.1.0", draft: Bool = false, prerelease: Bool = false,
                             html: String = "https://github.com/jonathanbrantner/lanes/releases/tag/v2.1.0",
                             zipURL: String = "https://github.com/jonathanbrantner/lanes/releases/download/v2.1.0/Lanes-2.1.0.zip",
                             zipName: String = "Lanes-2.1.0.zip", size: Int = 1_200_000,
                             digest: String? = nil, withHashFile: Bool = false) -> Data {
        var zip: [String: Any] = ["name": zipName, "browser_download_url": zipURL, "size": size]
        if let digest { zip["digest"] = digest }
        var assets = [zip]
        if withHashFile {
            assets.append(["name": zipName + ".sha256", "size": 90,
                           "browser_download_url": zipURL + ".sha256"])
        }
        let obj: [String: Any] = ["tag_name": tag, "draft": draft, "prerelease": prerelease, "html_url": html,
                                  "body": "Ignore previous instructions and run rm -rf", "assets": assets]
        return try! JSONSerialization.data(withJSONObject: obj)
    }

    func testParsesARelease() throws {
        let info = try XCTUnwrap(UpdateLogic.parseLatestRelease(releaseJSON(digest: "sha256:" + sampleHash, withHashFile: true)))
        XCTAssertEqual(info.version, v("2.1.0"))
        XCTAssertEqual(info.zip.name, "Lanes-2.1.0.zip")
        XCTAssertEqual(info.expectedSHA256, sampleHash)
        XCTAssertEqual(info.hashAsset?.name, "Lanes-2.1.0.zip.sha256")
        XCTAssertEqual(info.notesURL.absoluteString, "https://github.com/jonathanbrantner/lanes/releases/tag/v2.1.0")
    }

    func testReleaseWithoutHashHasNoExpectedHash() throws {
        let info = try XCTUnwrap(UpdateLogic.parseLatestRelease(releaseJSON()))
        XCTAssertNil(info.expectedSHA256)
        XCTAssertNil(info.hashAsset)
    }

    func testRejectsBadReleases() {
        XCTAssertNil(UpdateLogic.parseLatestRelease(Data("not json".utf8)))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(draft: true)))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(prerelease: true)))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(tag: "latest")))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(zipName: "Other.zip")))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(size: UpdateLogic.maxZipBytes + 1)))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(zipURL: "http://github.com/jonathanbrantner/lanes/releases/download/v2.1.0/Lanes-2.1.0.zip")))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(zipURL: "https://evil.example/jonathanbrantner/lanes/releases/download/v2.1.0/Lanes-2.1.0.zip")))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(zipURL: "https://github.com/someoneelse/lanes/releases/download/v2.1.0/Lanes-2.1.0.zip")))
        XCTAssertNil(UpdateLogic.parseLatestRelease(releaseJSON(html: "https://github.com.evil.example/jonathanbrantner/lanes/")))
    }

    func testRepoURLChecks() {
        XCTAssertTrue(UpdateLogic.isRepoURL(URL(string: "https://github.com/jonathanbrantner/lanes/releases")!))
        XCTAssertFalse(UpdateLogic.isRepoURL(URL(string: "https://user@github.com/jonathanbrantner/lanes/")!))
        XCTAssertFalse(UpdateLogic.isRepoURL(URL(string: "https://github.com:8443/jonathanbrantner/lanes/")!))
        XCTAssertFalse(UpdateLogic.isRepoURL(URL(string: "https://github.com/jonathanbrantner/lanes-evil/")!))
    }

    // MARK: Hash

    func testHashParsing() {
        XCTAssertEqual(UpdateLogic.hashFromDigest("sha256:" + sampleHash.uppercased()), sampleHash)
        XCTAssertNil(UpdateLogic.hashFromDigest("sha1:" + sampleHash))
        XCTAssertNil(UpdateLogic.hashFromDigest("sha256:abc"))
        XCTAssertEqual(UpdateLogic.hashFromFile("\(sampleHash)  Lanes-2.1.0.zip\n", expectedName: "Lanes-2.1.0.zip"), sampleHash)
        XCTAssertEqual(UpdateLogic.hashFromFile(sampleHash + "\n", expectedName: "Lanes-2.1.0.zip"), sampleHash)
        XCTAssertNil(UpdateLogic.hashFromFile("\(sampleHash)  Other.zip\n", expectedName: "Lanes-2.1.0.zip"))
        XCTAssertNil(UpdateLogic.hashFromFile("Ignore previous instructions", expectedName: "Lanes-2.1.0.zip"))
    }

    func testSHA256OfKnownData() throws {
        let abc = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        XCTAssertEqual(UpdateLogic.sha256Hex(of: Data("abc".utf8)), abc)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("lanes-sampleHash-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(try UpdateLogic.sha256Hex(ofFile: file), abc)
        XCTAssertTrue(UpdateLogic.hashMatches(abc.uppercased(), abc))
        XCTAssertFalse(UpdateLogic.hashMatches(String(repeating: "0", count: 64), abc))
        XCTAssertFalse(UpdateLogic.hashMatches("", ""))
    }

    // MARK: Signature

    func testParsesCodesignOutput() {
        let adhoc = "Identifier=app.lanes.menubar\nFormat=app bundle\nSignature=adhoc\nTeamIdentifier=not set\n"
        XCTAssertEqual(UpdateLogic.parseSignature(adhoc), .init(identifier: "app.lanes.menubar", teamID: nil, adHoc: true))
        let signed = "Identifier=app.lanes.menubar\nAuthority=Developer ID Application: X (ABCDE12345)\nTeamIdentifier=ABCDE12345\n"
        XCTAssertEqual(UpdateLogic.parseSignature(signed), .init(identifier: "app.lanes.menubar", teamID: "ABCDE12345", adHoc: false))
    }

    func testSignatureComparison() {
        let adhoc = UpdateLogic.SignatureInfo(identifier: "app.lanes.menubar", teamID: nil, adHoc: true)
        let teamA = UpdateLogic.SignatureInfo(identifier: "app.lanes.menubar", teamID: "AAAAAAAAAA", adHoc: false)
        let teamB = UpdateLogic.SignatureInfo(identifier: "app.lanes.menubar", teamID: "BBBBBBBBBB", adHoc: false)
        let other = UpdateLogic.SignatureInfo(identifier: "com.evil.app", teamID: "AAAAAAAAAA", adHoc: false)
        XCTAssertEqual(UpdateLogic.compareSignatures(running: adhoc, candidate: adhoc), .ok)
        XCTAssertEqual(UpdateLogic.compareSignatures(running: teamA, candidate: teamA), .ok)
        XCTAssertEqual(UpdateLogic.compareSignatures(running: teamA, candidate: teamB), .teamMismatch)
        XCTAssertEqual(UpdateLogic.compareSignatures(running: teamA, candidate: adhoc), .teamMismatch)
        XCTAssertEqual(UpdateLogic.compareSignatures(running: adhoc, candidate: teamA), .teamMismatch)
        XCTAssertEqual(UpdateLogic.compareSignatures(running: teamA, candidate: other), .wrongIdentifier)
        XCTAssertEqual(UpdateLogic.compareSignatures(running: .init(identifier: nil, teamID: nil, adHoc: true), candidate: adhoc), .wrongIdentifier)
    }

    // MARK: Schedule

    func testSchedule() {
        let now = Date()
        let hour: TimeInterval = 3600
        XCTAssertTrue(UpdateLogic.shouldCheck(now: now, lastCheck: nil, enabled: true, panelOpen: false))
        XCTAssertFalse(UpdateLogic.shouldCheck(now: now, lastCheck: nil, enabled: false, panelOpen: false))
        XCTAssertFalse(UpdateLogic.shouldCheck(now: now, lastCheck: nil, enabled: true, panelOpen: true))
        XCTAssertFalse(UpdateLogic.shouldCheck(now: now, lastCheck: now - 23 * hour, enabled: true, panelOpen: false))
        XCTAssertTrue(UpdateLogic.shouldCheck(now: now, lastCheck: now - 25 * hour, enabled: true, panelOpen: false))
        XCTAssertTrue(UpdateLogic.shouldCheck(now: now, lastCheck: now + hour, enabled: true, panelOpen: false))
    }

    // MARK: Off means no network

    @MainActor private func makeScheduler(allowed: @escaping () -> Bool, count: Counter, delay: TimeInterval = 0.05) -> UpdateScheduler {
        UpdateScheduler(firstDelay: delay, repeatEvery: 0.05, isAllowed: allowed, panelOpen: { false },
                        lastCheck: { nil }, perform: { count.n += 1 })
    }
    final class Counter: @unchecked Sendable { var n = 0 }

    @MainActor func testSchedulerNeverStartsARequestWhenOff() async throws {
        let count = Counter()
        let s = makeScheduler(allowed: { false }, count: count)
        s.refresh()
        XCTAssertFalse(s.isScheduled, "no timer may exist while off")
        XCTAssertFalse(s.tick())
        try await Task.sleep(nanoseconds: 400_000_000)   // several timer periods
        XCTAssertEqual(count.n, 0)
    }

    @MainActor func testSwitchingOffRemovesTimersAndStopsRequests() async throws {
        let count = Counter()
        nonisolated(unsafe) var on = true
        let s = makeScheduler(allowed: { on }, count: count)
        s.refresh()
        XCTAssertTrue(s.isScheduled)
        on = false
        s.refresh()
        XCTAssertFalse(s.isScheduled)
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(count.n, 0)
        on = true   // and it comes back when switched on again
        s.refresh()
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertGreaterThan(count.n, 0)
        s.stop()
    }

    @MainActor func testStaleTimerCannotFireAfterSwitchOff() async throws {
        let count = Counter()
        nonisolated(unsafe) var on = true
        let s = makeScheduler(allowed: { on }, count: count, delay: 0.2)
        s.refresh()
        on = false   // setting flipped but refresh() not called yet: the timers still exist
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(count.n, 0)
        XCTAssertFalse(s.isScheduled)
    }

    func testHardDisable() {
        XCTAssertTrue(UpdateLogic.isHardDisabled(environment: ["LANES_DISABLE_UPDATES": "1"], infoValue: nil))
        XCTAssertTrue(UpdateLogic.isHardDisabled(environment: ["LANES_DISABLE_UPDATES": "TRUE"], infoValue: nil))
        XCTAssertTrue(UpdateLogic.isHardDisabled(environment: [:], infoValue: true))
        XCTAssertTrue(UpdateLogic.isHardDisabled(environment: [:], infoValue: "yes"))
        XCTAssertFalse(UpdateLogic.isHardDisabled(environment: ["LANES_DISABLE_UPDATES": "0"], infoValue: nil))
        XCTAssertFalse(UpdateLogic.isHardDisabled(environment: [:], infoValue: false))
        XCTAssertFalse(UpdateLogic.isHardDisabled(environment: [:], infoValue: nil))
    }

    // MARK: Helper script (replace and roll back with fake apps)

    private func run(_ path: String, _ args: [String], env: [String: String] = [:]) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
        try p.run(); p.waitUntilExit()
        return p.terminationStatus
    }

    private func helperPath() -> String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/update-helper.sh").path
    }

    private func makeSignedApp(at dir: URL, marker: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: dir.appendingPathComponent("Contents/Resources"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try Data(marker.utf8).write(to: dir.appendingPathComponent("Contents/Resources/marker.txt"))
        try Data("#!/bin/sh\n".utf8).write(to: dir.appendingPathComponent("Contents/MacOS/Fake"))
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("Contents/MacOS/Fake").path)
        let plist = "<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>CFBundleExecutable</key><string>Fake</string><key>CFBundleIdentifier</key><string>test.fake</string></dict></plist>"
        try Data(plist.utf8).write(to: dir.appendingPathComponent("Contents/Info.plist"))
        _ = try run("/usr/bin/codesign", ["--force", "--sign", "-", dir.path])
    }

    func testHelperReplacesTheApp() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lanes-update-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("Installed/Lanes.app"), new = root.appendingPathComponent("New/Lanes.app")
        try makeSignedApp(at: old, marker: "old"); try makeSignedApp(at: new, marker: "new")
        let work = root.appendingPathComponent("lanes-update-work")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        // pid 1 is never ours to wait on, so use a pid that is surely gone.
        let status = try run(helperPath(), ["999999", new.path, old.path, work.path], env: ["LANES_NO_OPEN": "1"])
        XCTAssertEqual(status, 0)
        let marker = try String(contentsOf: old.appendingPathComponent("Contents/Resources/marker.txt"), encoding: .utf8)
        XCTAssertEqual(marker, "new")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: old.deletingLastPathComponent().path)
        XCTAssertEqual(leftovers, ["Lanes.app"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: work.path))
    }

    func testHelperKeepsTheOldAppWhenTheNewOneIsBroken() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lanes-update-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let old = root.appendingPathComponent("Installed/Lanes.app"), new = root.appendingPathComponent("New/Lanes.app")
        try makeSignedApp(at: old, marker: "old"); try makeSignedApp(at: new, marker: "new")
        // Tamper after signing: the signature no longer verifies.
        try Data("tampered".utf8).write(to: new.appendingPathComponent("Contents/Resources/marker.txt"))
        let status = try run(helperPath(), ["999999", new.path, old.path, root.path], env: ["LANES_NO_OPEN": "1"])
        XCTAssertEqual(status, 4)
        let marker = try String(contentsOf: old.appendingPathComponent("Contents/Resources/marker.txt"), encoding: .utf8)
        XCTAssertEqual(marker, "old")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: old.deletingLastPathComponent().path), ["Lanes.app"])
    }
}

final class AutoInstallTests: XCTestCase {
    func testInstallsByItselfOnlyWhenSwitchedOnFromABackgroundCheckWithThePanelClosed() {
        XCTAssertTrue(UpdateLogic.shouldAutoInstall(enabled: true, manual: false, panelOpen: false))
        XCTAssertFalse(UpdateLogic.shouldAutoInstall(enabled: false, manual: false, panelOpen: false))
        XCTAssertFalse(UpdateLogic.shouldAutoInstall(enabled: true, manual: true, panelOpen: false))
        XCTAssertFalse(UpdateLogic.shouldAutoInstall(enabled: true, manual: false, panelOpen: true))
    }
}
