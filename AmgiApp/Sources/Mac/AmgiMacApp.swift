//
//  AmgiMacApp.swift
//  AmgiMac
//

import AnkiBackend
import AppCore
import Dependencies
import Foundation
import MacFeature
import SwiftUI
import Theme

/// The macOS app target holds only `@main` and the collection bootstrap.
/// Every screen lives in `MacFeature`.
@main
struct AmgiMacApp: App {
    private let startupError: String?

    // Bootstrap belongs in init, not .onAppear: a view's `.task` may resolve
    // @Dependency(\.ankiBackend) before .onAppear runs, and swift-dependencies
    // then caches the unimplemented test client (see WatchApp.swift).
    init() {
        var failure: String?
        do {
            try Self.setUpBackend()
        } catch {
            failure = error.localizedDescription
        }
        startupError = failure
    }

    var body: some Scene {
        WindowGroup("Amgi", id: "main") {
            Group {
                if let startupError {
                    ContentUnavailableView(
                        "Couldn't Open Collection",
                        systemImage: "exclamationmark.triangle",
                        description: Text(startupError)
                    )
                } else {
                    MacRootView()
                }
            }
            .frame(minWidth: 760, minHeight: 480)
            .themedRoot()
        }
        .commands {
            MacCommands()
        }
    }

    /// Same on-disk layout as the iOS app (`AccountStore.profileDirectory`),
    /// so profile scoping and the keychain identity line up across platforms.
    private static func setUpBackend() throws {
        try prepareDependencies {
            let backend = try AnkiBackend(preferredLangs: ["en"])
            let ankiDir = AccountStore.profileDirectory(for: AccountStore.shared.current.id)
            try FileManager.default.createDirectory(at: ankiDir, withIntermediateDirectories: true)
            let mediaPath = ankiDir.appendingPathComponent("media").path
            try FileManager.default.createDirectory(atPath: mediaPath, withIntermediateDirectories: true)
            try backend.openCollection(
                collectionPath: ankiDir.appendingPathComponent("collection.anki2").path,
                mediaFolderPath: mediaPath,
                mediaDbPath: ankiDir.appendingPathComponent("media.db").path
            )
            $0.ankiBackend = backend
        }
    }
}
