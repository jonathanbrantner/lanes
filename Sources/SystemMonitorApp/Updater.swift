import AppKit
import Combine
import SystemMonitorCore

/// Built-in updater. It asks the public GitHub Releases API for the latest release (no account, no token,
/// nothing identifying: a plain "Lanes-updater" User-Agent), and shows a quiet row when a newer version exists.
/// Installing downloads the release zip, checks its SHA-256 and code signature, then hands the swap to a small
/// helper script that waits for Lanes to quit, replaces the app and opens it again.
/// All decisions live in UpdateLogic (SystemMonitorCore) so they can be tested.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(ReleaseInfo)
        case installing(String)
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// Why the last install attempt stopped. The release stays available so the user can retry or open the notes.
    @Published private(set) var installError: String?

    private let lastCheckKey = "updateLastCheck"
    private var scheduler: UpdateScheduler?
    private var settings: Settings?
    private var panelOpen: () -> Bool = { false }
    private var checkTask: Task<Void, Never>?
    private var installTask: Task<PreparedUpdate, Error>?
    private var observer: AnyCancellable?

    /// The version of this running app, nil for a bare `swift run` build (nothing to compare then).
    private let current: SemanticVersion? = {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(SemanticVersion.init)
    }()
    var currentVersionText: String { current?.description ?? "development build" }

    /// True when this copy can never go online: LANES_DISABLE_UPDATES in the environment or LanesDisableUpdates in Info.plist.
    let hardDisabled = UpdateLogic.isHardDisabled(
        environment: ProcessInfo.processInfo.environment,
        infoValue: Bundle.main.object(forInfoDictionaryKey: "LanesDisableUpdates"))

    /// The one gate for every request. Off means no check, no download, no timer.
    var networkAllowed: Bool { !hardDisabled && (settings?.checkForUpdates ?? false) }

    /// Check shortly after launch, then look again every 6 hours; a check only happens when 24 hours have passed
    /// since the last good one, the setting is on and the panel is closed. Switching the setting off removes the
    /// timers and cancels a check or download that is running; switching it on schedules again.
    func start(settings: Settings, panelOpen: @escaping () -> Bool) {
        self.settings = settings
        self.panelOpen = panelOpen
        var firstCheck = 60.0
        #if DEBUG
        if ProcessInfo.processInfo.environment["LANES_UPDATE_FEED"] != nil { firstCheck = 3 }   // test feed: no wait
        #endif
        let key = lastCheckKey
        scheduler = UpdateScheduler(
            firstDelay: firstCheck,
            isAllowed: { [weak self] in self?.networkAllowed ?? false },
            panelOpen: panelOpen,
            lastCheck: { UserDefaults.standard.object(forKey: key) as? Date },
            perform: { [weak self] in self?.startCheck(manual: false) })
        settingChanged()
        // @Published announces before the value changes, so look again on the next turn of the run loop.
        observer = settings.$checkForUpdates.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.settingChanged() }
        }
    }

    private func settingChanged() {
        if networkAllowed {
            scheduler?.refresh()
        } else {
            scheduler?.stop()
            checkTask?.cancel(); checkTask = nil
            installTask?.cancel(); installTask = nil
            state = .idle
            installError = nil
        }
    }

    /// The "Check now" button and the timers both come through here, so a switch-off can cancel either.
    func startCheck(manual: Bool) {
        guard networkAllowed, checkTask == nil else { return }
        checkTask = Task { await check(manual: manual); checkTask = nil }
    }

    // MARK: Check

    /// `manual` (the "Check now" button) also reports "up to date" and failures; automatic checks stay silent.
    func check(manual: Bool) async {
        guard networkAllowed else { return }
        if case .installing = state { return }
        guard let current else { return }
        if manual { state = .checking }
        let fetched = try? await Net.data(UpdateLogic.latestReleaseURL)
        guard networkAllowed, !Task.isCancelled else {   // switched off while waiting: show nothing
            if case .checking = state { state = .idle }
            return
        }
        guard let data = fetched else {
            if manual { state = .failed("Could not check for updates.") }
            return
        }
        UserDefaults.standard.set(Date(), forKey: lastCheckKey)
        guard let info = UpdateLogic.parseLatestRelease(data) else {
            if manual { state = .failed("Could not read the latest release.") }
            return
        }
        if UpdateLogic.isNewer(info.version, than: current) {
            state = .available(info)
            #if DEBUG
            if ProcessInfo.processInfo.environment["LANES_UPDATE_AUTOINSTALL"] != nil { await install(); return }   // test only
            #endif
            if UpdateLogic.shouldAutoInstall(enabled: settings?.autoInstallUpdates ?? false, manual: manual, panelOpen: panelOpen()) {
                await install()
            }
        } else if manual {
            state = .upToDate
        } else if case .available = state {
            state = .idle
        }
    }

    // MARK: Install

    func install() async {
        guard networkAllowed, case .available(let info) = state, let current else { return }
        installError = nil
        state = .installing("Downloading")
        do {
            let task = Task.detached { try await Self.prepare(info: info, current: current) }
            installTask = task
            let helper = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            installTask = nil
            guard networkAllowed else { state = .idle; return }
            state = .installing("Restarting")
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [helper.script.path, String(ProcessInfo.processInfo.processIdentifier),
                           helper.newApp.path, Bundle.main.bundleURL.path, helper.work.path]
            p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LANES_UPDATE_LOG": Self.logPath]
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try p.run()
            NSApplication.shared.terminate(nil)
        } catch let e as UpdateError {
            installTask = nil
            state = networkAllowed ? .available(info) : .idle
            installError = networkAllowed ? e.message : nil
        } catch {
            installTask = nil
            state = networkAllowed ? .available(info) : .idle
            installError = networkAllowed ? "The update did not work. Nothing was changed." : nil
        }
    }

    nonisolated static var logPath: String { NSHomeDirectory() + "/Library/Logs/Lanes-update.log" }

    struct PreparedUpdate: Sendable { let script: URL; let newApp: URL; let work: URL }
    struct UpdateError: Error { let message: String }

    /// Download, verify and unpack. Runs off the main thread. Throws before anything is replaced.
    nonisolated private static func prepare(info: ReleaseInfo, current: SemanticVersion) async throws -> PreparedUpdate {
        let fm = FileManager.default
        let appURL = Bundle.main.bundleURL
        // Lanes can only replace itself from a normal, writable place (not a mounted disk image or a quarantined copy).
        let path = appURL.path
        guard path.hasSuffix(".app"), !path.contains("/AppTranslocation/"), !path.hasPrefix("/Volumes/"),
              fm.isWritableFile(atPath: appURL.deletingLastPathComponent().path),
              let script = Bundle.main.url(forResource: "update-helper", withExtension: "sh")
        else { throw UpdateError(message: "Lanes cannot replace itself from here. Move it to Applications, or use the release page.") }

        // The checksum must come from the release; without one nothing is installed.
        var expected = info.expectedSHA256
        if expected == nil, let hashAsset = info.hashAsset, let text = try? await Net.data(hashAsset.url) {
            expected = UpdateLogic.hashFromFile(String(decoding: text, as: UTF8.self), expectedName: info.zip.name)
        }
        guard let expected else {
            throw UpdateError(message: "This release has no checksum, so Lanes will not install it. Use the release page.")
        }

        let work = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("lanes-update-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var keep = false
        defer { if !keep { try? fm.removeItem(at: work) } }

        let zip = work.appendingPathComponent(info.zip.name)
        guard (try? await Net.download(info.zip.url, to: zip)) != nil,
              let size = (try? fm.attributesOfItem(atPath: zip.path)[.size]) as? Int, size > 0, size <= UpdateLogic.maxZipBytes
        else { throw UpdateError(message: "The download did not finish. Nothing was changed.") }
        guard let actual = try? UpdateLogic.sha256Hex(ofFile: zip), UpdateLogic.hashMatches(actual, expected) else {
            throw UpdateError(message: "The download does not match its checksum, so it was not installed.")
        }

        let out = work.appendingPathComponent("unpacked")
        try fm.createDirectory(at: out, withIntermediateDirectories: false)
        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]).status == 0,
              (try? fm.contentsOfDirectory(atPath: out.path)) == ["Lanes.app"]
        else { throw UpdateError(message: "The download could not be unpacked.") }
        let newApp = out.appendingPathComponent("Lanes.app")

        guard run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]).status == 0 else {
            throw UpdateError(message: "The new app's signature is not valid, so it was not installed.")
        }
        let mine = UpdateLogic.parseSignature(run("/usr/bin/codesign", ["-dvv", appURL.path]).output)
        let theirs = UpdateLogic.parseSignature(run("/usr/bin/codesign", ["-dvv", newApp.path]).output)
        switch UpdateLogic.compareSignatures(running: mine, candidate: theirs) {
        case .ok: break
        case .wrongIdentifier: throw UpdateError(message: "The new app is not Lanes, so it was not installed.")
        case .teamMismatch:
            throw UpdateError(message: "This copy was signed with a different certificate than the release. Rebuild from source or use the release page.")
        }
        // The app inside the zip must really be the version the release says, and newer than this one.
        guard let plist = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist")),
              let v = (plist["CFBundleShortVersionString"] as? String).flatMap(SemanticVersion.init),
              v == info.version, v > current
        else { throw UpdateError(message: "The downloaded app has the wrong version, so it was not installed.") }

        let helper = work.appendingPathComponent("update-helper.sh")
        try fm.copyItem(at: script, to: helper)   // a copy, because the running app is about to be replaced
        keep = true
        return PreparedUpdate(script: helper, newApp: newApp, work: work)
    }

    nonisolated private static func run(_ tool: String, _ args: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

/// Network access: no cookies, no cache, no credentials, a plain User-Agent. Failures just throw.
enum Net {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.urlCache = nil
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 20
        c.timeoutIntervalForResource = 120
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCredentialStorage = nil
        c.httpAdditionalHeaders = ["User-Agent": UpdateLogic.userAgent, "Accept": "application/vnd.github+json, application/octet-stream",
                                   "Accept-Language": "en"]   // fixed, so the Mac's language list is not sent
        return c.session()
    }()

    struct BadResponse: Error {}

    static func data(_ url: URL) async throws -> Data {
        try Task.checkCancellation()
        #if DEBUG
        if let fake = feedFile(url) { return try Data(contentsOf: fake) }
        #endif
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= 2_000_000 else { throw BadResponse() }
        return data
    }

    static func download(_ url: URL, to dest: URL) async throws {
        try Task.checkCancellation()
        #if DEBUG
        if let fake = feedFile(url) { try FileManager.default.copyItem(at: fake, to: dest); return }
        #endif
        let (tmp, response) = try await session.download(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw BadResponse() }
        try FileManager.default.moveItem(at: tmp, to: dest)
    }

    #if DEBUG
    /// Debug builds only: LANES_UPDATE_FEED=<folder> serves "latest" (the API call) and release files from a folder,
    /// so the update flow can be tried without publishing anything.
    private static func feedFile(_ url: URL) -> URL? {
        guard let dir = ProcessInfo.processInfo.environment["LANES_UPDATE_FEED"] else { return nil }
        let name = url == UpdateLogic.latestReleaseURL ? "latest.json" : url.lastPathComponent
        return URL(fileURLWithPath: dir).appendingPathComponent(name)
    }
    #endif
}

private extension URLSessionConfiguration {
    func session() -> URLSession { URLSession(configuration: self) }
}
