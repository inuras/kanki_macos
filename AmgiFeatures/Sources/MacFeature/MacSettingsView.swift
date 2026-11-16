//
//  MacSettingsView.swift
//  MacFeature
//

import AnkiBackend
import AnkiServices
import AnkiSync
import AppCore
import AppKit
import Dependencies
public import SwiftUI
import Theme

/// The app's Settings window (Kanki ▸ Settings…, ⌘,).
public struct MacSettingsView: View {
    public init() {}

    public var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Review", systemImage: "rectangle.on.rectangle") { ReviewSettings() }
            Tab("Sync", systemImage: "arrow.triangle.2.circlepath") { SyncSettings() }
            Tab("Collection", systemImage: "externaldrive") { CollectionSettings() }
        }
        .frame(width: 480)
        .scenePadding()
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Bindable private var theme = ThemeManager.shared
    private let themes = ThemeRegistry.shared.allThemes()

    var body: some View {
        Form {
            Picker("Appearance", selection: $theme.appearance) {
                Text("System").tag(Appearance.system)
                Text("Light").tag(Appearance.light)
                Text("Dark").tag(Appearance.dark)
            }
            .pickerStyle(.segmented)

            Picker("Theme", selection: $theme.themeID) {
                ForEach(themes, id: \.id) { palette in
                    Text(palette.displayName).tag(ThemeID(rawValue: palette.id))
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Review

private struct ReviewSettings: View {
    @AppStorage(MacPreferences.autoplayAudio, store: AppGroup.defaults) private var autoplayAudio = true
    @AppStorage(ReviewPreferences.Keys.showNextReviewTime, store: AppGroup.defaults) private var showIntervals = true

    var body: some View {
        Form {
            Section {
                Toggle("Play audio automatically", isOn: $autoplayAudio)
                Toggle("Show next review time above answer buttons", isOn: $showIntervals)
            } footer: {
                Text("Press R during review to replay a card's audio.")
                    .foregroundStyle(.secondary)
            }
            Section("Keyboard") {
                LabeledContent("Show answer", value: "Space or Return")
                LabeledContent("Again / Hard / Good / Easy", value: "1 / 2 / 3 / 4")
                LabeledContent("Replay audio", value: "R")
                LabeledContent("Undo", value: "Z or ⌘Z")
                LabeledContent("Back to decks", value: "Esc")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Sync

private struct SyncSettings: View {
    @State private var username = KeychainHelper.loadUsername()
    @State private var endpoint = KeychainHelper.loadEndpoint()
    @State private var isSignedIn = KeychainHelper.loadHostKey() != nil

    var body: some View {
        Form {
            if isSignedIn {
                LabeledContent("Account", value: username ?? "Signed in")
                LabeledContent("Server", value: serverName)
                Button("Sign Out", role: .destructive, action: signOut)
            } else {
                Text("Not signed in. Use Collection ▸ Sign In… in the main window.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refresh)
    }

    private var serverName: String {
        guard let endpoint, endpoint != SyncEndpoint.ankiWeb else { return "AnkiWeb" }
        return endpoint
    }

    private func refresh() {
        username = KeychainHelper.loadUsername()
        endpoint = KeychainHelper.loadEndpoint()
        isSignedIn = KeychainHelper.loadHostKey() != nil
    }

    /// Same cleanup as `MacAppModel.logOut()`; the main window re-reads the
    /// keychain before its next sync.
    private func signOut() {
        KeychainHelper.deleteEndpoint()
        KeychainHelper.deleteCurrentEndpoint()
        KeychainHelper.deleteHostKey()
        KeychainHelper.deleteUsername()
        refresh()
    }
}

// MARK: - Collection

private struct CollectionSettings: View {
    @Dependency(\.collectionService) private var collectionService
    @State private var isChecking = false
    @State private var checkResult: String?

    private var collectionFolder: URL {
        AccountStore.profileDirectory(for: AccountStore.shared.current.id)
    }

    var body: some View {
        Form {
            LabeledContent("Location") {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([collectionFolder])
                }
            }
            LabeledContent("Maintenance") {
                Button(isChecking ? "Checking…" : "Check Database") {
                    Task { await checkDatabase() }
                }
                .disabled(isChecking)
            }
            if let checkResult {
                Text(checkResult)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }

    private func checkDatabase() async {
        isChecking = true
        defer { isChecking = false }
        let service = collectionService
        do {
            let problems = try await backendOffload { try service.checkDatabase() }
            checkResult = problems.isEmpty ? "No problems found." : problems.joined(separator: "\n")
        } catch {
            checkResult = "Check failed: \(error.localizedDescription)"
        }
    }
}
