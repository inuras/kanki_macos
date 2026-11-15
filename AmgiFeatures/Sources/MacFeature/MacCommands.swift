//
//  MacCommands.swift
//  MacFeature
//

public import SwiftUI

/// Menu-bar commands, routed to the key window's `MacAppModel`.
public struct MacCommands: Commands {
    @FocusedValue(\.macAppModel) private var model

    public init() {}

    public var body: some Commands {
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

extension FocusedValues {
    @Entry var macAppModel: MacAppModel?
}
