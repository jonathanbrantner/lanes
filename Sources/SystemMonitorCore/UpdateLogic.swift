import Foundation
import CryptoKit

/// Pure logic for the built-in updater: version compare, reading the GitHub releases JSON, hash and
/// signature checks, and when to check. No network and no file access except hashing, so it is all testable.

// MARK: - Versions

/// A version like "2.1.0" or "v2.1.0-beta.1". Missing parts count as 0.
public struct SemanticVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    public let numbers: [Int]
    public let prerelease: [String]

    public init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }   // build metadata is ignored
        var pre: [String] = []
        if let dash = s.firstIndex(of: "-") {
            pre = s[s.index(after: dash)...].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            s = String(s[..<dash])
            if pre.contains(where: \.isEmpty) { return nil }
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var nums: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(p) else { return nil }
            nums.append(n)
        }
        numbers = nums
        prerelease = pre
    }

    public var description: String {
        numbers.map(String.init).joined(separator: ".") + (prerelease.isEmpty ? "" : "-" + prerelease.joined(separator: "."))
    }

    public static func == (a: SemanticVersion, b: SemanticVersion) -> Bool { !(a < b) && !(b < a) }

    public static func < (a: SemanticVersion, b: SemanticVersion) -> Bool {
        let n = max(a.numbers.count, b.numbers.count)
        for i in 0..<n {
            let x = i < a.numbers.count ? a.numbers[i] : 0
            let y = i < b.numbers.count ? b.numbers[i] : 0
            if x != y { return x < y }
        }
        // Same numbers: a prerelease is older than the release itself.
        if a.prerelease.isEmpty != b.prerelease.isEmpty { return !a.prerelease.isEmpty }
        for (p, q) in zip(a.prerelease, b.prerelease) where p != q {
            if let pi = Int(p), let qi = Int(q) { return pi < qi }
            if Int(p) != nil { return true }    // numbers sort before words
            if Int(q) != nil { return false }
            return p < q
        }
        return a.prerelease.count < b.prerelease.count
    }
}

// MARK: - Release JSON

public struct ReleaseAsset: Equatable, Sendable {
    public let name: String
    public let url: URL
    public let size: Int
    /// GitHub's own "sha256:<hex>" digest for the asset, when the API reports it.
    public let digest: String?
}

public struct ReleaseInfo: Equatable, Sendable {
    public let version: SemanticVersion
    public let tag: String
    public let notesURL: URL
    public let zip: ReleaseAsset
    /// Asset holding the zip's SHA-256, when the release has one.
    public let hashAsset: ReleaseAsset?
    /// Hex SHA-256 taken from the API digest. Nil when only a separate hash file (or nothing) is published.
    public let expectedSHA256: String?
}

public enum UpdateLogic {
    public static let repoPath = "/jonathanbrantner/lanes/"
    public static let latestReleaseURL = URL(string: "https://api.github.com/repos/jonathanbrantner/lanes/releases/latest")!
    public static let userAgent = "Lanes-updater"
    /// A release zip bigger than this is refused (Lanes is about 1 MB).
    public static let maxZipBytes = 50_000_000

    /// Reads the GitHub "latest release" JSON. Nil for anything unexpected, a draft, a prerelease,
    /// a missing asset, or a link that does not point at this repository on github.com over HTTPS.
    public static func parseLatestRelease(_ data: Data) -> ReleaseInfo? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tag = obj["tag_name"] as? String,
              let version = SemanticVersion(tag), version.prerelease.isEmpty,
              (obj["draft"] as? Bool) != true, (obj["prerelease"] as? Bool) != true,
              let htmlString = obj["html_url"] as? String, let notes = URL(string: htmlString), isRepoURL(notes),
              let assets = obj["assets"] as? [[String: Any]]
        else { return nil }
        let parsed = assets.compactMap(asset)
        let zipName = "Lanes-\(version).zip"
        guard let zip = parsed.first(where: { $0.name == zipName }), zip.size > 0, zip.size <= maxZipBytes else { return nil }
        let hashAsset = parsed.first { $0.name == zipName + ".sha256" && $0.size > 0 && $0.size <= 4096 }
        return ReleaseInfo(version: version, tag: tag, notesURL: notes, zip: zip, hashAsset: hashAsset,
                           expectedSHA256: zip.digest.flatMap(hashFromDigest))
    }

    private static func asset(_ dict: [String: Any]) -> ReleaseAsset? {
        guard let name = dict["name"] as? String,
              let link = dict["browser_download_url"] as? String, let url = URL(string: link), isRepoURL(url),
              let size = dict["size"] as? Int
        else { return nil }
        return ReleaseAsset(name: name, url: url, size: size, digest: dict["digest"] as? String)
    }

    /// Only https://github.com/jonathanbrantner/lanes/... is trusted as a link target.
    public static func isRepoURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.port == nil && url.user == nil
            && url.path.hasPrefix(repoPath)
    }

    /// "sha256:abc..." -> "abc..." (64 lowercase hex), else nil.
    public static func hashFromDigest(_ digest: String) -> String? {
        guard digest.hasPrefix("sha256:") else { return nil }
        return normalizedHash(String(digest.dropFirst(7)))
    }

    /// Reads a `shasum -a 256` style file ("<hex>  Lanes-2.1.0.zip") or a bare hex string.
    public static func hashFromFile(_ text: String, expectedName: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "*" })
            guard let first = parts.first, let hash = normalizedHash(String(first)) else { continue }
            if parts.count == 1 || parts.last.map(String.init) == expectedName { return hash }
        }
        return nil
    }

    private static func normalizedHash(_ s: String) -> String? {
        let h = s.lowercased()
        return h.count == 64 && h.allSatisfy({ $0.isASCII && $0.isHexDigit }) ? h : nil
    }

    // MARK: Hash

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Hashes a file in 1 MB pieces.
    public static func sha256Hex(ofFile url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func hashMatches(_ actual: String, _ expected: String) -> Bool {
        normalizedHash(actual) != nil && normalizedHash(actual) == normalizedHash(expected)
    }

    // MARK: Signature

    /// What `codesign -dvv` says about an app.
    public struct SignatureInfo: Equatable, Sendable {
        public var identifier: String?
        public var teamID: String?
        public var adHoc: Bool
        public init(identifier: String?, teamID: String?, adHoc: Bool) {
            self.identifier = identifier; self.teamID = teamID; self.adHoc = adHoc
        }
    }

    /// Parses the text `codesign -dvv` prints (it goes to standard error).
    public static func parseSignature(_ output: String) -> SignatureInfo {
        var id: String?, team: String?, adHoc = false
        for line in output.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("Identifier=") { id = String(line.dropFirst("Identifier=".count)) }
            if line.hasPrefix("TeamIdentifier=") {
                let v = String(line.dropFirst("TeamIdentifier=".count))
                team = (v == "not set" || v.isEmpty) ? nil : v
            }
            if line.hasPrefix("Signature=adhoc") { adHoc = true }
        }
        return SignatureInfo(identifier: id, teamID: team, adHoc: adHoc)
    }

    public enum SignatureVerdict: Equatable, Sendable {
        case ok
        case wrongIdentifier
        case teamMismatch
    }

    /// The new app must have the same bundle identifier and the same Team ID as the running app.
    /// Two ad hoc builds (no Team ID on either) match, but that only proves the file is intact, not who made it.
    /// The caller must also run `codesign --verify --deep --strict` on the new app.
    public static func compareSignatures(running: SignatureInfo, candidate: SignatureInfo) -> SignatureVerdict {
        guard let a = running.identifier, let b = candidate.identifier, a == b else { return .wrongIdentifier }
        return running.teamID == candidate.teamID ? .ok : .teamMismatch
    }

    // MARK: Auto install

    /// Installing without a click: only if the user switched it on, only after a background check
    /// (someone who pressed "Check now" is looking at Lanes), and never while the panel is open.
    public static func shouldAutoInstall(enabled: Bool, manual: Bool, panelOpen: Bool) -> Bool {
        enabled && !manual && !panelOpen
    }

    // MARK: Schedule

    public static let checkInterval: TimeInterval = 24 * 3600

    /// Check at launch (no earlier check) and then about once a day, only if switched on, and never
    /// while the panel is open. A clock set back counts as "due" so a wrong date cannot block checks forever.
    public static func shouldCheck(now: Date, lastCheck: Date?, enabled: Bool, panelOpen: Bool) -> Bool {
        guard enabled, !panelOpen else { return false }
        guard let last = lastCheck else { return true }
        let age = now.timeIntervalSince(last)
        return age >= checkInterval || age < 0
    }

    public static func isNewer(_ latest: SemanticVersion, than current: SemanticVersion) -> Bool { latest > current }
}
