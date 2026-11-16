//
//  MacReviewView.swift
//  MacFeature
//

import AnkiKit
import AppCore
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
    @AppStorage(MacPreferences.autoplayAudio, store: AppGroup.defaults) private var autoplayAudio = true
    @AppStorage(ReviewPreferences.Keys.showNextReviewTime, store: AppGroup.defaults) private var showIntervals = true
    @FocusState private var isFocused: Bool
    @FocusState private var isTypingAnswer: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.palette) private var palette

    init(deck: DeckInfo, onExit: @escaping () -> Void) {
        self.deck = deck
        self.onExit = onExit
        _session = State(initialValue: ReviewSession(deckId: deck.id))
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
    }

    // MARK: - Card

    private var document: String {
        let html = session.showAnswer ? session.backHTML : session.frontHTML
        return MacCardDocument.html(
            cardHTML: html,
            css: session.cardCSS,
            ordinal: session.currentCardOrdinal,
            isDarkMode: colorScheme == .dark,
            autoplay: autoplayAudio,
            skippingAutoplayOf: session.showAnswer ? CardText.soundFilenames(in: session.frontHTML) : []
        )
    }

    private var remainingSubtitle: String {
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
