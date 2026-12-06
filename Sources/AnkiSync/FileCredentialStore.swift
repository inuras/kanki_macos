//
//  FileCredentialStore.swift
//  AnkiSync
//

#if os(macOS)
import Foundation

/// Where `KeychainHelper` keeps sync credentials on macOS.
///
/// The Mac app is signed ad hoc during development, and an ad-hoc signature
/// changes on every build. Items in the login keychain are bound to the
/// signature that created them, so each rebuild made macOS throw a
/// "Kanki wants to use your confidential information" dialog at every
/// sign-in and sync, and a denied dialog surfaced as "Sign-in failed". The
/// data-protection keychain avoids that but needs a provisioned signing
/// identity the app doesn't have.
///
/// The credentials therefore live in a 0600 file inside the app's sandbox
/// container, which only this app and the user can read. The host key is a
/// revocable sync token, re-obtainable by signing in again.
enum FileCredentialStore {
    private static let lock = NSLock()

    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL.applicationSupportDirectory
        return base.appendingPathComponent("AnkiCollection", isDirectory: true)
            .appendingPathComponent("sync-credentials.plist")
    }

    static func load(account: String) -> String? {
        lock.withLock { readAll()[account] }
    }

    static func save(account: String, value: String) throws {
        try lock.withLock {
            var all = readAll()
            all[account] = value
            try writeAll(all)
        }
    }

    static func delete(account: String) {
        lock.withLock {
            var all = readAll()
            guard all.removeValue(forKey: account) != nil else { return }
            try? writeAll(all)
        }
    }

    private static func readAll() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? PropertyListDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return dict
    }

    private static func writeAll(_ all: [String: String]) throws {
        let url = fileURL
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        let data = try PropertyListEncoder().encode(all)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
#endif
