//
//  MacAddCardsWindow.swift
//  MacFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Observation
import os
public import SwiftUI

private let logger = Logger.kanki("AddCards")

/// Desktop Anki's Add window: pick a note type and a deck, fill the fields,
/// press ⌘↩. The window stays open for the next note, as in Anki.
public struct MacAddCardsWindow: View {
    @State private var model = MacAddCardsModel()
    @FocusState private var focusedField: Int?
    private let coordinator = MacCoordinator.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            pickers
            Divider()
            if model.fieldNames.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                fields
            }
            Divider()
            bottomBar
        }
        .frame(minWidth: 520, minHeight: 480)
        .task {
            await model.load(preferredDeck: coordinator.addCardsRequest?.deckID)
            focusedField = 0
        }
        .onChange(of: coordinator.addCardsRequest) { _, request in
            if let request { model.selectDeck(request.deckID) }
        }
        .onChange(of: coordinator.lastChange) { _, change in
            guard let change, change.isExternal(to: model) else { return }
            Task { await model.reloadDecks() }
        }
    }

    // MARK: - Pickers

    private var pickers: some View {
        HStack(spacing: 16) {
            Picker("Type", selection: $model.selectedNotetypeID) {
                ForEach(model.notetypes) { notetype in
                    Text(notetype.name).tag(Optional(notetype.id))
                }
            }
            .onChange(of: model.selectedNotetypeID) {
                Task { await model.loadFields() }
            }
            Picker("Deck", selection: $model.selectedDeckID) {
                ForEach(model.deckItems) { item in
                    Text(item.display).tag(Optional(item.id))
                }
            }
        }
        .padding(16)
    }

    // MARK: - Fields

    private var fields: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(model.fieldNames.enumerated()), id: \.offset) { index, name in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name)
                            .font(.headline)
                        FieldEditor(
                            text: $model[fieldAt: index],
                            noteText: { model.allFieldText },
                            // Back to the first field after each note is added.
                            focusToken: index == 0 ? model.addedCount : nil
                        )
                        .focused($focusedField, equals: index)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tags")
                        .font(.headline)
                    TextField("Tags", text: $model.tags, prompt: Text("Separated by spaces"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                }
                Text("Fields accept HTML. ⌘⇧C makes a cloze (⌥ keeps the same number), ⌘B ⌘I ⌘U format the selection, and pasted or dropped images and sounds are added to the media folder.")
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
        }
    }

    // MARK: - Bottom bar

    private var bottomBar: some View {
        HStack {
            if let error = model.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            } else if let status = model.status {
                Label(status, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                Task {
                    if await model.add() { focusedField = 0 }
                }
            } label: {
                Text("Add")
                    .frame(minWidth: 80)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!model.canAdd)
            .help("Add the note (⌘↩)")
        }
        .font(.callout)
        .padding(16)
    }
}

/// A multi-line field with a text-field look.
/// Field text as the editors show it, and as Anki stores it. Line breaks
/// are `<br>` in a note and newlines in the editor.
enum FieldText {
    /// Every spelling of a line break: `<br>`, `<br/>`, `<br />`, `<BR>`.
    static func editable(_ html: String) -> String {
        html.replacing(#/<br\s*/?>/#.ignoresCase(), with: "\n")
    }

    static func html(_ text: String) -> String {
        // "\r\n" is a single Character in Swift, so it is matched on its own.
        text.replacing("\r\n", with: "<br>").replacing("\n", with: "<br>")
    }
}

// MARK: - Model

@Observable @MainActor
final class MacAddCardsModel {
    private(set) var notetypes: [NotetypeNameId] = []
    private(set) var deckItems: [DeckPickerItem] = []
    var selectedNotetypeID: NotetypeID?
    var selectedDeckID: DeckID?
    private(set) var fieldNames: [String] = []
    private(set) var fieldValues: [String] = []
    var tags = ""
    private(set) var isSaving = false
    private(set) var status: String?
    private(set) var errorMessage: String?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService
    @ObservationIgnored @Dependency(\.notesService) private var notesService
    private(set) var addedCount = 0

    private static let lastNotetypeKey = "mac_add_last_notetype_id"
    private static let lastDeckKey = "mac_add_last_deck_id"

    subscript(fieldAt index: Int) -> String {
        get { fieldValues.indices.contains(index) ? fieldValues[index] : "" }
        set { if fieldValues.indices.contains(index) { fieldValues[index] = newValue } }
    }

    var canAdd: Bool {
        !isSaving && selectedDeckID != nil && selectedNotetypeID != nil && !fieldValues.isEmpty
    }

    func load(preferredDeck: DeckID?) async {
        await reloadDecks()
        let defaults = UserDefaults.standard
        let lastDeck = DeckID(Int64(defaults.integer(forKey: Self.lastDeckKey)))
        selectDeck(preferredDeck ?? lastDeck)

        do {
            let service = notetypesService
            let pairs = try await backendOffload { try service.getNotetypeNames() }
            notetypes = pairs.map { NotetypeNameId(id: $0.id, name: $0.name) }
        } catch {
            logger.error("Note types load failed: \(error)")
            errorMessage = String(localized: "Couldn't load note types: \(error.localizedDescription)")
            return
        }
        let lastNotetype = NotetypeID(Int64(defaults.integer(forKey: Self.lastNotetypeKey)))
        selectedNotetypeID = notetypes.first { $0.id == lastNotetype }?.id ?? notetypes.first?.id
        await loadFields()
    }

    func reloadDecks() async {
        do {
            deckItems = try await deckClient.fetchTree().pickerItems()
        } catch {
            logger.error("Deck load failed: \(error)")
        }
        if let selectedDeckID, !deckItems.contains(where: { $0.id == selectedDeckID }) {
            self.selectedDeckID = deckItems.first?.id
        }
    }

    /// Switches to `id`, or to the first deck when it doesn't exist.
    func selectDeck(_ id: DeckID) {
        selectedDeckID = deckItems.contains { $0.id == id } ? id : deckItems.first?.id
    }

    /// Loads the selected note type's fields, keeping what was typed in
    /// fields whose names the new type shares.
    func loadFields() async {
        guard let id = selectedNotetypeID else { return }
        do {
            let service = notetypesService
            let notetype = try await backendOffload { try service.getNotetype(id) }
            guard selectedNotetypeID == id else { return }
            let previous = Dictionary(zip(fieldNames, fieldValues), uniquingKeysWith: { first, _ in first })
            fieldNames = notetype.fieldNames
            fieldValues = fieldNames.map { previous[$0] ?? "" }
            UserDefaults.standard.set(Int(id.rawValue), forKey: Self.lastNotetypeKey)
        } catch {
            logger.error("Fields load failed: \(error)")
            errorMessage = String(localized: "Couldn't load the note type: \(error.localizedDescription)")
        }
    }

    /// Adds the note and clears the fields for the next one. Tags, note type
    /// and deck stay, as in Anki.
    /// Every field, for numbering clozes across the note.
    var allFieldText: String { fieldValues.joined(separator: "\n") }

    func add() async -> Bool {
        guard canAdd, let deckID = selectedDeckID, let notetypeID = selectedNotetypeID else { return false }
        errorMessage = nil
        guard let first = fieldValues.first,
              !first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            errorMessage = String(localized: "The first field is empty.")
            return false
        }
        isSaving = true
        defer { isSaving = false }

        let notes = notesService
        let fields = fieldValues.map(FieldText.html)
        let tagList = tags.split(whereSeparator: \.isWhitespace).map(String.init)
        do {
            try await backendOffload {
                var note = try notes.newNote(notetypeID)
                note.fields = fields
                note.tags = tagList
                try notes.addNote(note, deckID)
            }
        } catch {
            logger.error("Add note failed: \(error)")
            errorMessage = String(localized: "Couldn't add the note: \(error.localizedDescription)")
            return false
        }
        addedCount += 1
        UserDefaults.standard.set(Int(deckID.rawValue), forKey: Self.lastDeckKey)
        let deck = deckItems.first { $0.id == deckID }?.display ?? ""
        status = addedCount == 1
            ? String(localized: "Added to \(deck).")
            : String(localized: "Added to \(deck). \(addedCount) notes added.")
        fieldValues = fieldValues.map { _ in "" }
        MacCoordinator.shared.collectionDidChange(by: self)
        return true
    }
}
