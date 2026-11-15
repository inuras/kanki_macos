//
//  MacRootView.swift
//  MacFeature
//

import AnkiKit
public import SwiftUI

/// The main window: deck tree in the sidebar, the selected deck's overview or
/// its review session in the detail column.
public struct MacRootView: View {
    @State private var model = MacAppModel()

    public init() {}

    public var body: some View {
        NavigationSplitView {
            MacDeckSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await model.sync() }
                } label: {
                    if model.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                .disabled(model.isSyncing)
                .help(model.syncStatus ?? "Sync with your server (⌘Y)")
            }
        }
        .sheet(isPresented: $model.isPresentingLogin) {
            MacLoginView(
                onLogin: { Task { await model.didLogIn() } },
                onCancel: { model.isPresentingLogin = false }
            )
        }
        .confirmationDialog(
            fullSyncTitle,
            isPresented: Binding(
                get: { model.fullSyncPrompt != nil },
                set: { if !$0 { model.fullSyncPrompt = nil } }
            ),
            presenting: model.fullSyncPrompt
        ) { prompt in
            if prompt == .diverged {
                Button("Download from Server") { Task { await model.fullSync(.download) } }
            }
            Button("Upload to Server") { Task { await model.fullSync(.upload) } }
            Button("Cancel", role: .cancel) {}
        } message: { prompt in
            switch prompt {
            case .diverged:
                Text("Your collection and the server's have changed in ways that can't be merged. Choose which copy to keep; the other will be overwritten.")
            case .serverEmpty:
                Text("The server has no collection yet. Upload this Mac's collection to it?")
            }
        }
        .focusedSceneValue(\.macAppModel, model)
        .task { await model.loadDecks() }
    }

    @ViewBuilder
    private var detail: some View {
        if let deck = model.studyingDeck {
            MacReviewView(deck: deck) {
                model.studyingDeck = nil
                Task { await model.loadDecks() }
            }
            // A new session per deck, never a reused one.
            .id(deck.id)
        } else if let node = model.selectedNode {
            MacDeckOverview(node: node) {
                model.studySelectedDeck()
            }
        } else {
            ContentUnavailableView(
                "Select a Deck",
                systemImage: "rectangle.stack",
                description: Text("Choose a deck in the sidebar to see its cards and start studying.")
            )
        }
    }

    private var fullSyncTitle: String {
        model.fullSyncPrompt == .serverEmpty ? "Upload Collection?" : "Full Sync Required"
    }
}
