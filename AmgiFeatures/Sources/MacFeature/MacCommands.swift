//
//  MacCommands.swift
//  MacFeature
//

import AnkiKit
public import SwiftUI

/// Menu-bar commands, routed to the key window's `MacAppModel`.
public struct MacCommands: Commands {
    @FocusedValue(\.macAppModel) private var model
    @Environment(\.openWindow) private var openWindow

    public init() {}

    public var body: some Commands {
        // File ▸ New makes notes and decks here, not documents.
        CommandGroup(replacing: .newItem) {
            Button("Add Cards…") {
                if let deck = model?.selectedDeckID {
                    MacCoordinator.shared.requestAddCards(in: deck)
                }
                openWindow(id: MacWindowID.addCards)
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("New Deck…") {
                model?.deckSheet = .newDeck(parent: nil)
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(model == nil)
        }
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
            Button("Browse") {
                MacCoordinator.shared.requestBrowse(deckFullName: model?.selectedNode?.fullName)
                openWindow(id: MacWindowID.browse)
            }
            .keyboardShortcut("b", modifiers: .command)

            Button("Deck Options…") {
                if let node = model?.selectedNode { model?.deckSheet = .options(node) }
            }
            .disabled(model?.selectedNode == nil || model?.selectedNode?.isFiltered == true)

            Divider()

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

            Toggle("Allow AI Assistants", isOn: Binding(
                get: { KankiMCPServer.shared.isEnabled },
                set: { KankiMCPServer.shared.isEnabled = $0 }
            ))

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
    public static let browse = "browse"
    public static let addCards = "add-cards"
}

extension FocusedValues {
    @Entry var macAppModel: MacAppModel?
}
