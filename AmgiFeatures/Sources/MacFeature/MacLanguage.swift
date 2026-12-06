//
//  MacLanguage.swift
//  MacFeature
//

import AnkiBackend
import AppKit
import Dependencies
import Foundation

/// The per-app language setting macOS itself uses (`AppleLanguages` in the
/// app's own defaults), so it agrees with System Settings ▸ General ▸
/// Language & Region ▸ Applications.
@MainActor
enum MacLanguage {
    private static let key = "AppleLanguages"

    /// The chosen language code, or nil to follow the system.
    static var override: String? {
        get {
            // Only the app's own domain: the global list is the system's.
            (UserDefaults.standard.persistentDomain(forName: bundleID)?[key] as? [String])?.first
        }
        set {
            if let newValue {
                UserDefaults.standard.set([newValue], forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }

    private static var bundleID: String { Bundle.main.bundleIdentifier ?? "" }

    /// Opens a new copy of the app, then quits this one. The collection is
    /// closed first: Anki locks it exclusively, so the new copy couldn't
    /// open it while this one holds it. The AI server's port is freed too.
    static func relaunch() {
        KankiMCPServer.shared.shutDown()
        @Dependency(\.ankiBackend) var backend
        try? backend.closeCollection()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            Task { @MainActor in NSApplication.shared.terminate(nil) }
        }
    }
}
