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
/// R replays the audio; Z or ⌘Z undoes; Escape leaves. The card actions use
/// Anki's keys too: E edits, I shows Card Info, * marks, - and = bury, @ and
/// ! suspend, ⌘1–⌘7 flag, ⌘⇧D sets the due date, ⌘⌥N forgets, ⌘⌫ deletes.
struct MacReviewView: View {
    let deck: DeckInfo
    let onExit: () -> Void

    @State private var session: ReviewSession
    @State private var replayRequest = 0
    @State private var documentCache = CardDocumentCache()
    /// The collection's review preferences (remaining counts, timebox).
    @State private var preferences: CollectionPreferences?
    @State private var timeboxReport: String?
    @State private var actions = MacStudyCardActions()
    @State private var sheet: ReviewSheet?
    @State private var isConfirmingDeletion = false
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
        // The Mac shows the head card and prefetches the next; a card action
        // that takes cards out of study re-gathers, so 2 is enough.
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
                flagMenu
            }
            ToolbarItem {
                moreMenu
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
        .task(id: session.currentCardId) {
            await actions.load(cardID: session.currentCardId, note: session.currentNote)
        }
        .sheet(item: $sheet, onDismiss: { isFocused = true }) { sheet in
            switch sheet {
            case .edit(let noteID):
                ReviewNoteEditorSheet(noteID: noteID) {
                    Task {
                        await session.refreshAfterEdit()
                        await actions.load(cardID: session.currentCardId, note: session.currentNote)
                    }
                }
            case .info(let cardID):
                MacCardInfoView(cardID: cardID)
            case .dueDate(let cardID):
                MacSetDueDateSheet(cardCount: 1) { days in
                    perform { await actions.setDueDate(cardID, days: days) }
                }
            }
        }
        .confirmationDialog("Delete this note?", isPresented: $isConfirmingDeletion, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let noteID = session.currentNote?.id else { return }
                perform { await actions.deleteNote(noteID) }
            }
        } message: {
            Text("All of its cards and their review history are deleted.")
        }
        .alert(
            "Couldn't Change Card",
            isPresented: Binding(
                get: { actions.error != nil },
                set: { if !$0 { actions.error = nil } }
            )
        ) {
            Button("OK") { isFocused = true }
        } message: {
            Text(actions.error ?? "")
        }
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

    // MARK: - Card actions

    enum ReviewSheet: Identifiable {
        case edit(NoteID)
        case info(CardID)
        case dueDate(CardID)

        var id: String {
            switch self {
            case .edit(let id): "edit-\(id.rawValue)"
            case .info(let id): "info-\(id.rawValue)"
            case .dueDate(let id): "due-\(id.rawValue)"
            }
        }
    }

    private var hasCard: Bool {
        session.currentCardId != nil && !session.isFinished && session.startError == nil
    }

    private var flagMenu: some View {
        Menu {
            ForEach(MacFlag.allCases) { flag in
                Button {
                    toggleFlag(flag)
                } label: {
                    Label {
                        Text(flag.title) + Text(verbatim: "  ⌘\(flag.rawValue)")
                    } icon: {
                        Image(systemName: actions.flag == flag.rawValue ? "flag.fill" : "flag")
                    }
                }
            }
            Divider()
            Button("Remove Flag") {
                guard let id = session.currentCardId else { return }
                Task { await actions.clearFlag(cardID: id) }
            }
            .disabled(actions.flag == 0)
        } label: {
            Label("Flag", systemImage: actions.flag == 0 ? "flag" : "flag.fill")
                .foregroundStyle(MacFlag(rawValue: actions.flag)?.color ?? .primary)
        }
        .disabled(!hasCard)
        .help("Flag this card (⌘1–⌘7)")
    }

    private var moreMenu: some View {
        Menu {
            Button(shortcut: "E", "Edit Note", systemImage: "pencil") { edit() }
            Button(shortcut: "I", "Card Info", systemImage: "info.circle") { showInfo() }
            Button(shortcut: "*", actions.isMarked ? "Unmark Note" : "Mark Note", systemImage: actions.isMarked ? "star.slash" : "star") {
                toggleMark()
            }
            Divider()
            Button(shortcut: "-", "Bury Card", systemImage: "eye.slash") { buryCard() }
            Button(shortcut: "=", "Bury Note", systemImage: "eye.slash.fill") { buryNote() }
            Button(shortcut: "@", "Suspend Card", systemImage: "pause.circle") { suspendCard() }
            Button(shortcut: "!", "Suspend Note", systemImage: "pause.circle.fill") { suspendNote() }
            Divider()
            Button(shortcut: "⌘⇧D", "Set Due Date…", systemImage: "calendar") { setDueDate() }
            Button(shortcut: "⌘⌥N", "Forget Card", systemImage: "arrow.counterclockwise") { forget() }
            Divider()
            Button(shortcut: "⌘⌫", "Delete Note…", systemImage: "trash", role: .destructive) {
                isConfirmingDeletion = true
            }
        } label: {
            Label("More", systemImage: actions.isMarked ? "star.fill" : "ellipsis.circle")
        }
        .disabled(!hasCard)
        .help("Edit, bury, suspend or inspect this card")
    }

    /// Runs an action that may take the card out of study, then moves on.
    private func perform(_ action: @escaping () async -> Bool) {
        Task {
            if await action() { session.requeueAfterCardRemoval() }
            isFocused = true
        }
    }

    private func edit() {
        guard let id = session.currentNote?.id else { return }
        sheet = .edit(id)
    }

    private func showInfo() {
        guard let id = session.currentCardId else { return }
        sheet = .info(id)
    }

    private func setDueDate() {
        guard let id = session.currentCardId else { return }
        sheet = .dueDate(id)
    }

    private func toggleFlag(_ flag: MacFlag) {
        guard let id = session.currentCardId else { return }
        Task { await actions.toggleFlag(flag, cardID: id) }
    }

    private func toggleMark() {
        guard let id = session.currentNote?.id else { return }
        Task { await actions.toggleMark(noteID: id) }
    }

    private func buryCard() {
        guard let id = session.currentCardId else { return }
        perform { await actions.buryCard(id) }
    }

    private func buryNote() {
        guard let id = session.currentNote?.id else { return }
        perform { await actions.buryNote(id) }
    }

    private func suspendCard() {
        guard let id = session.currentCardId else { return }
        perform { await actions.suspendCard(id) }
    }

    private func suspendNote() {
        guard let id = session.currentNote?.id else { return }
        perform { await actions.suspendNote(id) }
    }

    private func forget() {
        guard let id = session.currentCardId else { return }
        perform { await actions.forget(id) }
    }

    /// Desktop Anki's card keys. Returns nil when the key isn't one of them.
    private func handleCardKey(_ press: KeyPress) -> KeyPress.Result? {
        guard hasCard, !session.isAdvancing else { return nil }
        let modifiers = press.modifiers.subtracting(.numericPad)
        if press.key == .delete, modifiers == .command {
            isConfirmingDeletion = true
            return .handled
        }
        let character = press.characters.lowercased()
        if modifiers == .command, let value = UInt32(character), let flag = MacFlag(rawValue: value) {
            toggleFlag(flag)
            return .handled
        }
        if modifiers == [.command, .shift], press.key.character.lowercased() == "d" || character == "d" {
            setDueDate()
            return .handled
        }
        if modifiers == [.command, .option], press.key.character.lowercased() == "n" {
            forget()
            return .handled
        }
        // The rest are plain keys; shifted symbols (*, @, !) come with Shift.
        guard modifiers.isEmpty || modifiers == .shift else { return nil }
        switch press.characters {
        case "e": edit()
        case "i": showInfo()
        case "*": toggleMark()
        case "-": buryCard()
        case "=": buryNote()
        case "@": suspendCard()
        case "!": suspendNote()
        default: return nil
        }
        return .handled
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
        if let result = handleCardKey(press) { return result }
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
            guard session.showAnswer, press.modifiers.subtracting(.numericPad).isEmpty,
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

/// The review's Edit Note sheet: the browser's editor, with a Done button.
private struct ReviewNoteEditorSheet: View {
    let noteID: NoteID
    let onSaved: () -> Void
    @State private var changeSource = ChangeSource()
    @Environment(\.dismiss) private var dismiss

    /// Stands for this sheet in change notices, so the main window reloads
    /// its counts but the review refreshes the card itself.
    private final class ChangeSource {}

    var body: some View {
        VStack(spacing: 0) {
            // Closing the sheet keeps the edits, as Anki's editor does.
            MacNoteEditor(noteID: noteID, deckNames: [:], changeSource: changeSource, savesOnClose: true, onSaved: onSaved)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 620)
    }
}

private extension Button where Label == SwiftUI.Label<Text, Image> {
    /// A menu item that shows its keyboard key after the title.
    init(
        shortcut: String,
        _ title: LocalizedStringKey,
        systemImage: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(role: role, action: action) {
            SwiftUI.Label {
                Text(title) + Text(verbatim: "  \(shortcut)")
            } icon: {
                Image(systemName: systemImage)
            }
        }
    }
}
