//
//  MacCommands.swift
//  MacFeature
//

public import SwiftUI

/// Menu-bar commands, routed to the key window's `MacAppModel`.
public struct MacCommands: Commands {
    @FocusedValue(\.macAppModel) private var model
    @Environment(\.openWindow) private var openWindow

    public init() {}

    public var body: some Commands {
        // The document-style "New" item has nothing to create here.
        CommandGroup(replacing: .newItem) {}
        CommandGroup(after: .newItem) {
            Button("Import Deck…") {
                model?.isPresentingImporter = true
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .disabled(model == nil || model?.isImporting == true)
        }
        CommandGroup(after: .sidebar) {
            Button("Statistics") {
                openWindow(id: MacWindowID.statistics)
            }
            .keyboardShortcut("t", modifiers: .command)
            Divider()
        }
        CommandMenu("Collection") {
            Button("Sync") {
                Task { await model?.sync() }
            }
            .keyboardShortcut("y", modifiers: .command)
            .disabled(model == nil || model?.isSyncing == true)

            Button("Reload Decks") {
                Task { await model?.loadDecks() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model == nil)

            Button("Study Selected Deck") {
                model?.studySelectedDeck()
            }
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(model?.selectedNode == nil || model?.studyingDeck != nil)

            Divider()

            if model?.isLoggedIn == true {
                Button("Sign Out") { model?.logOut() }
            } else {
                Button("Sign In…") { model?.isPresentingLogin = true }
                    .disabled(model == nil)
            }
        }
    }
}

/// Scene identifiers shared by the app target and the commands.
public enum MacWindowID {
    public static let statistics = "statistics"
}

extension FocusedValues {
    @Entry var macAppModel: MacAppModel?
}
