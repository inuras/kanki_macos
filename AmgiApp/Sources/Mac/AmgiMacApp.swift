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
        // The AI connection needs the open collection; it stays off unless
        // the user turned it on in Settings ▸ AI.
        if failure == nil { KankiMCPServer.shared.applySettings() }
    }

    var body: some Scene {
        WindowGroup("Kanki", id: "main") {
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

        Window("Statistics", id: MacWindowID.statistics) {
            if startupError == nil {
                MacStatsWindow()
                    .themedRoot()
            }
        }
        .defaultSize(width: 900, height: 680)

        Window("Browse", id: MacWindowID.browse) {
            if startupError == nil {
                MacBrowseWindow()
                    .themedRoot()
            }
        }
        .defaultSize(width: 1180, height: 720)

        Window("Add Cards", id: MacWindowID.addCards) {
            if startupError == nil {
                MacAddCardsWindow()
                    .themedRoot()
            }
        }
        .defaultSize(width: 620, height: 640)

        Settings {
            MacSettingsView()
                .themedRoot()
        }
    }

    /// Same on-disk layout as the iOS app (`AccountStore.profileDirectory`),
    /// so profile scoping and the keychain identity line up across platforms.
    private static func setUpBackend() throws {
        try prepareDependencies {
            // Anki's own texts (intervals, statistics, engine errors) follow
            // the language the interface is shown in, so the two never mix.
            let interface = Bundle.main.preferredLocalizations.first ?? "en"
            let backend = try AnkiBackend(preferredLangs: [interface, "en"])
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
