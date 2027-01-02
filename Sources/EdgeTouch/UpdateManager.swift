import Foundation
import AppKit
import CryptoKit

// MARK: - Semantic Versioning

public struct SemanticVersion: Comparable, Sendable, Equatable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int = 0) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ".")
        guard (1...3).contains(parts.count) else { return nil }
        guard let major = Int(parts[0]) else { return nil }
        let minor = parts.count >= 2 ? Int(parts[1]) : 0
        let patch = parts.count >= 3 ? Int(parts[2]) : 0
        guard let minor, let patch, major >= 0, minor >= 0, patch >= 0 else { return nil }
        self.init(major: major, minor: minor, patch: patch)
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    public static func isNewer(
        remoteVersion: String,
        remoteBuild: Int?,
        currentVersion: String,
        currentBuild: Int
    ) -> Bool {
        guard let remote = SemanticVersion(remoteVersion),
              let current = SemanticVersion(currentVersion) else {
            return false
        }
        if remote != current {
            return remote > current
        }
        if let remoteBuild {
            return remoteBuild > currentBuild
        }
        return false
    }
}

// MARK: - Update Manifest

public struct UpdateManifest: Codable, Equatable, Sendable {
    public let version: String
    public let build: Int?
    public let pubDate: String?
    public let minMacOSVersion: String?
    public let downloadURL: String
    public let sha256: String
    public let releaseNotes: String?

    public init(
        version: String,
        build: Int? = nil,
        pubDate: String? = nil,
        minMacOSVersion: String? = nil,
        downloadURL: String,
        sha256: String,
        releaseNotes: String? = nil
    ) {
        self.version = version
        self.build = build
        self.pubDate = pubDate
        self.minMacOSVersion = minMacOSVersion
        self.downloadURL = downloadURL
        self.sha256 = sha256
        self.releaseNotes = releaseNotes
    }

    public static func isAllowedFeedOrDownloadURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        if scheme == "https" {
            return true
        }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1") {
            return true
        }
        return false
    }

    public static func isValidSHA256(_ hex: String) -> Bool {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 64 else { return false }
        return trimmed.unicodeScalars.allSatisfy { scalar in
            (48...57).contains(scalar.value) ||   // 0-9
            (65...70).contains(scalar.value) ||   // A-F
            (97...102).contains(scalar.value)     // a-f
        }
    }

    public static func parseAppcastXML(_ data: Data) -> UpdateManifest? {
        let parserDelegate = AppcastXMLParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = parserDelegate
        parser.shouldProcessNamespaces = false
        guard parser.parse() else {
            return nil
        }
        return parserDelegate.bestManifest()
    }
}

// MARK: - Sparkle Appcast XML Parser

private final class AppcastXMLParserDelegate: NSObject, XMLParserDelegate {
    private struct ItemDraft {
        var shortVersionString: String?
        var version: String?
        var minimumSystemVersion: String?
        var pubDate: String?
        var descriptionHTML: String = ""
        var enclosureURL: String?
        var sha256: String?
    }

    private var insideItem = false
    private var currentElement = ""
    private var currentText = ""
    private var currentItem: ItemDraft?
    private var items: [ItemDraft] = []

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lowerName = elementName.lowercased()
        currentElement = lowerName
        currentText = ""

        if lowerName == "item" {
            insideItem = true
            currentItem = ItemDraft()
            return
        }

        guard insideItem, lowerName == "enclosure", var item = currentItem else { return }
        let loweredAttrs = Dictionary(uniqueKeysWithValues: attributeDict.map { ($0.key.lowercased(), $0.value) })

        if let url = loweredAttrs["url"], !url.isEmpty {
            item.enclosureURL = url
        }
        if let shortVer = loweredAttrs["sparkle:shortversionstring"] ?? loweredAttrs["shortversionstring"],
           !shortVer.isEmpty {
            item.shortVersionString = shortVer
        }
        if let ver = loweredAttrs["sparkle:version"] ?? loweredAttrs["version"], !ver.isEmpty {
            item.version = ver
        }
        if let hash = loweredAttrs["sparkle:sha256"] ?? loweredAttrs["sha256"], !hash.isEmpty {
            item.sha256 = hash
        }
        currentItem = item
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if insideItem {
            currentText.append(string)
        }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if insideItem, let text = String(data: CDATABlock, encoding: .utf8) {
            currentText.append(text)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lowerName = elementName.lowercased()
        defer {
            currentText = ""
            currentElement = ""
        }

        guard insideItem else { return }

        if lowerName == "item" {
            if let item = currentItem {
                items.append(item)
            }
            currentItem = nil
            insideItem = false
            return
        }

        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var item = currentItem else { return }

        switch lowerName {
        case "sparkle:shortversionstring", "shortversionstring":
            item.shortVersionString = trimmed
        case "sparkle:version", "version":
            item.version = trimmed
        case "sparkle:minimumsystemversion", "minimumsystemversion":
            item.minimumSystemVersion = trimmed
        case "sparkle:sha256", "sha256":
            item.sha256 = trimmed
        case "pubdate":
            item.pubDate = trimmed
        case "description":
            item.descriptionHTML = trimmed
        default:
            break
        }
        currentItem = item
    }

    func bestManifest() -> UpdateManifest? {
        let candidates: [UpdateManifest] = items.compactMap { item in
            guard let urlString = item.enclosureURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let url = URL(string: urlString),
                  UpdateManifest.isAllowedFeedOrDownloadURL(url) else {
                return nil
            }
            let versionString = (item.shortVersionString ?? item.version ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !versionString.isEmpty else { return nil }
            let buildNumber = item.version.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let rawHash = (item.sha256 ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !rawHash.isEmpty && !UpdateManifest.isValidSHA256(rawHash) {
                return nil
            }
            let notes = Self.stripHTML(item.descriptionHTML)
            return UpdateManifest(
                version: versionString,
                build: buildNumber,
                pubDate: item.pubDate,
                minMacOSVersion: item.minimumSystemVersion,
                downloadURL: urlString,
                sha256: rawHash,
                releaseNotes: notes.isEmpty ? nil : notes
            )
        }

        return candidates.max { lhs, rhs in
            let lVer = SemanticVersion(lhs.version) ?? SemanticVersion(major: 0, minor: 0, patch: 0)
            let rVer = SemanticVersion(rhs.version) ?? SemanticVersion(major: 0, minor: 0, patch: 0)
            if lVer != rVer {
                return lVer < rVer
            }
            return (lhs.build ?? 0) < (rhs.build ?? 0)
        }
    }

    private static func stripHTML(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        var text = html
            .replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "</li>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "</p>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "</h3>", with: "\n", options: .caseInsensitive)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        text = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        return text
    }
}

// MARK: - GitHub Releases Fallback DTO

private struct GitHubReleaseResponse: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let body: String?
    let publishedAt: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body
        case publishedAt = "published_at"
        case assets
    }
}

// MARK: - Update State

public enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(UpdateManifest)
    case downloading(manifest: UpdateManifest, progress: Double)
    case verifying(manifest: UpdateManifest)
    case installing(manifest: UpdateManifest)
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }
}

// MARK: - Streaming Download Delegate

private final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let onProgress: @Sendable (Double) -> Void
    private var continuation: CheckedContinuation<URL, Error>?
    private var destinationURL: URL

    init(destinationURL: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
    }

    func download(url: URL) async throws -> URL {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        return try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let task = session.downloadTask(with: url)
            task.resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0.0), 1.0)
        onProgress(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let err = NSError(
                domain: "com.alperengozutok.EdgeTouch.update",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
            )
            resume(with: .failure(err))
            return
        }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            resume(with: .success(destinationURL))
        } catch {
            resume(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            resume(with: .failure(error))
        }
    }

    private func resume(with result: Result<URL, Error>) {
        guard let cont = continuation else { return }
        continuation = nil
        cont.resume(with: result)
    }
}

// MARK: - Update Manager

@MainActor
public final class UpdateManager: ObservableObject {
    nonisolated public static let expectedBundleIdentifier = "com.alperengozutok.EdgeTouch"
    nonisolated private static let githubLatestReleaseAPIURL = URL(string: "https://api.github.com/repos/gozutokalperen/EdgeTouch/releases/latest")!
    public static let checkIntervalSeconds: TimeInterval = 6 * 60 * 60 // 6 hours

    @Published public private(set) var state: UpdateState = .idle
    @Published public private(set) var lastCheckedDate: Date?

    private let settings: AppSettings
    private var initialCheckWorkItem: DispatchWorkItem?
    private var periodicTimer: Timer?
    private var activeTask: Task<Void, Never>?

    public init(settings: AppSettings) {
        self.settings = settings
    }

    public func startScheduler() {
        reconfigureScheduler(triggerInitialCheck: true)
    }

    public func reconfigureScheduler(triggerInitialCheck: Bool = false) {
        stopScheduler()

        guard settings.autoCheckForUpdates else {
            return
        }

        let raw = settings.updateFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveURLString = raw.isEmpty ? AppSettings.defaultUpdateFeedURL : raw
        guard let feedURL = URL(string: effectiveURLString),
              UpdateManifest.isAllowedFeedOrDownloadURL(feedURL) else {
            return
        }

        if triggerInitialCheck {
            let item = DispatchWorkItem { [weak self] in
                Task { @MainActor in
                    self?.checkForUpdates(userInitiated: false)
                }
            }
            initialCheckWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: item)
        }

        periodicTimer = Timer.scheduledTimer(withTimeInterval: Self.checkIntervalSeconds, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForUpdates(userInitiated: false)
            }
        }
    }

    public func stopScheduler() {
        initialCheckWorkItem?.cancel()
        initialCheckWorkItem = nil
        periodicTimer?.invalidate()
        periodicTimer = nil
    }

    public func checkForUpdates(userInitiated: Bool) {
        guard !state.isBusy else { return }

        let raw = settings.updateFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveURLString = raw.isEmpty ? AppSettings.defaultUpdateFeedURL : raw

        guard let feedURL = URL(string: effectiveURLString), UpdateManifest.isAllowedFeedOrDownloadURL(feedURL) else {
            if userInitiated {
                state = .failed(L10n.string("settings.updates.error.insecure_url"))
            }
            return
        }

        state = .checking
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            await self.performCheck(feedURL: feedURL, userInitiated: userInitiated)
        }
    }

    public func downloadAndInstall(manifest: UpdateManifest) {
        guard !state.isBusy else { return }

        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else {
            state = .failed(L10n.string("settings.updates.error.not_bundled"))
            return
        }

        let parentDir = bundleURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            state = .failed(L10n.string("settings.updates.error.not_writable"))
            return
        }

        guard let downloadURL = URL(string: manifest.downloadURL),
              UpdateManifest.isAllowedFeedOrDownloadURL(downloadURL) else {
            state = .failed(L10n.string("settings.updates.error.insecure_url"))
            return
        }

        guard manifest.sha256.isEmpty || UpdateManifest.isValidSHA256(manifest.sha256) else {
            state = .failed(L10n.string("settings.updates.error.invalid_manifest"))
            return
        }

        state = .downloading(manifest: manifest, progress: 0.0)
        activeTask?.cancel()
        activeTask = Task { [weak self] in
            guard let self else { return }
            await self.performDownloadAndInstall(manifest: manifest, downloadURL: downloadURL, targetAppURL: bundleURL)
        }
    }

    // MARK: - Streaming SHA-256

    nonisolated public static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Private Async Pipeline

    private func performCheck(feedURL: URL, userInitiated: Bool) async {
        let isBuiltInFeed = (feedURL.absoluteString == AppSettings.builtInUpdateFeedURL)

        do {
            let manifest: UpdateManifest
            if let fetched = try await fetchManifestFromFeed(url: feedURL) {
                manifest = fetched
            } else if isBuiltInFeed, let githubManifest = try await fetchManifestFromGitHubAPI() {
                manifest = githubManifest
            } else {
                state = .failed(L10n.string("settings.updates.error.invalid_manifest"))
                return
            }

            guard let dlURL = URL(string: manifest.downloadURL),
                  UpdateManifest.isAllowedFeedOrDownloadURL(dlURL),
                  (manifest.sha256.isEmpty || UpdateManifest.isValidSHA256(manifest.sha256)) else {
                state = .failed(L10n.string("settings.updates.error.invalid_manifest"))
                return
            }

            if let minOS = manifest.minMacOSVersion, !isCurrentMacOSCompatible(with: minOS) {
                if userInitiated {
                    state = .failed(L10n.format("settings.updates.error.min_macos_format", minOS))
                } else {
                    state = .upToDate(checkedAt: Date())
                }
                return
            }

            let now = Date()
            lastCheckedDate = now

            let currentVersion = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
            let currentBuild = Int((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0") ?? 0

            if SemanticVersion.isNewer(
                remoteVersion: manifest.version,
                remoteBuild: manifest.build,
                currentVersion: currentVersion,
                currentBuild: currentBuild
            ) {
                state = .available(manifest)
                if settings.autoInstallUpdates {
                    downloadAndInstall(manifest: manifest)
                }
            } else {
                state = .upToDate(checkedAt: now)
            }
        } catch {
            if userInitiated {
                state = .failed(L10n.format("settings.updates.error.network_format", error.localizedDescription))
            } else {
                state = .idle
            }
        }
    }

    private func fetchManifestFromFeed(url: URL) async throws -> UpdateManifest? {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("EdgeTouch-Updater/1.0.2", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 404 && url.absoluteString == AppSettings.builtInUpdateFeedURL {
                return nil
            }
            if !(200...299).contains(http.statusCode) {
                throw NSError(
                    domain: "com.alperengozutok.EdgeTouch.update",
                    code: http.statusCode,
                    userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
                )
            }
        }

        if let jsonManifest = try? JSONDecoder().decode(UpdateManifest.self, from: data) {
            return jsonManifest
        }
        return UpdateManifest.parseAppcastXML(data)
    }

    private func fetchManifestFromGitHubAPI() async throws -> UpdateManifest? {
        var request = URLRequest(url: Self.githubLatestReleaseAPIURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("EdgeTouch-Updater/1.0.2", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(
                domain: "com.alperengozutok.EdgeTouch.update",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode)"]
            )
        }

        guard let release = try? JSONDecoder().decode(GitHubReleaseResponse.self, from: data) else {
            return nil
        }

        let versionString = release.tagName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
        guard SemanticVersion(versionString) != nil else { return nil }

        let chosenAsset =
            release.assets.first(where: { $0.name.lowercased().hasSuffix("-universal.zip") }) ??
            release.assets.first(where: { $0.name.lowercased().hasSuffix(".zip") }) ??
            release.assets.first(where: { $0.name.lowercased().hasSuffix(".dmg") })
        guard let asset = chosenAsset,
              let assetURL = URL(string: asset.browserDownloadURL),
              UpdateManifest.isAllowedFeedOrDownloadURL(assetURL) else {
            return nil
        }

        return UpdateManifest(
            version: versionString,
            build: nil,
            pubDate: release.publishedAt,
            minMacOSVersion: "13.0",
            downloadURL: asset.browserDownloadURL,
            sha256: "",
            releaseNotes: release.body
        )
    }

    private func performDownloadAndInstall(
        manifest: UpdateManifest,
        downloadURL: URL,
        targetAppURL: URL
    ) async {
        let fm = FileManager.default
        let isDMG = downloadURL.pathExtension.lowercased() == "dmg"
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("EdgeTouch-Update-\(UUID().uuidString)", isDirectory: true)
        let archiveURL = tempRoot.appendingPathComponent(isDMG ? "EdgeTouch-update.dmg" : "EdgeTouch-update.zip")
        let extractDir = tempRoot.appendingPathComponent("extracted", isDirectory: true)
        let mountDir = tempRoot.appendingPathComponent("mount", isDirectory: true)

        do {
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

            let delegate = UpdateDownloadDelegate(destinationURL: archiveURL) { [weak self] progress in
                Task { @MainActor in
                    guard let self else { return }
                    if case .downloading = self.state {
                        self.state = .downloading(manifest: manifest, progress: progress)
                    }
                }
            }
            _ = try await delegate.download(url: downloadURL)

            state = .verifying(manifest: manifest)

            let expectedHash = manifest.sha256.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !expectedHash.isEmpty {
                let actualHash = try await Task.detached(priority: .userInitiated) {
                    try Self.sha256Hex(of: archiveURL)
                }.value.lowercased()

                guard actualHash == expectedHash else {
                    try? fm.removeItem(at: tempRoot)
                    state = .failed(L10n.string("settings.updates.error.checksum_mismatch"))
                    return
                }
            }

            let extractedAppURL = try await Task.detached(priority: .userInitiated) { () -> URL in
                if isDMG {
                    try fm.createDirectory(at: mountDir, withIntermediateDirectories: true)
                    try Self.runProcess(
                        "/usr/bin/hdiutil",
                        ["attach", "-nobrowse", "-readonly", "-mountpoint", mountDir.path, archiveURL.path]
                    )
                    defer {
                        try? Self.runProcess("/usr/bin/hdiutil", ["detach", mountDir.path, "-force"])
                    }
                    let mountedApp = try Self.locateAppBundle(inside: mountDir)
                    let stagedApp = extractDir.appendingPathComponent(mountedApp.lastPathComponent, isDirectory: true)
                    try Self.runProcess("/usr/bin/ditto", ["--norsrc", mountedApp.path, stagedApp.path])
                    try Self.validateExtractedBundle(at: stagedApp)
                    return stagedApp
                } else {
                    try Self.runProcess("/usr/bin/ditto", ["-xk", archiveURL.path, extractDir.path])
                    let appURL = try Self.locateAppBundle(inside: extractDir)
                    try Self.validateExtractedBundle(at: appURL)
                    return appURL
                }
            }.value

            state = .installing(manifest: manifest)
            try launchSelfReplaceHelper(
                targetAppURL: targetAppURL,
                stagedAppURL: extractedAppURL,
                tempRootURL: tempRoot
            )

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                NSApp.terminate(nil)
            }
        } catch let error as UpdateInternalError {
            try? fm.removeItem(at: tempRoot)
            switch error {
            case .invalidBundle:
                state = .failed(L10n.string("settings.updates.error.invalid_bundle"))
            }
        } catch {
            try? fm.removeItem(at: tempRoot)
            state = .failed(L10n.format("settings.updates.error.network_format", error.localizedDescription))
        }
    }

    private enum UpdateInternalError: Error {
        case invalidBundle
    }

    nonisolated private static func runProcess(_ executablePath: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw UpdateInternalError.invalidBundle
        }
    }

    nonisolated private static func locateAppBundle(inside directory: URL) throws -> URL {
        let fm = FileManager.default
        let items = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        if let direct = items.first(where: { $0.pathExtension == "app" }) {
            return direct
        }
        if let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let url as URL in enumerator where url.pathExtension == "app" {
                return url
            }
        }
        throw UpdateInternalError.invalidBundle
    }

    nonisolated private static func validateExtractedBundle(at appURL: URL) throws {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: infoURL) as? [String: Any],
              let bundleID = dict["CFBundleIdentifier"] as? String,
              bundleID == expectedBundleIdentifier else {
            throw UpdateInternalError.invalidBundle
        }
        try runProcess("/usr/bin/codesign", ["--verify", "--deep", "--strict", appURL.path])
    }

    private func launchSelfReplaceHelper(
        targetAppURL: URL,
        stagedAppURL: URL,
        tempRootURL: URL
    ) throws {
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let script = """
        PID="$1"
        TARGET="$2"
        STAGED="$3"
        TEMPROOT="$4"
        BACKUP="${TARGET}.edgetouch-backup"

        i=0
        while kill -0 "$PID" 2>/dev/null && [ $i -lt 30 ]; do
            sleep 0.5
            i=$((i + 1))
        done

        rm -rf "$BACKUP"
        if mv "$TARGET" "$BACKUP"; then
            if mv "$STAGED" "$TARGET"; then
                rm -rf "$BACKUP"
            else
                mv "$BACKUP" "$TARGET"
            fi
        fi

        /usr/bin/open -n "$TARGET"
        rm -rf "$TEMPROOT"
        """

        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "edgetouch-updater", "\(currentPID)", targetAppURL.path, stagedAppURL.path, tempRootURL.path]
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        try helper.run()
    }

    private func isCurrentMacOSCompatible(with minVersionString: String) -> Bool {
        guard let required = SemanticVersion(minVersionString) else {
            return true
        }
        let current = ProcessInfo.processInfo.operatingSystemVersion
        let currentSemVer = SemanticVersion(major: current.majorVersion, minor: current.minorVersion, patch: current.patchVersion)
        return currentSemVer >= required
    }
}
