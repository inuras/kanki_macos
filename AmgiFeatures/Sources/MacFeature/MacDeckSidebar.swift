//
//  MacDeckSidebar.swift
//  MacFeature
//

import AnkiKit
import SwiftUI
import Theme

/// The deck tree as a collapsible outline, with desktop Anki's
/// New / Learn / Due columns on each row.
struct MacDeckSidebar: View {
    @Bindable var model: MacAppModel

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
                    Text("Sync to bring your collection to this Mac.")
                } actions: {
                    Button("Sync") { Task { await model.sync() } }
                        .disabled(model.isSyncing)
                }
            case .loaded(let tree):
                List(tree, children: \.childNodes, selection: $model.selectedDeckID) { node in
                    MacDeckRow(node: node)
                        .tag(node.id)
                        .contextMenu {
                            Button("Study") {
                                model.selectedDeckID = node.id
                                model.studySelectedDeck()
                            }
                        }
                }
                .listStyle(.sidebar)
            }
        }
        .navigationTitle("Decks")
        .safeAreaInset(edge: .bottom) {
            if let status = model.syncStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }
        }
    }
}

private struct MacDeckRow: View {
    let node: DeckTreeNode
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 8) {
            Text(node.name)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            count(node.counts.newCount, color: palette.cardStateNew)
            count(node.counts.learnCount, color: palette.cardStateLearning)
            count(node.counts.reviewCount, color: palette.cardStateReview)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(
            "\(node.counts.newCount) new, \(node.counts.learnCount) learning, \(node.counts.reviewCount) due"
        )
    }

    private func count(_ value: Int, color: Color) -> some View {
        Text("\(value)")
            .monospacedDigit()
            .font(.callout)
            .foregroundStyle(value == 0 ? Color.secondary.opacity(0.5) : color)
            .frame(minWidth: 26, alignment: .trailing)
    }
}

private extension DeckTreeNode {
    /// `List(children:)` treats `nil` as a leaf; an empty array would still
    /// draw a disclosure triangle.
    var childNodes: [DeckTreeNode]? {
        children.isEmpty ? nil : children
    }
}
