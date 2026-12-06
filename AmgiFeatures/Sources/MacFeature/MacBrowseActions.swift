//
//  MacBrowseActions.swift
//  MacFeature
//
//  Desktop Anki's browser actions on the selected notes: tags, marking,
//  decks, suspending, flags, rescheduling, find and replace, card info.
//

import AnkiClients
import AnkiKit
import SwiftUI

/// The sheets the browser's actions open.
enum BrowseSheet: Identifiable {
    case addTags(Set<NoteID>)
    case removeTags(Set<NoteID>)
    case changeDeck(Set<NoteID>)
    case setDueDate(Set<NoteID>)
    case findReplace(Set<NoteID>)
    case info(CardID)
    case renameTag(String)

    var id: String {
        switch self {
        case .addTags: "add-tags"
        case .removeTags: "remove-tags"
        case .changeDeck: "change-deck"
        case .setDueDate: "due-date"
        case .findReplace: "find-replace"
        case .info(let id): "info-\(id.rawValue)"
        case .renameTag(let tag): "rename-\(tag)"
        }
    }
}

extension MacBrowseModel {
    /// "nid:1,2,3", the search for exactly these notes.
    static func search(for notes: Set<NoteID>) -> String {
        "nid:" + notes.map { String($0.rawValue) }.joined(separator: ",")
    }

    func cardIDs(of notes: Set<NoteID>) async throws -> [CardID] {
        guard !notes.isEmpty else { return [] }
        return try await cardClient.searchIDs(Self.search(for: notes))
    }

    /// Runs a bulk action, then shows its effect and tells the other windows.
    func perform(_ body: () async throws -> Void) async {
        do {
            try await body()
            actionError = nil
        } catch {
            actionError = error.localizedDescription
        }
        await search(debounce: .zero)
        await reloadTags()
        MacCoordinator.shared.collectionDidChange(by: self)
    }

    /// Suspends the notes' cards, or unsuspends them when all already are.
    func toggleSuspend(_ notes: Set<NoteID>) async {
        await perform {
            let cards = try await cardIDs(of: notes)
            let suspended = try await cardClient.searchIDs("\(Self.search(for: notes)) is:suspended")
            if !cards.isEmpty && suspended.count == cards.count {
                try await cardClient.restoreCards(cards)
            } else {
                try await cardClient.suspendCards(cards)
            }
        }
    }

    /// Marks the notes, or unmarks them when all already are.
    func toggleMark(_ notes: Set<NoteID>) async {
        await perform {
            let marked = try await noteClient.searchAll("\(Self.search(for: notes)) tag:marked", nil)
            let ids = Array(notes)
            if marked.count == notes.count {
                try await tagClient.removeTagFromNotes(MacStudyCardActions.markedTag, ids)
            } else {
                try await tagClient.addTagToNotes(MacStudyCardActions.markedTag, ids)
            }
        }
    }

    /// Sets a flag on every card of the notes; 0 clears it.
    func flag(_ notes: Set<NoteID>, _ value: UInt32) async {
        await perform { try await cardClient.flagCards(try await cardIDs(of: notes), value) }
    }

    /// Makes the notes' cards new again (Anki's Forget).
    func forget(_ notes: Set<NoteID>) async {
        await perform { try await cardClient.forgetCards(try await cardIDs(of: notes)) }
    }

    func setDueDate(_ notes: Set<NoteID>, days: String) async {
        await perform { try await cardClient.setDueDateCards(try await cardIDs(of: notes), days) }
    }

    func changeDeck(_ notes: Set<NoteID>, to deck: DeckID) async {
        await perform { try await cardClient.setDeck(try await cardIDs(of: notes), deck) }
        await loadSidebar()
    }

    /// Adds or removes space-separated tags.
    func editTags(_ notes: Set<NoteID>, tags: String, adding: Bool) async {
        let names = tags.split(whereSeparator: \.isWhitespace).map(String.init)
        await perform {
            for name in names {
                if adding {
                    try await tagClient.addTagToNotes(name, Array(notes))
                } else {
                    try await tagClient.removeTagFromNotes(name, Array(notes))
                }
            }
        }
    }

    func renameTag(_ old: String, to new: String) async {
        await perform { try await tagClient.renameTag(old, new) }
        if filter == .tag(old) { filter = .tag(new) }
    }

    func deleteTag(_ tag: String) async {
        await perform { try await tagClient.removeTag(tag) }
        if filter == .tag(tag) { filter = .all }
    }

    func clearUnusedTags() async {
        await perform { _ = try await tagClient.clearUnusedTags() }
    }

    /// Replaces text in the notes' fields; an empty field name means all.
    func findAndReplace(
        _ notes: Set<NoteID>, find: String, replace: String,
        regex: Bool, matchCase: Bool, field: String
    ) async -> Int? {
        var count: Int?
        await perform {
            count = try await noteClient.findAndReplace(Array(notes), find, replace, regex, matchCase, field)
        }
        return count
    }

    func showInfo(_ notes: Set<NoteID>) async {
        guard notes.count == 1, let card = try? await cardIDs(of: notes).first else { return }
        sheet = .info(card)
    }
}

// MARK: - Menu items

/// The browser's actions, for the Notes menu and the table's context menu.
/// Shortcuts are desktop Anki's, with ⌘ for Ctrl.
struct MacBrowseActionItems: View {
    let model: MacBrowseModel
    let targets: Set<NoteID>
    /// The menu bar's copy carries the keyboard shortcuts.
    var showsShortcuts = false

    var body: some View {
        Group {
            Button("Add Tags…") { model.sheet = .addTags(targets) }
                .shortcut("a", [.command, .shift], if: showsShortcuts)
            Button("Remove Tags…") { model.sheet = .removeTags(targets) }
                .shortcut("a", [.command, .option, .shift], if: showsShortcuts)
            Button("Toggle Mark") { Task { await model.toggleMark(targets) } }
                .shortcut("k", .command, if: showsShortcuts)
            Divider()
            Button("Change Deck…") { model.sheet = .changeDeck(targets) }
                .shortcut("d", .command, if: showsShortcuts)
            Button("Toggle Suspend") { Task { await model.toggleSuspend(targets) } }
                .shortcut("j", .command, if: showsShortcuts)
            Menu("Flag") {
                ForEach(MacFlag.allCases) { flag in
                    Button {
                        Task { await model.flag(targets, flag.rawValue) }
                    } label: {
                        Label {
                            Text(flag.title)
                        } icon: {
                            Image(systemName: "flag.fill").foregroundStyle(flag.color)
                        }
                    }
                    .shortcut(flag.shortcut, .command, if: showsShortcuts)
                }
                Divider()
                Button("Remove Flag") { Task { await model.flag(targets, 0) } }
            }
            Button("Forget…") { Task { await model.forget(targets) } }
                .shortcut("n", [.command, .option], if: showsShortcuts)
            Button("Set Due Date…") { model.sheet = .setDueDate(targets) }
                .shortcut("d", [.command, .shift], if: showsShortcuts)
            Button("Card Info") { Task { await model.showInfo(targets) } }
                .shortcut("i", [.command, .option], if: showsShortcuts)
                .disabled(targets.count != 1)
            Divider()
            Button("Find and Replace…") { model.sheet = .findReplace(targets) }
                .shortcut("f", [.command, .option], if: showsShortcuts)
        }
        .disabled(targets.isEmpty)
    }
}

private extension View {
    @ViewBuilder
    func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers, if enabled: Bool) -> some View {
        if enabled { keyboardShortcut(key, modifiers: modifiers) } else { self }
    }
}

// MARK: - Sheets

/// Presents the browser's action sheets and its error alert.
struct MacBrowseActionSheets: ViewModifier {
    @Bindable var model: MacBrowseModel

    func body(content: Content) -> some View {
        content
            .sheet(item: $model.sheet) { sheet in
                switch sheet {
                case .addTags(let notes):
                    TextEntrySheet(title: "Add Tags", prompt: "Tags separated by spaces", action: "Add", suggestions: model.tags) { text in
                        Task { await model.editTags(notes, tags: text, adding: true) }
                    }
                case .removeTags(let notes):
                    TextEntrySheet(title: "Remove Tags", prompt: "Tags separated by spaces", action: "Remove", suggestions: model.tags) { text in
                        Task { await model.editTags(notes, tags: text, adding: false) }
                    }
                case .renameTag(let tag):
                    TextEntrySheet(title: "Rename Tag", prompt: "New name", action: "Rename", initial: tag) { text in
                        Task { await model.renameTag(tag, to: text.trimmingCharacters(in: .whitespaces)) }
                    }
                case .changeDeck(let notes):
                    ChangeDeckSheet(decks: model.tree.pickerItems()) { deck in
                        Task { await model.changeDeck(notes, to: deck) }
                    }
                case .setDueDate(let notes):
                    MacSetDueDateSheet(cardCount: notes.count) { days in
                        Task { await model.setDueDate(notes, days: days) }
                    }
                case .findReplace(let notes):
                    FindReplaceSheet(model: model, notes: notes)
                case .info(let card):
                    MacCardInfoView(cardID: card)
                }
            }
            .alert(
                "Couldn't Change Notes",
                isPresented: Binding(
                    get: { model.actionError != nil },
                    set: { if !$0 { model.actionError = nil } }
                )
            ) {
                Button("OK") {}
            } message: {
                Text(model.actionError ?? "")
            }
    }
}

/// One line of text and a button: tags to add or remove, a new tag name.
private struct TextEntrySheet: View {
    let title: LocalizedStringKey
    let prompt: LocalizedStringKey
    let action: LocalizedStringKey
    var initial = ""
    var suggestions: [String] = []
    let onDone: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField(prompt, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(done)
            if !matches.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(matches, id: \.self) { tag in
                            Button(tag) { complete(with: tag) }
                                .controlSize(.small)
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(action, action: done)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear { text = initial }
    }

    /// Existing tags that start like the word being typed.
    private var matches: [String] {
        guard let word = text.split(separator: " ", omittingEmptySubsequences: false).last, !word.isEmpty else { return [] }
        return suggestions.filter { $0.lowercased().hasPrefix(word.lowercased()) && $0 != String(word) }.prefix(12).map { $0 }
    }

    private func complete(with tag: String) {
        var words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        words[words.count - 1] = tag
        text = words.joined(separator: " ") + " "
    }

    private func done() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        onDone(text)
        dismiss()
    }
}

private struct ChangeDeckSheet: View {
    let decks: [DeckPickerItem]
    let onDone: (DeckID) -> Void
    @State private var deck: DeckID?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Change Deck").font(.headline)
            Picker("Move cards to", selection: $deck) {
                Text("Choose a deck").tag(DeckID?.none)
                ForEach(decks) { item in
                    Text(verbatim: String(repeating: "    ", count: item.depth) + item.leaf)
                        .tag(DeckID?.some(item.id))
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Move") {
                    if let deck { onDone(deck) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(deck == nil)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

private struct FindReplaceSheet: View {
    let model: MacBrowseModel
    let notes: Set<NoteID>
    @State private var find = ""
    @State private var replace = ""
    @State private var field = ""
    @State private var fields: [String] = []
    @State private var onlySelected = true
    @State private var regex = false
    @State private var matchCase = false
    @State private var result: Int?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField("Find", text: $find)
                TextField("Replace with", text: $replace)
                Picker("In", selection: $field) {
                    Text("All fields").tag("")
                    ForEach(fields, id: \.self) { Text(verbatim: $0).tag($0) }
                }
                Toggle("Selected notes only", isOn: $onlySelected)
                Toggle("Treat input as regular expression", isOn: $regex)
                Toggle("Match case", isOn: $matchCase)
                if let result {
                    Label("\(result) notes updated.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button(result == nil ? "Cancel" : "Done", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Replace") {
                    Task {
                        isWorking = true
                        result = await model.findAndReplace(
                            onlySelected ? notes : [], find: find, replace: replace,
                            regex: regex, matchCase: matchCase, field: field
                        )
                        isWorking = false
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(find.isEmpty || isWorking)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 460)
        .task {
            fields = (try? await model.noteClient.fieldNamesForNotes(Array(notes))) ?? []
        }
    }
}

extension FocusedValues {
    @Entry var macBrowseModel: MacBrowseModel?
}
