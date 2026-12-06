//
//  MacReviewView.swift
//  MacFeature
//

import AnkiBackend
import AnkiKit
import AnkiServices
import AppCore
import Dependencies
import ReviewCore
import SwiftUI
import Theme

/// Keyboard-first review, with desktop Anki's bindings:
/// Space/Return shows the answer, then 1–4 rate (Space/Return = Good);
/// R replays the audio; Z or ⌘Z undoes; Escape leaves.
struct MacReviewView: View {
    let deck: DeckInfo
    let onExit: () -> Void

    @State private var session: ReviewSession
    @State private var replayRequest = 0
    @State private var documentCache = CardDocumentCache()
    /// The collection's review preferences (remaining counts, timebox).
    @State private var preferences: CollectionPreferences?
    @State private var timeboxReport: String?
    @Dependency(\.collectionService) private var collectionService
    @AppStorage(MacPreferences.autoplayAudio, store: AppGroup.defaults) private var autoplayAudio = true
    @AppStorage(ReviewPreferences.Keys.showNextReviewTime, store: AppGroup.defaults) private var showIntervals = true
    @FocusState private var isFocused: Bool
    @FocusState private var isTypingAnswer: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.palette) private var palette
    /// Resolves the palette's colors for the card page.
    @Environment(\.self) private var environment

    init(deck: DeckInfo, onExit: @escaping () -> Void) {
        self.deck = deck
        self.onExit = onExit
        // The Mac shows the head card and prefetches the next; it has no card
        // menu that takes cards out of study, so it gathers 2, not 200.
        _session = State(initialValue: ReviewSession(deckId: deck.id, queueFetchLimit: 2))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let error = session.startError {
                ContentUnavailableView {
                    Label("Couldn't Start Review", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { session.start() }
                }
            } else if session.isFinished {
                finishedView
            } else {
                MacCardWebView(document: document, replayRequest: replayRequest)
                Divider()
                bottomBar
            }
        }
        .navigationTitle(session.deckName.isEmpty ? deck.name : session.deckName)
        .navigationSubtitle(remainingSubtitle)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Decks", systemImage: "chevron.backward", action: onExit)
                    .help("Back to decks (Esc)")
            }
            ToolbarItem {
                Button("Replay Audio", systemImage: "speaker.wave.2") { replayRequest += 1 }
                    .help("Replay the card's audio (R)")
            }
            ToolbarItem {
                Button("Undo", systemImage: "arrow.uturn.backward") { session.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!session.canUndo)
                    .help("Undo last answer (Z)")
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(action: handleKey)
        .onAppear { isFocused = true }
        .task { session.start() }
        .task {
            let service = collectionService
            preferences = try? await backendOffload { try service.getPreferences() }
        }
        .task(id: preferences?.timeboxMinutes) { await runTimebox() }
        .alert(
            "Time Limit Reached",
            isPresented: Binding(
                get: { timeboxReport != nil },
                set: { if !$0 { timeboxReport = nil } }
            )
        ) {
            Button("Continue") { isFocused = true }
                .keyboardShortcut(.defaultAction)
            Button("Finish", action: onExit)
        } message: {
            Text(timeboxReport ?? "")
        }
    }

    // MARK: - Card

    private var document: String {
        documentCache.document(
            cardHTML: session.showAnswer ? session.backHTML : session.frontHTML,
            // The answer side's autoplay skips the sounds the question already played.
            questionHTML: session.showAnswer ? session.frontHTML : nil,
            css: session.cardCSS,
            ordinal: session.currentCardOrdinal,
            isDarkMode: colorScheme == .dark,
            colors: MacCardDocument.CardColors(
                background: palette.background.resolve(in: environment),
                text: palette.textPrimary.resolve(in: environment)
            ),
            autoplay: autoplayAudio
        )
    }

    private var remainingSubtitle: String {
        if preferences?.showRemainingDueCounts == false { return "" }
        let counts = session.remainingCounts
        return "\(counts.newCount) new · \(counts.learnCount) learning · \(counts.reviewCount) due"
    }

    // MARK: - Bottom bar

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let error = session.answerError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            if session.requiresTypedAnswerInput && !session.showAnswer {
                TextField("Type the answer", text: $session.typedAnswer)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 420)
                    .focused($isTypingAnswer)
                    .onSubmit { reveal() }
                    .onAppear { isTypingAnswer = true }
            }
            if session.showAnswer {
                HStack(spacing: 10) {
                    ratingButton(.again, title: "Again", key: "1", color: palette.danger)
                    ratingButton(.hard, title: "Hard", key: "2", color: palette.warning)
                    ratingButton(.good, title: "Good", key: "3", color: palette.positive)
                    ratingButton(.easy, title: "Easy", key: "4", color: palette.info)
                }
            } else {
                Button(action: reveal) {
                    Text("Show Answer")
                        .frame(minWidth: 220)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .help("Space or Return")
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .disabled(session.isAdvancing)
    }

    private func ratingButton(_ rating: Rating, title: LocalizedStringKey, key: String, color: Color) -> some View {
        Button {
            answer(rating)
        } label: {
            VStack(spacing: 2) {
                Text(showIntervals ? session.nextIntervals[rating] ?? " " : " ")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(title)
                    .fontWeight(.medium)
                    .foregroundStyle(color)
            }
            .frame(minWidth: 90)
        }
        .controlSize(.large)
        .help("\(Text(title)) (\(key))")
    }

    // MARK: - Finished

    private var finishedView: some View {
        ContentUnavailableView {
            Label("Congratulations!", systemImage: "checkmark.circle.fill")
        } description: {
            Text("You have finished this deck for now. \(session.sessionStats.reviewed) cards reviewed.")
        } actions: {
            Button("Back to Decks", action: onExit)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }

    // MARK: - Timebox

    /// Desktop Anki's timebox: every N minutes, how many cards were studied.
    private func runTimebox() async {
        guard let minutes = preferences?.timeboxMinutes, minutes > 0 else { return }
        var reviewedAtStart = session.sessionStats.reviewed
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled, !session.isFinished else { return }
            let studied = session.sessionStats.reviewed - reviewedAtStart
            reviewedAtStart = session.sessionStats.reviewed
            timeboxReport = "\(studied) \(studied == 1 ? "card" : "cards") studied in \(minutes) \(minutes == 1 ? "minute" : "minutes")."
        }
    }

    // MARK: - Actions

    private func reveal() {
        session.revealAnswer()
        // Typing is done; hand keys back to the review shortcuts.
        isTypingAnswer = false
        isFocused = true
    }

    private func answer(_ rating: Rating) {
        session.answer(rating: rating)
        isFocused = true
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        // Let the typed-answer field keep its keystrokes.
        if isTypingAnswer { return .ignored }
        switch press.key {
        case .escape:
            onExit()
            return .handled
        case .space, .return:
            if session.isFinished { return .ignored }
            session.showAnswer ? answer(.good) : reveal()
            return .handled
        default:
            break
        }
        switch press.characters.lowercased() {
        case "r" where press.modifiers.isEmpty:
            replayRequest += 1
            return .handled
        case "z" where press.modifiers.isEmpty:
            session.undo()
            return .handled
        case "1", "2", "3", "4":
            guard session.showAnswer,
                  let value = Int16(press.characters),
                  let rating = Rating(rawValue: value)
            else { return .ignored }
            answer(rating)
            return .handled
        default:
            return .ignored
        }
    }
}

/// Holds the last card page built. The review view redraws on every keystroke
/// in the typed-answer field and on every answer-button state change; the page
/// is only rebuilt when something it shows changes.
@MainActor
private final class CardDocumentCache {
    private struct Key: Equatable {
        let cardHTML: String
        let questionHTML: String?
        let css: String
        let ordinal: UInt32
        let isDarkMode: Bool
        let colors: MacCardDocument.CardColors
        let autoplay: Bool
    }

    private var key: Key?
    private var cached = ""

    func document(
        cardHTML: String,
        questionHTML: String?,
        css: String,
        ordinal: UInt32,
        isDarkMode: Bool,
        colors: MacCardDocument.CardColors,
        autoplay: Bool
    ) -> String {
        let key = Key(
            cardHTML: cardHTML,
            questionHTML: questionHTML,
            css: css,
            ordinal: ordinal,
            isDarkMode: isDarkMode,
            colors: colors,
            autoplay: autoplay
        )
        guard key != self.key else { return cached }
        self.key = key
        cached = MacCardDocument.html(
            cardHTML: cardHTML,
            css: css,
            ordinal: ordinal,
            isDarkMode: isDarkMode,
            colors: colors,
            autoplay: autoplay,
            skippingAutoplayOf: questionHTML.map(CardText.soundFilenames(in:)) ?? []
        )
        return cached
    }
}
