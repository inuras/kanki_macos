//
//  MacUpdater.swift
//  MacFeature
//

import AppKit
import Foundation
import Observation

/// Looks on GitHub for a newer Kanki release and offers its download.
///
/// It never installs anything: Kanki is sandboxed and not notarized, so it
/// can't replace itself. The user downloads the new `Kanki.dmg` and drags
/// the app into Applications, as for the first install.
@Observable @MainActor
final class MacUpdater {
    static let shared = MacUpdater()

    /// The repository whose releases are Kanki's, and the tag each one
    /// carries: `kanki-v0.4.0`. Tags without the prefix (Amgi's iOS
    /// releases, say) are never offered.
    static let repository = "inuras/kanki_macos"
    static let tagPrefix = "kanki-v"
    /// The file the website's Download button also points at.
    static let assetName = "Kanki.dmg"

    /// Automatic checks run at most this often.
    static let checkInterval: TimeInterval = 24 * 60 * 60

    struct Release: Identifiable, Equatable, Sendable {
        let version: String
        let notes: String
        let pageURL: URL
        let downloadURL: URL

        var id: String { version }
    }

    /// The answer to a check the user asked for. Automatic checks speak up
    /// only when there is something to download.
    enum Outcome: Identifiable, Equatable {
        case upToDate(version: String)
        case failed(message: String)

        var id: String {
            switch self {
            case .upToDate: "up-to-date"
            case .failed(let message): "failed-\(message)"
            }
        }
    }

    enum Activity: Equatable {
        case idle
        case checking
    }

    /// A newer release to offer. Presented as a sheet over the main window.
    var available: Release?
    var outcome: Outcome?
    private(set) var activity: Activity = .idle
    private(set) var lastCheck: Date?

    var checksAutomatically: Bool {
        didSet { defaults.set(checksAutomatically, forKey: Keys.automatic) }
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Keys {
        static let automatic = "updates.checkAutomatically"
        static let lastCheck = "updates.lastCheck"
        static let skippedVersion = "updates.skippedVersion"
    }

    private init() {
        let stored = UserDefaults.standard
        checksAutomatically = stored.object(forKey: Keys.automatic) as? Bool ?? true
        lastCheck = stored.object(forKey: Keys.lastCheck) as? Date
    }

    // MARK: Checking

    /// Runs for as long as the main window is open: checks now if a day has
    /// passed since the last check, then looks again every hour whether
    /// another day has gone by. People leave Kanki open for days.
    func runAutomaticChecks() async {
        while !Task.isCancelled {
            if checksAutomatically, isDue {
                await check(userInitiated: false)
            }
            do {
                try await Task.sleep(for: .seconds(60 * 60))
            } catch {
                return
            }
        }
    }

    /// Kanki ▸ Check for Updates…: always answers, and offers a version the
    /// user skipped before.
    func checkNow() async {
        await check(userInitiated: true)
    }

    private var isDue: Bool {
        guard let lastCheck else { return true }
        return Date.now.timeIntervalSince(lastCheck) >= Self.checkInterval
    }

    private func check(userInitiated: Bool) async {
        guard activity == .idle else { return }
        activity = .checking
        defer { activity = .idle }

        do {
            let latest = try await Self.fetchLatestRelease(userAgentVersion: currentVersion)
            lastCheck = .now
            defaults.set(lastCheck, forKey: Keys.lastCheck)

            if let latest, Self.isVersion(latest.version, newerThan: currentVersion) {
                let skipped = defaults.string(forKey: Keys.skippedVersion)
                if userInitiated || latest.version != skipped {
                    available = latest
                }
            } else if userInitiated {
                outcome = .upToDate(version: currentVersion)
            }
        } catch {
            if userInitiated {
                outcome = .failed(message: error.localizedDescription)
            }
        }
    }

    // MARK: Answers to the offer

    /// Opens the `.dmg` in the browser, which downloads it.
    func download(_ release: Release) {
        NSWorkspace.shared.open(release.downloadURL)
        available = nil
    }

    func openReleasePage(_ release: Release) {
        NSWorkspace.shared.open(release.pageURL)
    }

    /// Automatic checks stop offering this version; a newer one is offered again.
    func skip(_ release: Release) {
        defaults.set(release.version, forKey: Keys.skippedVersion)
        available = nil
    }

    func remindLater() {
        available = nil
    }

    // MARK: GitHub

    enum CheckError: LocalizedError {
        case badStatus(Int)

        var errorDescription: String? {
            switch self {
            case .badStatus(let code):
                String(localized: "GitHub answered with status \(code).")
            }
        }
    }

    private struct GitHubRelease: Decodable {
        let tagName: String
        let body: String?
        let htmlUrl: URL
        let assets: [Asset]

        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
        }
    }

    /// The newest published release, or nil when there is none yet or it
    /// isn't a Kanki release. GitHub's `latest` skips drafts and pre-releases.
    private static func fetchLatestRelease(userAgentVersion: String) async throws -> Release? {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            return nil
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Kanki/\(userAgentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw CheckError.badStatus(status) }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let release = try decoder.decode(GitHubRelease.self, from: data)

        guard release.tagName.hasPrefix(tagPrefix) else { return nil }
        let version = String(release.tagName.dropFirst(tagPrefix.count))
        let disk = release.assets.first { $0.name == assetName }
            ?? release.assets.first { $0.name.hasSuffix(".dmg") }

        return Release(
            version: version,
            notes: release.body ?? "",
            pageURL: release.htmlUrl,
            // No disk image attached: the release page still has the files.
            downloadURL: disk?.browserDownloadUrl ?? release.htmlUrl
        )
    }

    // MARK: Versions

    /// Compares dotted versions number by number, so 0.10.0 is newer than
    /// 0.9.2 and 1.0 equals 1.0.0. Anything after a number (`1.2.0-beta`)
    /// is ignored.
    nonisolated static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = components(of: candidate)
        let rhs = components(of: current)
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    private nonisolated static func components(of version: String) -> [Int] {
        version.split(separator: ".").map { part in
            Int(part.prefix(while: \.isNumber)) ?? 0
        }
    }
}
