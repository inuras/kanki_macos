//
//  MacCardActions.swift
//  MacFeature
//
//  What desktop Anki lets you do to a card while studying it or in the
//  browser: flag, mark, bury, suspend, forget, reschedule, move, inspect.
//

import AnkiClients
import AnkiKit
import Dependencies
import SwiftUI

/// Anki's seven card flags, kept in the low three bits of a card's flags.
enum MacFlag: UInt32, CaseIterable, Identifiable {
    case red = 1, orange, green, blue, pink, turquoise, purple

    var id: UInt32 { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .green: "Green"
        case .blue: "Blue"
        case .pink: "Pink"
        case .turquoise: "Turquoise"
        case .purple: "Purple"
        }
    }

    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .green: .green
        case .blue: .blue
        case .pink: .pink
        case .turquoise: .teal
        case .purple: .purple
        }
    }

    /// Anki's own search for cards with this flag.
    var search: String { "flag:\(rawValue)" }

    /// ⌃1 … ⌃7, as in desktop Anki.
    var shortcut: KeyEquivalent { KeyEquivalent(Character(String(rawValue))) }
}

/// The card on screen in a review, and everything that can be done to it.
/// Every action returns whether the card left study, so the session knows
/// to move on.
@Observable @MainActor
final class MacStudyCardActions {
    private(set) var flag: UInt32 = 0
    private(set) var isMarked = false
    var error: String?

    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.tagClient) private var tagClient

    /// Reads the flag and the marked tag of the card now on screen.
    func load(cardID: CardID?, note: NoteRecord?) async {
        isMarked = note.map(Self.isMarked) ?? false
        guard let cardID else { flag = 0; return }
        flag = ((try? await cardClient.getCardFlags(cardID)) ?? 0) & 0b111
    }

    /// Sets a flag, or clears it when the card already has that one.
    func toggleFlag(_ value: MacFlag, cardID: CardID) async {
        let new = flag == value.rawValue ? 0 : value.rawValue
        await run { try await self.cardClient.flagCards([cardID], new) }
        if error == nil { flag = new }
    }

    func clearFlag(cardID: CardID) async {
        await run { try await self.cardClient.flagCards([cardID], 0) }
        if error == nil { flag = 0 }
    }

    func toggleMark(noteID: NoteID) async {
        let marked = isMarked
        await run {
            if marked {
                try await self.tagClient.removeTagFromNotes(Self.markedTag, [noteID])
            } else {
                try await self.tagClient.addTagToNotes(Self.markedTag, [noteID])
            }
        }
        if error == nil { isMarked.toggle() }
    }

    func buryCard(_ id: CardID) async -> Bool {
        await run { try await self.cardClient.buryCards([id]) }
    }

    func buryNote(_ id: NoteID) async -> Bool {
        await run { try await self.cardClient.buryCards(self.cards(of: id)) }
    }

    func suspendCard(_ id: CardID) async -> Bool {
        await run { try await self.cardClient.suspendCards([id]) }
    }

    func suspendNote(_ id: NoteID) async -> Bool {
        await run { try await self.cardClient.suspendCards(self.cards(of: id)) }
    }

    func forget(_ id: CardID) async -> Bool {
        await run { try await self.cardClient.forgetCards([id]) }
    }

    func setDueDate(_ id: CardID, days: String) async -> Bool {
        await run { try await self.cardClient.setDueDateCards([id], days) }
    }

    func deleteNote(_ id: NoteID) async -> Bool {
        await run { try await self.noteClient.delete(id) }
    }

    private func cards(of note: NoteID) async throws -> [CardID] {
        try await cardClient.fetchByNote(note).map(\.id)
    }

    @discardableResult
    private func run(_ body: @escaping () async throws -> Void) async -> Bool {
        do {
            try await body()
            error = nil
            MacCoordinator.shared.collectionDidChange(by: self)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    static let markedTag = "marked"

    static func isMarked(_ note: NoteRecord) -> Bool {
        note.tags.split(separator: " ").contains { $0.caseInsensitiveCompare(markedTag) == .orderedSame }
    }
}

// MARK: - Card Info

/// Desktop Anki's Card Info window: the card's numbers and its review log.
struct MacCardInfoView: View {
    let cardID: CardID
    @State private var info: CardInfo?
    @State private var error: String?
    @Dependency(\.cardClient) private var cardClient
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let info {
                    content(info)
                } else if let error {
                    ContentUnavailableView {
                        Label("Couldn't Load Card Info", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 600)
        .task {
            do {
                info = try await cardClient.info(cardID)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func content(_ info: CardInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    row("Added", Text(info.added, format: .dateTime.year().month().day()))
                    if let first = info.firstReview {
                        row("First Review", Text(first, format: .dateTime.year().month().day()))
                    }
                    if let latest = info.latestReview {
                        row("Latest Review", Text(latest, format: .dateTime.year().month().day()))
                    }
                    if let due = info.due {
                        row("Due", Text(due, format: .dateTime.year().month().day()))
                    } else if let position = info.duePosition {
                        row("New Card Position", Text(position, format: .number))
                    }
                    if info.intervalDays > 0 {
                        row("Interval", Text("\(info.intervalDays) days"))
                    }
                    if info.easePermille > 0 {
                        row("Ease", Text(Double(info.easePermille) / 1000, format: .percent.precision(.fractionLength(0))))
                    }
                    if let difficulty = info.difficulty {
                        row("Difficulty", Text(difficulty / 10, format: .percent.precision(.fractionLength(0))))
                    }
                    if let stability = info.stability {
                        row("Stability", Text("\(stability, format: .number.precision(.fractionLength(1))) days"))
                    }
                    if let retrievability = info.retrievability {
                        row("Retrievability", Text(retrievability, format: .percent.precision(.fractionLength(0))))
                    }
                    row("Reviews", Text(info.reviewCount, format: .number))
                    row("Lapses", Text(info.lapses, format: .number))
                    if info.reviewCount > 0 {
                        row("Average Time", Text(Duration.seconds(info.averageSeconds), format: .units(allowed: [.minutes, .seconds], width: .abbreviated)))
                        row("Total Time", Text(Duration.seconds(info.totalSeconds), format: .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)))
                    }
                    Divider().gridCellColumns(2)
                    row("Card Type", Text(verbatim: info.cardType))
                    row("Note Type", Text(verbatim: info.notetype))
                    row("Deck", Text(verbatim: DeckPath.display(info.deck)))
                    row("Card ID", Text(verbatim: String(info.cardID.rawValue)))
                    row("Note ID", Text(verbatim: String(info.noteID.rawValue)))
                }
                if !info.reviews.isEmpty {
                    reviewLog(info.reviews)
                }
            }
            .padding(20)
        }
    }

    private func row(_ label: LocalizedStringKey, _ value: Text) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            value.monospacedDigit().textSelection(.enabled)
        }
    }

    private func reviewLog(_ reviews: [CardInfo.Review]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Review History").font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    Text("Date")
                    Text("Type")
                    Text("Rating")
                    Text("Interval")
                    Text("Time")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                ForEach(reviews.indices, id: \.self) { index in
                    let review = reviews[index]
                    GridRow {
                        Text(review.date, format: .dateTime.year().month().day())
                        Text(kindTitle(review.kind))
                        ratingText(review.button)
                        Text(Self.interval(review.intervalSeconds))
                        Text(Duration.seconds(review.seconds), format: .units(allowed: [.minutes, .seconds], width: .narrow))
                    }
                    .font(.callout.monospacedDigit())
                }
            }
        }
    }

    private func kindTitle(_ kind: CardInfo.Review.Kind) -> LocalizedStringKey {
        switch kind {
        case .learning: "Learn"
        case .review: "Review"
        case .relearning: "Relearn"
        case .filtered: "Filtered"
        case .manual: "Manual"
        case .rescheduled: "Rescheduled"
        }
    }

    @ViewBuilder
    private func ratingText(_ button: Int) -> some View {
        switch button {
        case 1: Text("Again").foregroundStyle(.red)
        case 2: Text("Hard").foregroundStyle(.orange)
        case 3: Text("Good").foregroundStyle(.green)
        case 4: Text("Easy").foregroundStyle(.blue)
        default: Text(verbatim: "–").foregroundStyle(.secondary)
        }
    }

    /// "10m", "3d", "2.5mo": the shortest unit that reads well.
    static func interval(_ seconds: Int) -> String {
        let seconds = abs(seconds)
        let duration = Duration.seconds(seconds)
        if seconds < 86_400 {
            return duration.formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 1))
        }
        return duration.formatted(.units(allowed: [.days], width: .narrow))
    }
}

// MARK: - Set Due Date

/// Desktop Anki's Set Due Date: "0" is today, "1-7" a random day within a
/// week, "3!" also sets the interval to 3 days.
struct MacSetDueDateSheet: View {
    let cardCount: Int
    let onSet: (String) -> Void
    @State private var days = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Set Due Date").font(.headline)
            Text("Show \(cardCount) cards in how many days?")
            TextField("Days", text: $days, prompt: Text(verbatim: "0, 1, 3-7, 5!"))
                .textFieldStyle(.roundedBorder)
                .onSubmit(set)
            Text("0 = today, 1 = tomorrow. A range such as 3-7 picks a random day in it. Add ! to also change the interval.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Set", action: set)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private var trimmed: String { days.trimmingCharacters(in: .whitespaces) }

    private func set() {
        guard !trimmed.isEmpty else { return }
        onSet(trimmed)
        dismiss()
    }
}
