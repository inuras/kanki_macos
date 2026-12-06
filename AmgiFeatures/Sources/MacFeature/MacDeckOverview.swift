//
//  MacDeckOverview.swift
//  MacFeature
//

import AnkiKit
import SwiftUI
import Theme

/// Desktop Anki's deck overview: where the deck sits, what's due today, its
/// subdecks, and the actions on it.
struct MacDeckOverview: View {
    let node: DeckTreeNode
    let model: MacAppModel
    @Environment(\.palette) private var palette
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                header
                counts
                studyButton
                actions
                if node.hasChildren {
                    subdecks
                }
            }
            .padding(40)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(node.name)
        .navigationSubtitle(ancestorsSubtitle)
    }

    // MARK: - Header

    /// The deck's own name, with the decks it sits inside as a clickable path.
    private var header: some View {
        VStack(spacing: 8) {
            if ancestors.count > 1 {
                HStack(spacing: 4) {
                    ForEach(ancestors.dropLast()) { ancestor in
                        Button(ancestor.name) { model.selectedDeckID = ancestor.id }
                            .buttonStyle(.link)
                            .help("Show \(DeckPath.display(ancestor.fullName))")
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.callout)
            }
            Text(node.name)
                .font(.largeTitle.weight(.semibold))
                .multilineTextAlignment(.center)
            if node.hasChildren {
                Text("Counts include \(node.children.count == 1 ? "its subdeck" : "its \(node.children.count) subdecks").")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var counts: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
            countRow("New", node.counts.newCount, palette.cardStateNew)
            countRow("Learning", node.counts.learnCount, palette.cardStateLearning)
            countRow("To Review", node.counts.reviewCount, palette.cardStateReview)
        }
        .font(.title3)
    }

    @ViewBuilder
    private var studyButton: some View {
        if node.counts.total > 0 {
            Button { model.studySelectedDeck() } label: {
                Text("Study Now")
                    .frame(minWidth: 160)
            }
            .controlSize(.extraLarge)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .help("Return")
        } else {
            Text("Nothing due in this deck right now.")
                .foregroundStyle(.secondary)
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button("Add Cards", systemImage: "plus.rectangle.on.rectangle") {
                MacCoordinator.shared.requestAddCards(in: node.id)
                openWindow(id: MacWindowID.addCards)
            }
            Button("Browse", systemImage: "magnifyingglass") {
                MacCoordinator.shared.requestBrowse(deckFullName: node.fullName)
                openWindow(id: MacWindowID.browse)
            }
            Button("Options", systemImage: "gearshape") {
                model.deckSheet = .options(node)
            }
            .disabled(node.isFiltered)
            Button("New Subdeck", systemImage: "folder.badge.plus") {
                model.deckSheet = .newDeck(parent: node.fullName)
            }
        }
        .controlSize(.large)
    }

    // MARK: - Subdecks

    private var subdecks: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Subdecks")
                .font(.headline)
            VStack(spacing: 0) {
                ForEach(node.children) { child in
                    Button { model.selectedDeckID = child.id } label: {
                        HStack {
                            Image(systemName: child.hasChildren ? "folder" : "rectangle.stack")
                                .foregroundStyle(.secondary)
                            Text(child.name)
                            Spacer()
                            DeckCountText(value: child.counts.newCount, color: palette.cardStateNew)
                            DeckCountText(value: child.counts.learnCount, color: palette.cardStateLearning)
                            DeckCountText(value: child.counts.reviewCount, color: palette.cardStateReview)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if child.id != node.children.last?.id {
                        Divider()
                    }
                }
            }
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Helpers

    /// From the top-level deck down to this one.
    private var ancestors: [DeckTreeNode] {
        model.tree.path(to: node.id) ?? [node]
    }

    private var ancestorsSubtitle: String {
        DeckPath.parent(node.fullName).map { "in \(DeckPath.display($0))" } ?? ""
    }

    private func countRow(_ label: LocalizedStringKey, _ value: Int, _ color: Color) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value, format: .number)
                .monospacedDigit()
                .fontWeight(.semibold)
                .foregroundStyle(color)
                .gridColumnAlignment(.trailing)
        }
    }
}
