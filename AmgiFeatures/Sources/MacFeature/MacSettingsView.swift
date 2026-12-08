//
//  MacSettingsView.swift
//  MacFeature
//

import AnkiBackend
import AnkiKit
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
            Tab("AI", systemImage: "sparkles") { AISettings() }
            Tab("Review", systemImage: "rectangle.on.rectangle") { ReviewSettings() }
            Tab("Scheduling", systemImage: "calendar") { SchedulingSettings() }
            Tab("Sync", systemImage: "arrow.triangle.2.circlepath") { SyncSettings() }
            Tab("Collection", systemImage: "externaldrive") { CollectionSettings() }
        }
        // Wide enough that every tab shows in every language: a narrower
        // window moves the last tabs into an overflow menu.
        .frame(width: 640)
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
                    Text(LocalizedStringKey(palette.displayName)).tag(ThemeID(rawValue: palette.id))
                }
            }

            LanguagePicker()

            UpdateSettings()
        }
        .formStyle(.grouped)
    }
}

/// Whether Kanki looks for a new version by itself, and a way to look now.
private struct UpdateSettings: View {
    @Bindable private var updater = MacUpdater.shared

    var body: some View {
        Section {
            Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
            LabeledContent("Version \(updater.currentVersion)") {
                Button("Check Now") {
                    Task { await updater.checkNow() }
                }
                .disabled(updater.activity == .checking)
            }
        } header: {
            Text("Updates")
        } footer: {
            Text("Kanki looks on GitHub for a new version once a day. Nothing is downloaded until you choose to.")
        }
    }
}

/// Kanki's interface language. macOS applies an app's language at launch,
/// from the same per-app setting as System Settings ▸ General ▸ Language &
/// Region ▸ Applications, so a change asks for a relaunch.
private struct LanguagePicker: View {
    /// The language codes the app ships, with "" for the system's choice.
    private static let choices: [String] = [""] + Bundle.main.localizations
        .filter { $0 != "Base" }
        .sorted { name(of: $0).localizedStandardCompare(name(of: $1)) == .orderedAscending }

    @State private var selection = MacLanguage.override ?? ""
    private let launchSelection = MacLanguage.override ?? ""

    var body: some View {
        Picker("Language", selection: $selection) {
            ForEach(Self.choices, id: \.self) { code in
                if code.isEmpty {
                    Text("System")
                } else {
                    Text(verbatim: Self.name(of: code))
                }
            }
        }
        .onChange(of: selection) { _, code in
            MacLanguage.override = code.isEmpty ? nil : code
        }

        if selection != launchSelection {
            LabeledContent {
                Button("Relaunch Now", action: MacLanguage.relaunch)
            } label: {
                Text("Kanki uses the new language after it relaunches.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Each language in its own words: "Français", "Deutsch".
    private static func name(of code: String) -> String {
        Locale(identifier: code).localizedString(forIdentifier: code)?.localizedCapitalized ?? code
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

// MARK: - Scheduling

/// Desktop Anki's collection-wide scheduling preferences. They live in the
/// collection, so they sync with Anki on other devices.
private struct SchedulingSettings: View {
    @Dependency(\.collectionService) private var collectionService
    @State private var preferences: CollectionPreferences?
    @State private var errorMessage: String?

    var body: some View {
        Form {
            if let binding = Binding($preferences) {
                Section {
                    Picker("Next day starts at", selection: binding.rolloverHour) {
                        ForEach(0..<24, id: \.self) { hour in
                            Text(Self.hourLabel(hour)).tag(hour)
                        }
                    }
                    LabeledContent("Learn ahead limit") {
                        minutesField(binding.learnAheadMinutes, range: 0...1440)
                    }
                } footer: {
                    Text("When nothing else is due, learning cards due within the learn-ahead limit are shown early.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    LabeledContent("Timebox time limit") {
                        minutesField(binding.timeboxMinutes, range: 0...1440)
                    }
                    Toggle("Show remaining card count", isOn: binding.showRemainingDueCounts)
                } footer: {
                    Text("The timebox reports your progress every few minutes during review. 0 turns it off.")
                        .foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                }
            } else if let errorMessage {
                Text(errorMessage)
                    .foregroundStyle(.red)
            } else {
                ProgressView()
            }
        }
        .formStyle(.grouped)
        .task { await load() }
        .onChange(of: preferences) { old, new in
            // Only a change the user made, not the first load.
            guard old != nil, let new else { return }
            Task { await save(new) }
        }
    }

    private func minutesField(_ value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack(spacing: 6) {
            TextField("", value: value, format: .number)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .frame(width: 60)
            Stepper("", value: value, in: range)
                .labelsHidden()
            Text("minutes")
                .foregroundStyle(.secondary)
        }
    }

    /// "4 AM" or "04:00", following the user's clock format.
    private static func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    private func load() async {
        let service = collectionService
        do {
            preferences = try await backendOffload { try service.getPreferences() }
        } catch {
            errorMessage = String(localized: "Couldn't load preferences: \(error.localizedDescription)")
        }
    }

    private func save(_ preferences: CollectionPreferences) async {
        let service = collectionService
        do {
            try await backendOffload { try service.setPreferences(preferences) }
            errorMessage = nil
            MacCoordinator.shared.collectionDidChange()
        } catch {
            errorMessage = String(localized: "Couldn't save preferences: \(error.localizedDescription)")
        }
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
            checkResult = problems.isEmpty ? String(localized: "No problems found.") : problems.joined(separator: "\n")
        } catch {
            checkResult = String(localized: "Check failed: \(error.localizedDescription)")
        }
    }
}

// MARK: - AI

/// Turns on Kanki's MCP server and shows how to connect an assistant to it.
private struct AISettings: View {
    @Bindable private var server = KankiMCPServer.shared
    @Environment(\.openWindow) private var openWindow
    @State private var showsToken = false
    @AppStorage(AIPreferences.showsToolbarButtonKey) private var showsToolbarButton = true

    var body: some View {
        Form {
            Section {
                AIHeader()
            }

            Section {
                Toggle("Show AI button in the toolbar", isOn: $showsToolbarButton)
            } footer: {
                Text("When hidden, turn AI on or off from Collection ▸ Allow AI Assistants or here.")
            }

            if server.isEnabled {
                Section {
                    AIConnectGuide()
                }

                Section {
                    AIActivityList { search in
                        MacCoordinator.shared.requestBrowse(search: search)
                        openWindow(id: MacWindowID.browse)
                    }
                }

                Section("Advanced") {
                    LabeledContent("Address") {
                        Text(server.endpoint).textSelection(.enabled).monospaced()
                    }
                    TextField("Port", value: $server.port, format: .number.grouping(.never))
                    LabeledContent("Token") {
                        HStack {
                            Text(showsToken ? server.token : String(repeating: "•", count: 16))
                                .textSelection(.enabled)
                                .monospaced()
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button(showsToken ? "Hide" : "Show") { showsToken.toggle() }
                        }
                    }
                    Button("New Token", role: .destructive) { server.regenerateToken() }
                        .help("Assistants set up with the old token stop working.")
                }
            } else {
                Section {
                    AIHowItWorks()
                }
            }
        }
        .formStyle(.grouped)
    }
}
