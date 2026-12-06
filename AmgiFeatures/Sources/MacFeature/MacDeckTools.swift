//
//  MacDeckTools.swift
//  MacFeature
//
//  Desktop Anki's deck and collection tools: Custom Study, filtered decks,
//  export, Check Media and Empty Cards.
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import AppKit
import Dependencies
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Custom Study

/// Desktop Anki's Custom Study: more new or review cards today, or a
/// temporary filtered deck of forgotten, upcoming, new or tagged cards.
struct MacCustomStudySheet: View {
    let node: DeckTreeNode
    /// Called with the deck to show once the session is set up.
    let onDone: (DeckID) -> Void

    private enum Choice: Hashable, CaseIterable {
        case newLimit, reviewLimit, forgotten, ahead, preview, cram
    }

    @State private var choice: Choice = .newLimit
    @State private var defaults: CustomStudyDefaults?
    @State private var newAmount = 10
    @State private var reviewAmount = 50
    @State private var days = 1
    @State private var cramKind: CustomStudyOption.CramKind = .due
    @State private var cramLimit = 100
    @State private var cramTags: Set<String> = []
    @State private var isWorking = false
    @State private var error: String?
    @Dependency(\.deckClient) private var deckClient
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    Picker("Study", selection: $choice) {
                        Text("Increase today's new card limit").tag(Choice.newLimit)
                        Text("Increase today's review card limit").tag(Choice.reviewLimit)
                        Text("Review forgotten cards").tag(Choice.forgotten)
                        Text("Review ahead").tag(Choice.ahead)
                        Text("Preview new cards").tag(Choice.preview)
                        Text("Study by card state or tag").tag(Choice.cram)
                    }
                    .pickerStyle(.radioGroup)
                    .labelsHidden()
                } header: {
                    Text("Custom Study: \(DeckPath.display(node.fullName))")
                }
                Section { options }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("OK") { Task { await run() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 480)
        .task {
            guard let loaded = try? await deckClient.customStudyDefaults(node.id) else { return }
            defaults = loaded
            if loaded.extendNew > 0 { newAmount = loaded.extendNew }
            if loaded.extendReview > 0 { reviewAmount = loaded.extendReview }
        }
    }

    @ViewBuilder
    private var options: some View {
        switch choice {
        case .newLimit:
            amountField("Increase by", value: $newAmount, unit: "cards")
            if let defaults {
                Text("\(defaults.availableNew) new cards available").foregroundStyle(.secondary)
            }
        case .reviewLimit:
            amountField("Increase by", value: $reviewAmount, unit: "cards")
            if let defaults {
                Text("\(defaults.availableReview) review cards available").foregroundStyle(.secondary)
            }
        case .forgotten:
            amountField("Forgotten in the last", value: $days, unit: "days")
        case .ahead:
            amountField("Review ahead by", value: $days, unit: "days")
        case .preview:
            amountField("Added in the last", value: $days, unit: "days")
        case .cram:
            Picker("Cards", selection: $cramKind) {
                Text("New cards only").tag(CustomStudyOption.CramKind.new)
                Text("Due cards only").tag(CustomStudyOption.CramKind.due)
                Text("All review cards in random order").tag(CustomStudyOption.CramKind.review)
                Text("All cards in random order (don't reschedule)").tag(CustomStudyOption.CramKind.all)
            }
            amountField("Select", value: $cramLimit, unit: "cards")
            if let tags = defaults?.tags, !tags.isEmpty {
                LabeledContent("Only with tags") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(tags, id: \.self) { tag in
                                Toggle(tag, isOn: Binding(
                                    get: { cramTags.contains(tag) },
                                    set: { if $0 { cramTags.insert(tag) } else { cramTags.remove(tag) } }
                                ))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: min(CGFloat(tags.count) * 22 + 8, 140))
                }
            }
        }
        if choice != .newLimit && choice != .reviewLimit {
            Text("Builds a “Custom Study Session” deck. Its cards go back to their decks when you empty or delete it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func amountField(_ label: LocalizedStringKey, value: Binding<Int>, unit: LocalizedStringKey) -> some View {
        LabeledContent(label) {
            HStack {
                TextField(label, value: value, format: .number)
                    .labelsHidden()
                    .frame(width: 70)
                    .multilineTextAlignment(.trailing)
                Stepper(label, value: value, in: 1...9999).labelsHidden()
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }

    private var option: CustomStudyOption {
        switch choice {
        case .newLimit: .increaseNewLimit(newAmount)
        case .reviewLimit: .increaseReviewLimit(reviewAmount)
        case .forgotten: .reviewForgotten(days: days)
        case .ahead: .reviewAhead(days: days)
        case .preview: .previewNew(days: days)
        case .cram: .cram(cramKind, limit: cramLimit, tags: cramTags.sorted())
        }
    }

    private func run() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let deck = try await deckClient.customStudy(node.id, option)
            onDone(deck)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Filtered deck

/// Desktop Anki's Filtered Deck window: a search, how many cards, in what
/// order, and whether answers there count.
struct MacFilteredDeckSheet: View {
    /// nil for a new deck.
    let deckID: DeckID?
    /// A search to start a new deck with, such as the selected deck's.
    var initialSearch: String?
    let onDone: (DeckID) -> Void

    @State private var spec: FilteredDeckSpec?
    @State private var usesSecondFilter = false
    @State private var isWorking = false
    @State private var error: String?
    @Dependency(\.deckClient) private var deckClient
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if let binding = Binding($spec) {
                form(binding)
            } else if let error {
                ContentUnavailableView("Couldn't Load Deck", systemImage: "exclamationmark.triangle", description: Text(error))
                    .frame(height: 200)
            } else {
                ProgressView().frame(height: 200)
            }
            HStack {
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(deckID == nil ? "Build" : "Rebuild") { Task { await save() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(spec == nil || isWorking || spec?.name.trimmingCharacters(in: .whitespaces).isEmpty == true)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 520)
        .task { await load() }
    }

    private func form(_ spec: Binding<FilteredDeckSpec>) -> some View {
        Form {
            Section {
                TextField("Name", text: spec.name)
            }
            Section("Filter") {
                termFields(spec, index: 0)
            }
            Section {
                Toggle("Second filter", isOn: $usesSecondFilter)
                if usesSecondFilter {
                    termFields(spec, index: 1)
                }
            }
            Section("Options") {
                Toggle("Reschedule cards based on my answers in this deck", isOn: spec.reschedule)
                if !spec.wrappedValue.reschedule {
                    secondsField("Again delay", value: spec.previewAgainSeconds)
                    secondsField("Hard delay", value: spec.previewHardSeconds)
                    secondsField("Good delay", value: spec.previewGoodSeconds)
                }
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func termFields(_ spec: Binding<FilteredDeckSpec>, index: Int) -> some View {
        let term = Binding<FilteredDeckSpec.Term>(
            get: { spec.wrappedValue.terms.indices.contains(index) ? spec.wrappedValue.terms[index] : Self.defaultTerm },
            set: { newValue in
                while spec.wrappedValue.terms.count <= index { spec.wrappedValue.terms.append(Self.defaultTerm) }
                spec.wrappedValue.terms[index] = newValue
            }
        )
        TextField("Search", text: term.search, prompt: Text(verbatim: "deck:French is:due"))
        LabeledContent("Limit to") {
            HStack {
                TextField("Limit to", value: term.limit, format: .number)
                    .labelsHidden()
                    .frame(width: 70)
                    .multilineTextAlignment(.trailing)
                Text("cards").foregroundStyle(.secondary)
            }
        }
        Picker("Cards selected by", selection: term.order) {
            ForEach(FilteredDeckSpec.Order.allCases) { order in
                Text(Self.title(of: order)).tag(order)
            }
        }
    }

    private func secondsField(_ label: LocalizedStringKey, value: Binding<Int>) -> some View {
        LabeledContent(label) {
            HStack {
                TextField(label, value: Binding(get: { value.wrappedValue / 60 }, set: { value.wrappedValue = $0 * 60 }), format: .number)
                    .labelsHidden()
                    .frame(width: 70)
                    .multilineTextAlignment(.trailing)
                Text("minutes").foregroundStyle(.secondary)
            }
        }
    }

    private static let defaultTerm = FilteredDeckSpec.Term(search: "", limit: 100, order: .random)

    static func title(of order: FilteredDeckSpec.Order) -> LocalizedStringKey {
        switch order {
        case .oldestReviewedFirst: "Oldest seen first"
        case .random: "Random"
        case .intervalsAscending: "Increasing intervals"
        case .intervalsDescending: "Decreasing intervals"
        case .lapses: "Most lapses"
        case .added: "Order added"
        case .due: "Order due"
        case .reverseAdded: "Latest added first"
        case .retrievabilityAscending: "Retrievability ascending"
        case .retrievabilityDescending: "Retrievability descending"
        case .relativeOverdueness: "Relative overdueness"
        }
    }

    private func load() async {
        do {
            var loaded = try await deckClient.filteredDeck(deckID)
            if deckID == nil, let initialSearch, !loaded.terms.isEmpty {
                loaded.terms[0].search = initialSearch
            }
            usesSecondFilter = loaded.terms.count > 1
            spec = loaded
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func save() async {
        guard var spec else { return }
        if !usesSecondFilter { spec.terms = Array(spec.terms.prefix(1)) }
        isWorking = true
        defer { isWorking = false }
        do {
            let id = try await deckClient.saveFilteredDeck(spec)
            onDone(id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Export

/// Desktop Anki's Export: one deck as an .apkg to share, or the whole
/// collection as a .colpkg backup.
struct MacExportSheet: View {
    let decks: [DeckPickerItem]
    @State var deckID: DeckID?
    @State private var includeScheduling = true
    @State private var includeMedia = true
    @State private var includeDeckPresets = false
    @State private var legacy = false
    @State private var isExporting = false
    @State private var result: String?
    @State private var error: String?
    @Dependency(\.importExportService) private var importExportService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section {
                    Picker("Export", selection: $deckID) {
                        Text("Whole collection (.colpkg)").tag(DeckID?.none)
                        Divider()
                        ForEach(decks) { item in
                            Text(verbatim: String(repeating: "    ", count: item.depth) + DeckPath.leaf(item.fullName))
                                .tag(DeckID?.some(item.id))
                        }
                    }
                } footer: {
                    Text(deckID == nil
                         ? "A complete backup to restore with File ▸ Import, or to move your collection to another computer."
                         : "A deck package to share or to import into another collection.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    if deckID != nil {
                        Toggle("Include scheduling information", isOn: $includeScheduling)
                        Toggle("Include deck presets", isOn: $includeDeckPresets)
                    }
                    Toggle("Include media", isOn: $includeMedia)
                    if deckID != nil {
                        Toggle("Support older Anki versions", isOn: $legacy)
                    }
                }
                if let result {
                    Section {
                        Label(result, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                if isExporting { ProgressView().controlSize(.small) }
                Spacer()
                Button(result == nil ? "Cancel" : "Done", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Export…") { export() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isExporting)
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 480)
    }

    private func export() {
        let panel = NSSavePanel()
        let isCollection = deckID == nil
        let name = isCollection
            ? String(localized: "Collection") + " " + Date.now.formatted(.iso8601.year().month().day())
            : decks.first { $0.id == deckID }.map { DeckPath.leaf($0.fullName) } ?? "Deck"
        panel.nameFieldStringValue = name + (isCollection ? ".colpkg" : ".apkg")
        panel.allowedContentTypes = [UTType(filenameExtension: isCollection ? "colpkg" : "apkg") ?? .data]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let service = importExportService
        let path = url.path
        let deckID = deckID
        let scheduling = includeScheduling
        let presets = includeDeckPresets
        let media = includeMedia
        let legacy = legacy
        isExporting = true
        error = nil
        result = nil
        Task {
            defer { isExporting = false }
            do {
                if let deckID {
                    let count = try await backendOffload {
                        try service.exportDeckPackage(deckID, path, scheduling, presets, media, legacy)
                    }
                    result = String(localized: "Exported \(Int(count)) notes to \(url.lastPathComponent).")
                } else {
                    try await backendOffload { try service.exportCollectionPackage(path, media) }
                    result = String(localized: "Exported the collection to \(url.lastPathComponent).")
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - Check Media

/// Desktop Anki's Check Media: files no note uses, and notes whose files
/// are missing.
struct MacCheckMediaSheet: View {
    @State private var result: MediaCheckResult?
    @State private var isWorking = false
    @State private var error: String?
    @State private var message: String?
    @Dependency(\.mediaClient) private var mediaClient
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Check Media").font(.headline)
            if let result {
                HStack(spacing: 24) {
                    summary(result.unused.count, "unused files")
                    summary(result.missing.count, "missing files")
                }
                ScrollView {
                    Text(verbatim: result.report)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            } else if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Spacer()
            } else {
                ProgressView("Checking media…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message {
                Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
            }
            HStack {
                if let result, !result.missingNoteIDs.isEmpty {
                    Button("Show Notes with Missing Files") {
                        let ids = result.missingNoteIDs.map { String($0.rawValue) }.joined(separator: ",")
                        MacCoordinator.shared.requestBrowse(search: "nid:\(ids)")
                        openWindow(id: MacWindowID.browse)
                        dismiss()
                    }
                }
                Spacer()
                if let result {
                    if result.haveTrash {
                        Button("Restore Deleted") { Task { await act { try await mediaClient.restoreTrash() } } }
                        Button("Empty Trash") { Task { await act { try await mediaClient.emptyTrash() } } }
                    }
                    Button("Delete Unused") {
                        let unused = result.unused
                        Task { await act { try await mediaClient.trashMediaFiles(unused) } }
                    }
                    .disabled(result.unused.isEmpty)
                    .help("Moves the unused files to the media trash")
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .disabled(isWorking)
        }
        .padding(20)
        .frame(width: 600, height: 480)
        .task { await check() }
    }

    private func summary(_ count: Int, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading) {
            Text(count, format: .number).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }
    }

    private func check() async {
        isWorking = true
        defer { isWorking = false }
        do {
            result = try await mediaClient.checkMedia()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func act(_ body: () async throws -> Void) async {
        isWorking = true
        do {
            try await body()
            message = String(localized: "Done.")
        } catch {
            self.error = error.localizedDescription
        }
        isWorking = false
        await check()
    }
}

// MARK: - Empty Cards

/// Desktop Anki's Empty Cards: cards whose template renders nothing, for
/// example the reverse of a note whose back field was cleared.
struct MacEmptyCardsSheet: View {
    @State private var report: EmptyCardsReport?
    @State private var keepNotes = true
    @State private var isWorking = false
    @State private var error: String?
    @State private var deleted: Int?
    @Dependency(\.cardRenderingService) private var cardRenderingService
    @Dependency(\.cardClient) private var cardClient
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Empty Cards").font(.headline)
            if let deleted {
                Label("\(deleted) cards deleted.", systemImage: "checkmark.circle.fill")
                Spacer()
            } else if let report {
                if report.notes.isEmpty {
                    Text("No empty cards.").foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Text("\(cardsToDelete(report).count) empty cards will be deleted.")
                    ScrollView {
                        Text(verbatim: Self.plainText(report.report))
                            .font(.callout)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                    Toggle("Keep notes with no valid cards", isOn: $keepNotes)
                }
            } else if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Spacer()
            } else {
                ProgressView("Looking for empty cards…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                Spacer()
                if let report, !report.notes.isEmpty, deleted == nil {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Delete", role: .destructive) { Task { await delete(report) } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(isWorking || cardsToDelete(report).isEmpty)
                } else {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 440)
        .task {
            let service = cardRenderingService
            do {
                report = try await backendOffload { try service.getEmptyCardsReport() }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    /// As in Anki: a note whose every card is empty keeps its first card
    /// when "Keep notes" is on, so the note itself survives.
    private func cardsToDelete(_ report: EmptyCardsReport) -> [CardID] {
        report.notes.flatMap { note in
            keepNotes && note.willDeleteNote ? Array(note.cardIDs.dropFirst()) : note.cardIDs
        }
    }

    private func delete(_ report: EmptyCardsReport) async {
        let ids = cardsToDelete(report)
        isWorking = true
        defer { isWorking = false }
        do {
            try await cardClient.removeCards(ids)
            deleted = ids.count
            MacCoordinator.shared.collectionDidChange()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// The engine's report is HTML; this shows it as plain lines.
    static func plainText(_ html: String) -> String {
        var text = html
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "</li>", with: "\n")
            .replacingOccurrences(of: "</p>", with: "\n")
            .replacingOccurrences(of: "</div>", with: "\n")
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, character) in ["&nbsp;": " ", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#x27;": "'", "&amp;": "&"] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
