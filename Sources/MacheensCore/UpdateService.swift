import AppKit
import CryptoKit
import Foundation
import Observation

public struct AppVersion: Comparable, Sendable, Equatable, Hashable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let isPrerelease: Bool

    public init(major: Int, minor: Int, patch: Int, isPrerelease: Bool = false) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.isPrerelease = isPrerelease
    }

    public init?(string: String) {
        var cleaned = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        guard !cleaned.isEmpty else { return nil }

        let dashParts = cleaned.split(separator: "-", maxSplits: 1)
        let core = String(dashParts[0])
        let prerelease = dashParts.count > 1

        let comps = core.split(separator: ".").compactMap { Int($0) }
        guard !comps.isEmpty, comps.count <= 3 else { return nil }

        self.major = comps[0]
        self.minor = comps.count > 1 ? comps[1] : 0
        self.patch = comps.count > 2 ? comps[2] : 0
        self.isPrerelease = prerelease
    }

    public var description: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        // A prerelease (e.g. 0.1.0-local) sorts lower than the final 0.1.0 release
        if lhs.isPrerelease != rhs.isPrerelease {
            return lhs.isPrerelease && !rhs.isPrerelease
        }
        return false
    }
}

public struct ReleaseInfo: Sendable, Equatable {
    public let version: AppVersion
    public let tagName: String
    public let htmlURL: URL
    public let zipAssetURL: URL?
    public let zipAssetName: String?
    public let dmgAssetURL: URL?
    public let checksumsURL: URL?
    public let releaseNotes: String

    public init(
        version: AppVersion,
        tagName: String,
        htmlURL: URL,
        zipAssetURL: URL?,
        zipAssetName: String?,
        dmgAssetURL: URL?,
        checksumsURL: URL?,
        releaseNotes: String
    ) {
        self.version = version
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.zipAssetURL = zipAssetURL
        self.zipAssetName = zipAssetName
        self.dmgAssetURL = dmgAssetURL
        self.checksumsURL = checksumsURL
        self.releaseNotes = releaseNotes
    }
}

public enum UpdateParser {
    private struct GitHubReleasePayload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let html_url: String
        let body: String?
        let draft: Bool?
        let prerelease: Bool?
        let assets: [Asset]
    }

    public static func parseRelease(from data: Data) throws -> ReleaseInfo {
        let payload = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
        guard let version = AppVersion(string: payload.tag_name),
              let htmlURL = URL(string: payload.html_url) else {
            throw UpdateError.invalidReleaseMetadata
        }

        let zipAsset = payload.assets.first(where: { $0.name.hasSuffix("-macos.zip") || $0.name.hasSuffix(".zip") })
        let dmgAsset = payload.assets.first(where: { $0.name.hasSuffix(".dmg") })
        let checksumAsset = payload.assets.first(where: { $0.name == "SHA256SUMS.txt" })

        return ReleaseInfo(
            version: version,
            tagName: payload.tag_name,
            htmlURL: htmlURL,
            zipAssetURL: zipAsset.flatMap { URL(string: $0.browser_download_url) },
            zipAssetName: zipAsset?.name,
            dmgAssetURL: dmgAsset.flatMap { URL(string: $0.browser_download_url) },
            checksumsURL: checksumAsset.flatMap { URL(string: $0.browser_download_url) },
            releaseNotes: payload.body ?? ""
        )
    }

    public static func parseExpectedSHA256(from checksumsText: String, forFileName fileName: String) -> String? {
        for rawLine in checksumsText.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 2 else { continue }
            let hash = String(parts[0]).lowercased()
            let name = String(parts[1]).trimmingCharacters(in: CharacterSet(charactersIn: "*"))
            if name == fileName || name.hasSuffix("/\(fileName)") {
                return hash
            }
        }
        return nil
    }
}

public enum UpdateError: Error, LocalizedError, Equatable {
    case invalidReleaseMetadata
    case missingDownloadAsset
    case checksumMismatch
    case extractionFailed
    case signatureInvalid
    case installFailed(String)
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidReleaseMetadata: return "invalid release metadata"
        case .missingDownloadAsset: return "release archive missing"
        case .checksumMismatch: return "download checksum mismatch"
        case .extractionFailed: return "failed to extract update"
        case .signatureInvalid: return "update signature verification failed"
        case .installFailed(let msg): return msg
        case .networkError(let msg): return msg
        }
    }
}

public enum UpdateStatus: Equatable, Sendable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(ReleaseInfo)
    case downloading(ReleaseInfo)
    case verifying(ReleaseInfo)
    case installing(ReleaseInfo)
    case failed(String)

    public var availableRelease: ReleaseInfo? {
        switch self {
        case .available(let info), .downloading(let info), .verifying(let info), .installing(let info):
            return info
        default:
            return nil
        }
    }

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }
}

public protocol ReleaseFetcher: Sendable {
    func fetchLatestRelease() async throws -> ReleaseInfo
    func downloadFile(from url: URL) async throws -> URL
    func fetchText(from url: URL) async throws -> String
}

public final class GitHubReleaseFetcher: ReleaseFetcher, @unchecked Sendable {
    public let repository: String
    private let userAgent: String

    public init(repository: String = "sudhanshug16/macheens", appVersion: String = "0.1.0") {
        self.repository = repository
        self.userAgent = "macheens/\(appVersion)"
    }

    public func fetchLatestRelease() async throws -> ReleaseInfo {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            throw UpdateError.invalidReleaseMetadata
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw UpdateError.networkError(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw UpdateError.networkError("GitHub API HTTP \(http.statusCode)")
        }
        return try UpdateParser.parseRelease(from: data)
    }

    public func downloadFile(from url: URL) async throws -> URL {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (tempURL, response) = try await URLSession.shared.download(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw UpdateError.networkError("Download failed (HTTP \(http.statusCode))")
            }
            // Move out of URLSession's ephemeral location before returning
            let stagingURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("macheens-dl-\(UUID().uuidString)-\(url.lastPathComponent)")
            try? FileManager.default.removeItem(at: stagingURL)
            try FileManager.default.moveItem(at: tempURL, to: stagingURL)
            return stagingURL
        } catch let err as UpdateError {
            throw err
        } catch {
            throw UpdateError.networkError(error.localizedDescription)
        }
    }

    public func fetchText(from url: URL) async throws -> String {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw UpdateError.networkError("Checksum fetch failed (HTTP \(http.statusCode))")
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

@MainActor
@Observable
public final class UpdateService {
    public private(set) var status: UpdateStatus = .idle
    public var dismissedTag: String?
    public let currentVersionString: String
    public let currentVersion: AppVersion?

    private let fetcher: any ReleaseFetcher
    private let bundleURL: URL
    private let expectedBundleID: String
    private var periodicTask: Task<Void, Never>?

    public init(
        currentVersionString: String? = nil,
        bundleURL: URL = Bundle.main.bundleURL,
        expectedBundleID: String = "com.sudhanshug16.macheens",
        fetcher: (any ReleaseFetcher)? = nil,
        autoCheckEnabled: Bool = true
    ) {
        let verStr = currentVersionString
            ?? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            ?? "0.0.0-dev"
        self.currentVersionString = verStr
        self.currentVersion = AppVersion(string: verStr)
        self.bundleURL = bundleURL
        self.expectedBundleID = expectedBundleID
        self.fetcher = fetcher ?? GitHubReleaseFetcher(appVersion: verStr)

        if autoCheckEnabled {
            startPeriodicChecks()
        }
    }

    public var isRunningFromWritableAppBundle: Bool {
        guard bundleURL.pathExtension == "app" else { return false }
        let parentDir = bundleURL.deletingLastPathComponent().path
        return FileManager.default.isWritableFile(atPath: parentDir)
    }

    public var bannerRelease: ReleaseInfo? {
        guard let release = status.availableRelease else { return nil }
        if dismissedTag == release.tagName && !status.isBusy {
            return nil
        }
        return release
    }

    public func startPeriodicChecks() {
        periodicTask?.cancel()
        periodicTask = Task { [weak self] in
            // Wait briefly after app launch so startup stays instant
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                guard let self else { return }
                await self.checkForUpdates(userInitiated: false)
                try? await Task.sleep(for: .seconds(4 * 3600))
            }
        }
    }

    public func stopPeriodicChecks() {
        periodicTask?.cancel()
        periodicTask = nil
    }

    public func dismissBanner() {
        if let tag = status.availableRelease?.tagName {
            dismissedTag = tag
        }
    }

    public func checkForUpdates(userInitiated: Bool) async {
        guard !status.isBusy else { return }
        if userInitiated {
            status = .checking
        }

        do {
            let latest = try await fetcher.fetchLatestRelease()
            if let current = currentVersion, latest.version > current {
                if userInitiated {
                    dismissedTag = nil
                }
                status = .available(latest)
            } else if currentVersion == nil {
                status = .available(latest)
            } else {
                status = .upToDate(checkedAt: Date())
            }
        } catch {
            if userInitiated {
                status = .failed(error.localizedDescription)
            }
        }
    }

    public func installAvailableUpdate() async {
        guard let release = status.availableRelease else { return }

        // If running unbundled (e.g. `swift run`) or from a read-only DMG, open the download directly
        guard isRunningFromWritableAppBundle else {
            NSWorkspace.shared.open(release.dmgAssetURL ?? release.htmlURL)
            return
        }

        guard let zipURL = release.zipAssetURL else {
            NSWorkspace.shared.open(release.dmgAssetURL ?? release.htmlURL)
            return
        }

        status = .downloading(release)

        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("macheens-update-\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            let downloadedZip = try await fetcher.downloadFile(from: zipURL)

            status = .verifying(release)

            // Verify SHA-256 checksum if SHA256SUMS.txt is attached to the release
            if let checksumsURL = release.checksumsURL, let zipName = release.zipAssetName {
                let checksumsText = try await fetcher.fetchText(from: checksumsURL)
                if let expectedHash = UpdateParser.parseExpectedSHA256(from: checksumsText, forFileName: zipName) {
                    let actualHash = try Self.sha256Hex(of: downloadedZip)
                    guard actualHash == expectedHash else {
                        throw UpdateError.checksumMismatch
                    }
                }
            }

            // Extract .zip with ditto (preserves macOS signatures and resource forks)
            let extractDir = workDir.appendingPathComponent("extracted", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
            let dittoOK = try await Self.runTool(
                "/usr/bin/ditto",
                arguments: ["-x", "-k", downloadedZip.path, extractDir.path]
            )
            guard dittoOK else {
                throw UpdateError.extractionFailed
            }

            let extractedApp = extractDir.appendingPathComponent("macheens.app")
            guard FileManager.default.fileExists(atPath: extractedApp.path) else {
                throw UpdateError.extractionFailed
            }

            // Verify bundle identifier matches
            if let plistData = try? Data(contentsOf: extractedApp.appendingPathComponent("Contents/Info.plist")),
               let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
               let bundleID = plist["CFBundleIdentifier"] as? String,
               bundleID != expectedBundleID {
                throw UpdateError.signatureInvalid
            }

            // Verify code signature before replacing the running app
            let codesignOK = try await Self.runTool(
                "/usr/bin/codesign",
                arguments: ["--verify", "--deep", "--strict", extractedApp.path]
            )
            guard codesignOK else {
                throw UpdateError.signatureInvalid
            }

            status = .installing(release)

            try launchSwapHelperAndQuit(
                newAppURL: extractedApp,
                targetAppURL: bundleURL,
                cleanupPaths: [workDir.path, downloadedZip.path]
            )
        } catch {
            try? FileManager.default.removeItem(at: workDir)
            status = .failed(error.localizedDescription)
        }
    }

    public static func sha256Hex(of fileURL: URL) throws -> String {
        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func launchSwapHelperAndQuit(
        newAppURL: URL,
        targetAppURL: URL,
        cleanupPaths: [String]
    ) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let backupPath = targetAppURL.path + ".backup-\(pid)"

        let script = """
        #!/bin/sh
        PID="$1"
        NEW_APP="$2"
        TARGET_APP="$3"
        BACKUP_APP="$4"

        # Wait for current macheens process to exit (up to 15s)
        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 75 ]; do
          sleep 0.2
          i=$((i + 1))
        done

        rm -rf "$BACKUP_APP"
        if mv "$TARGET_APP" "$BACKUP_APP"; then
          if mv "$NEW_APP" "$TARGET_APP"; then
            rm -rf "$BACKUP_APP"
            /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
            /usr/bin/open -n "$TARGET_APP"
          else
            mv "$BACKUP_APP" "$TARGET_APP" 2>/dev/null || true
          fi
        fi

        shift 4
        for p in "$@"; do
          rm -rf "$p" 2>/dev/null || true
        done
        """

        let helperURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("macheens-swap-\(UUID().uuidString).sh")
        try script.write(to: helperURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helperURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [helperURL.path, "\(pid)", newAppURL.path, targetAppURL.path, backupPath] + cleanupPaths + [helperURL.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()

        NSApplication.shared.terminate(nil)
    }

    private static func runTool(_ path: String, arguments: [String]) async throws -> Bool {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    process.waitUntilExit()
                    continuation.resume(returning: process.terminationStatus == 0)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
