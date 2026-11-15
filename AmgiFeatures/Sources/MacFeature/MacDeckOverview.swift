//
//  MacDeckOverview.swift
//  MacFeature
//

import AnkiKit
import SwiftUI
import Theme

/// Desktop Anki's deck overview: what's due today and a Study Now button.
struct MacDeckOverview: View {
    let node: DeckTreeNode
    let onStudy: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 28) {
            Text(node.name)
                .font(.largeTitle.weight(.semibold))
                .multilineTextAlignment(.center)

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                countRow("New", node.counts.newCount, palette.cardStateNew)
                countRow("Learning", node.counts.learnCount, palette.cardStateLearning)
                countRow("To Review", node.counts.reviewCount, palette.cardStateReview)
            }
            .font(.title3)

            if node.counts.total > 0 {
                Button(action: onStudy) {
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
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(node.fullName)
    }

    private func countRow(_ label: LocalizedStringKey, _ value: Int, _ color: Color) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
            Text("\(value)")
                .monospacedDigit()
                .fontWeight(.semibold)
                .foregroundStyle(color)
                .gridColumnAlignment(.trailing)
        }
    }
}
