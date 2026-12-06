//
//  MacNoteEditor.swift
//  MacFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Observation
import os
import SwiftUI

private let logger = Logger.kanki("NoteEditor")

/// The browser's editor for one note: its fields, its tags, and which decks
/// its cards are in.
struct MacNoteEditor: View {
    /// Full deck names by id, to say where the note's cards are.
    let deckNames: [DeckID: String]
    /// Called after a save, so the browser can refresh the row.
    let onSaved: () -> Void
    /// Saves pending edits when the editor goes away (the review's sheet).
    var savesOnClose = false

    @State private var model: MacNoteEditorModel

    /// `changeSource` is the window model that refreshes itself after a save
    /// (through `onSaved`), so the change notice tells only the other windows.
    init(
        noteID: NoteID,
        deckNames: [DeckID: String],
        changeSource: AnyObject,
        savesOnClose: Bool = false,
        onSaved: @escaping () -> Void
    ) {
        self.deckNames = deckNames
        self.savesOnClose = savesOnClose
        self.onSaved = onSaved
        _model = State(initialValue: MacNoteEditorModel(noteID: noteID, changeSource: changeSource))
    }

    var body: some View {
        Group {
            if let error = model.loadError {
                ContentUnavailableView {
                    Label("Couldn't Load Note", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                }
            } else if model.isLoaded {
                editor
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 300)
        .task { await model.load() }
        .onDisappear {
            guard savesOnClose, model.hasChanges else { return }
            let model = model
            let onSaved = onSaved
            Task { if await model.save() { onSaved() } }
        }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    ForEach(Array(model.fieldNames.enumerated()), id: \.offset) { index, name in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name)
                                .font(.headline)
                            FieldEditor(text: $model[fieldAt: index], noteText: { model.allFieldText })
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tags")
                            .font(.headline)
                        TextField("Tags", text: $model.tags, prompt: Text("Separated by spaces"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(16)
            }
            Divider()
            HStack {
                if let error = model.saveError {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .lineLimit(2)
                } else if model.justSaved {
                    Label("Saved", systemImage: "checkmark.circle.fill")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Revert") { model.revert() }
                    .disabled(!model.hasChanges || model.isSaving)
                Button("Save") {
                    Task {
                        if await model.save() { onSaved() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!model.hasChanges || model.isSaving)
                .help("Save changes (⌘S)")
            }
            .padding(12)
        }
    }

    /// Note type and where the cards are, with subdecks shown as paths.
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !model.notetypeName.isEmpty {
                Label(model.notetypeName, systemImage: "doc.text")
                    .font(.callout)
            }
            let decks = model.deckIDs.compactMap { deckNames[$0] }.map(DeckPath.display)
            if !decks.isEmpty {
                Label {
                    Text("\(model.cardCount) cards in \(decks.formatted(.list(type: .and)))")
                } icon: {
                    Image(systemName: "rectangle.stack")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Model

@Observable @MainActor
final class MacNoteEditorModel {
    let noteID: NoteID

    private(set) var fieldNames: [String] = []
    private(set) var fieldValues: [String] = []
    var tags = ""
    private(set) var notetypeName = ""
    private(set) var cardCount = 0
    /// The decks the note's cards are in, in first-card order.
    private(set) var deckIDs: [DeckID] = []

    private(set) var isLoaded = false
    private(set) var isSaving = false
    private(set) var justSaved = false
    private(set) var loadError: String?
    private(set) var saveError: String?

    /// The note as last loaded or saved.
    private var note: NoteRecord?
    /// Each field as stored (HTML), and as first shown in the editor.
    private var storedFields: [String] = []
    private var originalValues: [String] = []
    private var originalTags = ""

    @ObservationIgnored @Dependency(\.noteClient) private var noteClient
    @ObservationIgnored @Dependency(\.cardClient) private var cardClient
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService

    @ObservationIgnored private weak var changeSource: AnyObject?

    init(noteID: NoteID, changeSource: AnyObject?) {
        self.noteID = noteID
        self.changeSource = changeSource
    }

    subscript(fieldAt index: Int) -> String {
        get { fieldValues.indices.contains(index) ? fieldValues[index] : "" }
        set {
            guard fieldValues.indices.contains(index) else { return }
            fieldValues[index] = newValue
            justSaved = false
        }
    }

    /// Every field, for numbering clozes across the note.
    var allFieldText: String { fieldValues.joined(separator: "\n") }

    var hasChanges: Bool {
        fieldValues != originalValues || normalizedTags(tags) != normalizedTags(originalTags)
    }

    func load() async {
        do {
            guard let note = try await noteClient.fetch(noteID) else {
                loadError = String(localized: "This note no longer exists.")
                return
            }
            let service = notetypesService
            let mid = note.mid
            let notetype = try await backendOffload { try service.getNotetype(mid) }
            let cards = (try? await cardClient.fetchByNote(noteID)) ?? []

            var fields = note.flds
                .split(separator: "\u{1f}", omittingEmptySubsequences: false)
                .map(String.init)
            while fields.count < notetype.fieldNames.count { fields.append("") }

            self.note = note
            notetypeName = notetype.name
            fieldNames = notetype.fieldNames
            storedFields = fields
            originalValues = fields.map(FieldText.editable)
            fieldValues = originalValues
            originalTags = note.tags.trimmingCharacters(in: .whitespaces)
            tags = originalTags
            cardCount = cards.count
            var seen = Set<DeckID>()
            deckIDs = cards.map(\.did).filter { seen.insert($0).inserted }
            isLoaded = true
        } catch {
            logger.error("Note load failed: \(error)")
            loadError = error.localizedDescription
        }
    }

    func revert() {
        fieldValues = originalValues
        tags = originalTags
        saveError = nil
    }

    /// Writes the fields the user changed. A field left alone keeps its
    /// stored HTML byte for byte, whatever the editor's line-break handling.
    func save() async -> Bool {
        guard var updated = note, hasChanges else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        let fields = fieldValues.indices.map { index in
            fieldValues[index] == originalValues[index] && storedFields.indices.contains(index)
                ? storedFields[index]
                : FieldText.html(fieldValues[index])
        }
        updated.flds = fields.joined(separator: "\u{1f}")
        updated.tags = " \(normalizedTags(tags)) "
        do {
            // The engine recomputes the sort field and checksum on update.
            try await noteClient.save(updated)
            note = updated
            storedFields = fields
            originalValues = fieldValues
            originalTags = normalizedTags(tags)
            tags = originalTags
            justSaved = true
            MacCoordinator.shared.collectionDidChange(by: changeSource)
            return true
        } catch {
            logger.error("Note save failed: \(error)")
            saveError = String(localized: "Couldn't save: \(error.localizedDescription)")
            return false
        }
    }

    private func normalizedTags(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
