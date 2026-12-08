//
//  MacRootView.swift
//  MacFeature
//

import AnkiKit
public import SwiftUI
import Theme
import UniformTypeIdentifiers

/// The main window: deck tree in the sidebar, the selected deck's overview or
/// its review session in the detail column.
public struct MacRootView: View {
    @State private var model = MacAppModel()
    @State private var isDropTargeted = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.palette) private var palette
    @AppStorage(AIPreferences.showsToolbarButtonKey) private var showsAIButton = true
    private let coordinator = MacCoordinator.shared

    public init() {}

    public var body: some View {
        NavigationSplitView {
            MacDeckSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 420)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.background)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Cards", systemImage: "plus.rectangle.on.rectangle") {
                    if let deck = model.selectedDeckID {
                        coordinator.requestAddCards(in: deck)
                    }
                    openWindow(id: MacWindowID.addCards)
                }
                .help("Add a note (⌘N)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Browse", systemImage: "magnifyingglass") {
                    coordinator.requestBrowse(deckFullName: model.selectedNode?.fullName)
                    openWindow(id: MacWindowID.browse)
                }
                .help("Search and edit your notes (⌘B)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Import Deck", systemImage: "square.and.arrow.down") {
                    model.isPresentingImporter = true
                }
                .disabled(model.isImporting)
                .help("Import an .apkg deck (⇧⌘I)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Statistics", systemImage: "chart.bar.xaxis") {
                    openWindow(id: MacWindowID.statistics)
                }
                .help("Show your progress (⌘T)")
            }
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
                .help(model.syncStatus.map { Text(verbatim: $0) } ?? Text("Sync with your server (⌘Y)"))
            }
            if showsAIButton {
                ToolbarItem(placement: .primaryAction) {
                    AIToolbarButton()
                }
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
        .fileImporter(
            isPresented: $model.isPresentingImporter,
            allowedContentTypes: [.ankiPackage, .ankiCollectionPackage],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                Task { await model.importPackages(urls) }
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let packages = urls.filter { ["apkg", "colpkg"].contains($0.pathExtension.lowercased()) }
            guard !packages.isEmpty else { return false }
            Task { await model.importPackages(packages) }
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay { if isDropTargeted { dropOverlay } }
        .overlay { if model.isImporting { importingOverlay } }
        // Double-clicking an .apkg in Finder, or dropping it on the Dock icon.
        .onOpenURL { url in
            Task { await model.importPackages([url]) }
        }
        // Route Finder opens to this window instead of spawning a new one.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        .confirmationDialog(
            "Replace your collection?",
            isPresented: Binding(
                get: { model.pendingCollectionImport != nil },
                set: { if !$0 { model.cancelCollectionImport() } }
            ),
            titleVisibility: .visible,
            presenting: model.pendingCollectionImport
        ) { _ in
            Button("Replace Collection", role: .destructive) {
                Task { await model.confirmCollectionImport() }
            }
            Button("Cancel", role: .cancel) { model.cancelCollectionImport() }
        } message: { pending in
            Text("\(pending.displayName) is a full collection backup. Importing it replaces every deck, card and review on this Mac. A backup of the current collection is saved first.")
        }
        .alert(
            model.importResult?.title ?? "",
            isPresented: Binding(
                get: { model.importResult != nil },
                set: { if !$0 { model.importResult = nil } }
            ),
            presenting: model.importResult
        ) { _ in
            Button("OK") {}
        } message: { result in
            Text(result.message)
        }
        .sheet(item: $model.deckSheet) { sheet in
            switch sheet {
            case .newDeck(let parent):
                MacDeckNameSheet(mode: .create, parent: parent, decks: model.deckPickerItems) { fullName in
                    try await model.createDeck(fullName: fullName)
                }
            case .rename(let node):
                MacDeckNameSheet(mode: .rename(node), parent: nil, decks: model.deckPickerItems) { fullName in
                    try await model.renameDeck(node.id, to: fullName)
                }
            case .options(let node):
                MacDeckOptionsView(deck: node)
            case .customStudy(let node):
                MacCustomStudySheet(node: node) { id in Task { await model.showDeck(id) } }
            case .filteredDeck(let id):
                MacFilteredDeckSheet(
                    deckID: id,
                    initialSearch: id == nil ? model.selectedNode.map { DeckSearch.term($0.fullName) } : nil
                ) { id in Task { await model.showDeck(id) } }
            case .export(let id):
                MacExportSheet(decks: model.deckPickerItems, deckID: id)
            case .checkMedia:
                MacCheckMediaSheet()
            case .emptyCards:
                MacEmptyCardsSheet()
            }
        }
        .confirmationDialog(
            deletionTitle,
            isPresented: Binding(
                get: { model.deckPendingDeletion != nil },
                set: { if !$0 { model.deckPendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: model.deckPendingDeletion
        ) { _ in
            Button("Delete Deck", role: .destructive) {
                Task { await model.confirmDeckDeletion() }
            }
            Button("Cancel", role: .cancel) { model.deckPendingDeletion = nil }
        } message: { node in
            Text(deletionMessage(for: node))
        }
        .focusedSceneValue(\.macAppModel, model)
        .task { await model.loadDecks() }
        .macUpdatePrompts()
        // Another window (or a sheet) changed the collection: refresh the
        // counts. The model's own changes have already reloaded them.
        .onChange(of: coordinator.lastChange) { _, change in
            guard let change, change.isExternal(to: model) else { return }
            Task { await model.loadDecks() }
        }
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
            MacDeckOverview(node: node, model: model)
        } else {
            ContentUnavailableView(
                "Select a Deck",
                systemImage: "rectangle.stack",
                description: Text("Choose a deck in the sidebar to start studying, or drop an .apkg file here to import one.")
            )
        }
    }

    private var dropOverlay: some View {
        RoundedRectangle(cornerRadius: 12)
            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
            .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                Label("Drop .apkg or .colpkg to import", systemImage: "square.and.arrow.down")
                    .font(.title2.weight(.semibold))
            }
            .padding(8)
            .allowsHitTesting(false)
    }

    private var importingOverlay: some View {
        ProgressView("Importing…")
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var deletionTitle: String {
        guard let node = model.deckPendingDeletion else { return "" }
        return String(localized: "Delete “\(DeckPath.display(node.fullName))”?")
    }

    private func deletionMessage(for node: DeckTreeNode) -> String {
        node.children.isEmpty
            ? String(localized: "The deck and all of its cards are deleted.")
            : String(localized: "The deck, its subdecks and all of their cards are deleted.")
    }

    private var fullSyncTitle: String {
        model.fullSyncPrompt == .serverEmpty ? String(localized: "Upload Collection?") : String(localized: "Full Sync Required")
    }
}

/// The toolbar's AI button: opens the AI panel, and shows at a glance
/// whether assistants can reach the collection.
private struct AIToolbarButton: View {
    @State private var isPresented = false
    private let server = KankiMCPServer.shared

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label("AI", systemImage: "sparkles")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(server.status == .running ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .overlay(alignment: .topTrailing) {
                    if server.status == .running {
                        Circle().fill(.green).frame(width: 7, height: 7).offset(x: 3, y: -2)
                    }
                }
        }
        .help(server.isEnabled ? Text("AI Assistant: on") : Text("AI Assistant: create cards with Claude"))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            MacAIPanel()
        }
    }
}
