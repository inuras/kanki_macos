//
//  MacDeckSidebar.swift
//  MacFeature
//

import AnkiKit
import Foundation
import SwiftUI
import Theme

/// The deck tree as a collapsible outline, with desktop Anki's
/// New / Learn / Due columns on each row.
///
/// Subdecks (`Parent::Child`) appear indented under their parent with only
/// their own name; a parent has a folder icon and a disclosure triangle.
/// Dragging a deck onto another nests it there.
struct MacDeckSidebar: View {
    @Bindable var model: MacAppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            switch model.state {
            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't Load Decks", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try Again") { Task { await model.loadDecks() } }
                }
            case .loaded(let tree) where tree.isEmpty:
                ContentUnavailableView {
                    Label("No Decks", systemImage: "rectangle.stack")
                } description: {
                    Text("Sync to bring your collection to this Mac, or create a deck.")
                } actions: {
                    Button("Sync") { Task { await model.sync() } }
                        .disabled(model.isSyncing)
                    Button("New Deck…") { model.deckSheet = .newDeck(parent: nil) }
                }
            case .loaded(let tree):
                List(selection: $model.selectedDeckID) {
                    Section {
                        OutlineGroup(tree, children: \.childNodes) { node in
                            MacDeckRow(node: node)
                                .tag(node.id)
                                .contextMenu { menu(for: node) }
                                .draggable(DeckDrag.payload(for: node))
                                .dropDestination(for: String.self) { items, _ in
                                    nest(items, into: node)
                                }
                        }
                    } header: {
                        MacDeckColumnsHeader()
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .navigationTitle("Decks")
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let status = model.syncStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            HStack {
                Button {
                    model.deckSheet = .newDeck(parent: nil)
                } label: {
                    Label("New Deck", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .help("Create a deck (⇧⌘N). Name it Parent::Child to put it inside another deck.")
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private func menu(for node: DeckTreeNode) -> some View {
        Button("Study") {
            model.selectedDeckID = node.id
            model.studySelectedDeck()
        }
        .disabled(node.counts.total == 0)
        Button("Add Cards…") {
            MacCoordinator.shared.requestAddCards(in: node.id)
            openWindow(id: MacWindowID.addCards)
        }
        Button("Browse") {
            MacCoordinator.shared.requestBrowse(deckFullName: node.fullName)
            openWindow(id: MacWindowID.browse)
        }
        Divider()
        Button("New Subdeck…") { model.deckSheet = .newDeck(parent: node.fullName) }
        Button("Rename or Move…") { model.deckSheet = .rename(node) }
        if node.isFiltered {
            Button("Edit Filtered Deck…") { model.deckSheet = .filteredDeck(node.id) }
            Button("Rebuild") { Task { await model.rebuild(node) } }
            Button("Empty") { Task { await model.emptyFiltered(node) } }
        } else {
            Button("Options…") { model.deckSheet = .options(node) }
            Button("Custom Study…") { model.deckSheet = .customStudy(node) }
        }
        Button("Unbury") { Task { await model.unbury(node) } }
        Button("Export…") { model.deckSheet = .export(node.id) }
        if DeckPath.parent(node.fullName) != nil {
            Button("Move to Top Level") {
                Task { try? await model.renameDeck(node.id, to: DeckPath.leaf(node.fullName)) }
            }
        }
        Divider()
        Button("Delete…", role: .destructive) { model.deckPendingDeletion = node }
    }

    /// Moves the dragged deck (and its subdecks) inside `target`. A Finder
    /// file can also arrive here as text; an Anki package is imported, as it
    /// would be when dropped anywhere else in the window.
    private func nest(_ items: [String], into target: DeckTreeNode) -> Bool {
        let packages = items.compactMap(DeckDrag.packageURL(from:))
        if !packages.isEmpty {
            Task { await model.importPackages(packages) }
            return true
        }
        guard let id = items.lazy.compactMap(DeckDrag.deckID(from:)).first,
              let dragged = model.tree.node(withID: id),
              // Not onto itself or one of its own subdecks, and not where it already is.
              !DeckPath.isSelfOrDescendant(target.fullName, of: dragged.fullName),
              DeckPath.parent(dragged.fullName) != target.fullName
        else { return false }
        let newName = DeckPath.join(parent: target.fullName, leaf: DeckPath.leaf(dragged.fullName))
        Task { try? await model.renameDeck(id, to: newName) }
        return true
    }
}

/// The text a dragged deck row carries. Prefixed so plain text dragged in
/// from another app is never mistaken for a deck.
private enum DeckDrag {
    static let prefix = "kanki-deck:"

    static func payload(for node: DeckTreeNode) -> String {
        prefix + String(node.id.rawValue)
    }

    /// A dragged `.apkg`/`.colpkg`, given as a file URL or a plain path.
    static func packageURL(from payload: String) -> URL? {
        let url = payload.hasPrefix("file://") ? URL(string: payload) : URL(fileURLWithPath: payload)
        guard let url, url.isFileURL,
              ["apkg", "colpkg"].contains(url.pathExtension.lowercased())
        else { return nil }
        return url
    }

    static func deckID(from payload: String) -> DeckID? {
        guard payload.hasPrefix(prefix), let raw = Int64(payload.dropFirst(prefix.count)) else { return nil }
        return DeckID(raw)
    }
}

/// Column titles over the counts, as in desktop Anki's deck list.
private struct MacDeckColumnsHeader: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Deck")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("New").frame(minWidth: 28, alignment: .trailing)
            Text("Learn").frame(minWidth: 28, alignment: .trailing)
            Text("Due").frame(minWidth: 28, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct MacDeckRow: View {
    let node: DeckTreeNode
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Label {
                Text(node.name)
                    .lineLimit(1)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DeckCountText(value: node.counts.newCount, color: palette.cardStateNew)
            DeckCountText(value: node.counts.learnCount, color: palette.cardStateLearning)
            DeckCountText(value: node.counts.reviewCount, color: palette.cardStateReview)
        }
        // Inside the tree only the leaf name shows; the tooltip gives the path.
        .help(DeckPath.display(node.fullName))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(DeckPath.display(node.fullName))
        .accessibilityValue(
            "\(node.counts.newCount) new, \(node.counts.learnCount) learning, \(node.counts.reviewCount) due"
        )
    }

    private var icon: String {
        if node.isFiltered { return "line.3.horizontal.decrease.circle" }
        return node.hasChildren ? "folder" : "rectangle.stack"
    }

}

/// One New / Learn / Due number, dimmed at zero as in desktop Anki.
struct DeckCountText: View {
    let value: Int
    let color: Color

    var body: some View {
        Text(value, format: .number)
            .monospacedDigit()
            .font(.callout)
            .foregroundStyle(value == 0 ? Color.secondary.opacity(0.5) : color)
            .frame(minWidth: 28, alignment: .trailing)
    }
}
