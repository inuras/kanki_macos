//
//  MacBrowseWindow.swift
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

private let logger = Logger.kanki("Browse")

/// Desktop Anki's browser: filters on the left, the matching notes in a
/// table, the selected note's editor on the right. The search field takes
/// Anki's search syntax (`dog`, `front:dog`, `tag:verb`, `is:due`, …).
public struct MacBrowseWindow: View {
    @State private var model = MacBrowseModel()
    @Environment(\.openWindow) private var openWindow
    private let coordinator = MacCoordinator.shared

    public init() {}

    public var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 360)
        } content: {
            table
                .navigationSplitViewColumnWidth(min: 380, ideal: 560)
        } detail: {
            detail
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Search (Anki syntax)")
        .navigationTitle("Browse")
        .navigationSubtitle(model.subtitle)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Cards", systemImage: "plus") {
                    openWindow(id: MacWindowID.addCards)
                }
                .help("Add a note (⌘N)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Delete", systemImage: "trash") {
                    model.pendingDeletion = model.selection
                }
                .disabled(model.selection.isEmpty)
                .help("Delete the selected notes (⌘⌫)")
            }
        }
        .confirmationDialog(
            deletionTitle,
            isPresented: Binding(
                get: { model.pendingDeletion != nil },
                set: { if !$0 { model.pendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                Task { await model.confirmDeletion() }
            }
            Button("Cancel", role: .cancel) { model.pendingDeletion = nil }
        } message: {
            Text("Their cards and review history are deleted too.")
        }
        .alert(
            "Couldn't Delete",
            isPresented: Binding(
                get: { model.deletionError != nil },
                set: { if !$0 { model.deletionError = nil } }
            )
        ) {
            Button("OK") {}
        } message: {
            Text(model.deletionError ?? "")
        }
        .frame(minWidth: 980, minHeight: 560)
        .modifier(MacBrowseActionSheets(model: model))
        .focusedSceneValue(\.macBrowseModel, model)
        .task { await model.loadSidebar() }
        .task(id: model.query) { await model.search() }
        .onAppear { model.apply(coordinator.browseRequest) }
        .onChange(of: coordinator.browseRequest) { _, request in model.apply(request) }
        // Another window changed the collection. This window's own edits
        // and deletions already updated the table in place.
        .onChange(of: coordinator.lastChange) { _, change in
            guard let change, change.isExternal(to: model) else { return }
            Task {
                await model.loadSidebar()
                await model.search(debounce: .zero)
            }
        }
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $model.filter) {
            Section("Collection") {
                Label("All Notes", systemImage: "tray.full").tag(BrowseFilter.all)
                Label("Due Today", systemImage: "calendar").tag(BrowseFilter.state("is:due"))
                Label("New", systemImage: "sparkles").tag(BrowseFilter.state("is:new"))
                Label("Learning", systemImage: "graduationcap").tag(BrowseFilter.state("is:learn"))
                Label("Review", systemImage: "arrow.triangle.2.circlepath").tag(BrowseFilter.state("is:review"))
                Label("Marked", systemImage: "star").tag(BrowseFilter.state("tag:marked"))
                Label("Suspended", systemImage: "pause.circle").tag(BrowseFilter.state("is:suspended"))
                Label("Buried", systemImage: "eye.slash").tag(BrowseFilter.state("is:buried"))
                Label("Added Today", systemImage: "plus.circle").tag(BrowseFilter.state("added:1"))
                Label("Studied Today", systemImage: "checkmark.circle").tag(BrowseFilter.state("rated:1"))
                Label("Again Today", systemImage: "arrow.uturn.backward.circle").tag(BrowseFilter.state("rated:1:1"))
            }
            Section("Flags") {
                ForEach(MacFlag.allCases) { flag in
                    Label {
                        Text(flag.title)
                    } icon: {
                        Image(systemName: "flag.fill").foregroundStyle(flag.color)
                    }
                    .tag(BrowseFilter.state(flag.search))
                }
            }
            Section("Decks") {
                OutlineGroup(model.tree, children: \.childNodes) { node in
                    Label(node.name, systemImage: node.hasChildren ? "folder" : "rectangle.stack")
                        .help(DeckPath.display(node.fullName))
                        .tag(BrowseFilter.deck(node.fullName))
                }
            }
            if !model.notetypes.isEmpty {
                Section("Note Types") {
                    ForEach(model.notetypes) { notetype in
                        Label(notetype.name, systemImage: "doc.text").tag(BrowseFilter.notetype(notetype.name))
                    }
                }
            }
            if !model.tags.isEmpty {
                Section("Tags") {
                    ForEach(model.tags, id: \.self) { tag in
                        Label(tag, systemImage: "tag").tag(BrowseFilter.tag(tag))
                            .contextMenu {
                                Button("Rename…") { model.sheet = .renameTag(tag) }
                                Button("Delete", role: .destructive) {
                                    Task { await model.deleteTag(tag) }
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    // MARK: - Table

    @ViewBuilder
    private var table: some View {
        if let error = model.searchError {
            ContentUnavailableView {
                Label("Search Failed", systemImage: "exclamationmark.magnifyingglass")
            } description: {
                Text(error)
            }
        } else if model.notes.isEmpty && !model.isSearching {
            ContentUnavailableView.search(text: model.searchText)
        } else {
            Table(model.notes, selection: $model.selection) {
                TableColumn("Sort Field") { note in
                    Text(note.isPlaceholder ? "…" : note.sfld)
                        .lineLimit(1)
                        // Notes past the first page arrive as placeholders;
                        // a row fills itself in when it scrolls into view.
                        .task(id: note.id) {
                            if note.isPlaceholder { await model.loadDetails(note.id) }
                        }
                }
                TableColumn("Note Type") { note in
                    Text(model.notetypeNames[note.mid] ?? "")
                        .lineLimit(1)
                }
                .width(min: 80, ideal: 120)
                TableColumn("Tags") { note in
                    Text(note.tags.trimmingCharacters(in: .whitespaces))
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                }
                .width(min: 60, ideal: 140)
                TableColumn("Modified") { note in
                    if note.mod > 0 {
                        Text(Date(timeIntervalSince1970: TimeInterval(note.mod)), format: .dateTime.year().month().day())
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .width(min: 70, ideal: 90)
            }
            .contextMenu(forSelectionType: NoteID.self) { ids in
                MacBrowseActionItems(model: model, targets: ids)
                Divider()
                Button("Delete…", role: .destructive) { model.pendingDeletion = ids }
                    .disabled(ids.isEmpty)
            }
            .onDeleteCommand { model.pendingDeletion = model.selection }
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        if model.selection.count == 1, let id = model.selection.first {
            MacNoteEditor(noteID: id, deckNames: model.deckNames, changeSource: model) {
                Task {
                    await model.loadDetails(id)
                    await model.reloadTags()
                }
            }
            .id(id)
        } else if model.selection.count > 1 {
            ContentUnavailableView(
                "\(model.selection.count) Notes Selected",
                systemImage: "square.stack",
                description: Text("Select one note to edit it.")
            )
        } else {
            ContentUnavailableView(
                "No Note Selected",
                systemImage: "doc.text.magnifyingglass",
                description: Text("Select a note to edit its fields and tags.")
            )
        }
    }

    private var deletionTitle: String {
        let count = model.pendingDeletion?.count ?? 0
        return count == 1 ? "Delete this note?" : "Delete \(count) notes?"
    }
}

/// What the browser sidebar can filter on. Each case becomes one term of
/// the Anki search the table shows.
enum BrowseFilter: Hashable {
    case all
    /// A card-state search such as `is:due`.
    case state(String)
    /// A deck by full name; Anki's `deck:` search includes its subdecks.
    case deck(String)
    case notetype(String)
    case tag(String)

    var searchTerm: String? {
        switch self {
        case .all: nil
        case .state(let query): query
        case .deck(let fullName): DeckSearch.term(fullName)
        case .notetype(let name): "note:\(Self.quoted(name))"
        case .tag(let tag): "tag:\(Self.quoted(tag))"
        }
    }

    private static func quoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}

extension NoteRecord {
    /// `NoteClient.search` fills only the first page of hits; the rest are
    /// placeholders carrying just the id.
    var isPlaceholder: Bool { guid.isEmpty && mid.rawValue == 0 }
}

// MARK: - Model

@Observable @MainActor
final class MacBrowseModel {
    var filter: BrowseFilter? = .all
    var searchText = ""
    var selection: Set<NoteID> = []
    var pendingDeletion: Set<NoteID>?
    private(set) var notes: [NoteRecord] = []
    private(set) var isSearching = false
    private(set) var searchError: String?
    var deletionError: String?
    /// The bulk-action sheet on screen.
    var sheet: BrowseSheet?
    /// Why the last bulk action failed.
    var actionError: String?

    private(set) var tree: [DeckTreeNode] = []
    private(set) var notetypes: [NotetypeNameId] = []
    private(set) var notetypeNames: [NotetypeID: String] = [:]
    private(set) var tags: [String] = []
    private(set) var deckNames: [DeckID: String] = [:]

    @ObservationIgnored @Dependency(\.noteClient) var noteClient
    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.tagClient) var tagClient
    @ObservationIgnored @Dependency(\.cardClient) var cardClient
    @ObservationIgnored @Dependency(\.notetypesService) private var notetypesService
    @ObservationIgnored private var appliedRequestID: UUID?

    /// The full Anki search: the sidebar filter and the typed text.
    var query: String {
        let typed = searchText.trimmingCharacters(in: .whitespaces)
        return [filter?.searchTerm, typed.isEmpty ? nil : typed]
            .compactMap { $0 }
            .joined(separator: " ")
    }

    var subtitle: String {
        if isSearching && notes.isEmpty { return String(localized: "Searching…") }
        return String(localized: "\(notes.count) notes")
    }

    /// Shows the deck a window asked for. Each request applies once, so
    /// reopening the window doesn't undo the user's own filter changes.
    func apply(_ request: MacCoordinator.BrowseRequest?) {
        guard let request, request.id != appliedRequestID else { return }
        appliedRequestID = request.id
        filter = request.deckFullName.map(BrowseFilter.deck) ?? .all
        searchText = request.search ?? ""
    }

    func loadSidebar() async {
        if let tree = try? await deckClient.fetchTree() {
            self.tree = tree
            deckNames = Dictionary(
                tree.pickerItems().map { ($0.id, $0.fullName) },
                uniquingKeysWith: { first, _ in first }
            )
        }
        let service = notetypesService
        if let pairs = try? await backendOffload({ try service.getNotetypeNames() }) {
            notetypes = pairs.map { NotetypeNameId(id: $0.id, name: $0.name) }
            notetypeNames = Dictionary(pairs.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        }
        await reloadTags()
    }

    func reloadTags() async {
        tags = ((try? await tagClient.getAllTags()) ?? []).sorted(using: .localizedStandard)
    }

    /// Runs `query`. Driven by `.task(id: query)`, so a newer query cancels
    /// this one during the debounce, before it reaches the engine.
    func search(debounce: Duration = .milliseconds(200)) async {
        if debounce > .zero {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
        }
        isSearching = true
        defer { isSearching = false }
        do {
            let results = try await noteClient.search(query, nil)
            guard !Task.isCancelled else { return }
            searchError = nil
            notes = results
            selection = selection.intersection(results.map(\.id))
        } catch {
            guard !Task.isCancelled else { return }
            logger.error("Search failed: \(error)")
            searchError = error.localizedDescription
            notes = []
        }
    }

    /// Replaces a row with the note as stored now.
    func loadDetails(_ id: NoteID) async {
        guard let note = try? await noteClient.fetch(id),
              let index = notes.firstIndex(where: { $0.id == id })
        else { return }
        notes[index] = note
    }

    func confirmDeletion() async {
        guard let ids = pendingDeletion else { return }
        pendingDeletion = nil
        var failedIDs = Set<NoteID>()
        for id in ids {
            do {
                try await noteClient.delete(id)
            } catch {
                failedIDs.insert(id)
                logger.error("Delete failed for \(id.rawValue): \(error)")
            }
        }
        selection.subtract(ids)
        let deleted = ids.subtracting(failedIDs)
        notes.removeAll { deleted.contains($0.id) }
        if !failedIDs.isEmpty {
            deletionError = failedIDs.count == ids.count
                ? String(localized: "None of the notes could be deleted.")
                : String(localized: "\(failedIDs.count) of \(ids.count) notes couldn't be deleted.")
        }
        MacCoordinator.shared.collectionDidChange(by: self)
    }
}
