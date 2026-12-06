//
//  MacAppModel.swift
//  MacFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import AnkiSync
import Dependencies
import Foundation
import Observation
import os

private let logger = Logger.kanki("MacAppModel")

/// Window-level state for the Mac app: the deck tree, sync, and sign-in.
/// One per window, published to the menu bar through `focusedSceneValue`.
@Observable @MainActor
final class MacAppModel {
    enum LoadState {
        case loading
        case loaded([DeckTreeNode])
        case failed(String)
    }

    /// Why the server refused an incremental sync; drives the full-sync prompt.
    enum FullSyncPrompt: Identifiable {
        /// Both sides changed in ways that can't merge; the user picks a side.
        case diverged
        /// The server has no collection; uploading is the only option.
        case serverEmpty

        var id: Self { self }
    }

    var state: LoadState = .loading
    var isSyncing = false
    var syncStatus: String?
    var isLoggedIn = KeychainHelper.loadHostKey() != nil
    var isPresentingLogin = false
    var fullSyncPrompt: FullSyncPrompt?
    var selectedDeckID: DeckID?
    var isImporting = false
    var isPresentingImporter = false
    /// Result of the last import, shown in an alert.
    var importResult: ImportResult?
    /// A `.colpkg` waiting for the user to confirm that it replaces the
    /// collection. Already copied out of its security scope.
    var pendingCollectionImport: PendingCollectionImport?
    /// Set while a review session owns the detail column.
    var studyingDeck: DeckInfo?
    /// The deck sheet on screen: new deck, rename/move, or deck options.
    var deckSheet: DeckSheet?
    /// A deck waiting for the user to confirm its deletion.
    var deckPendingDeletion: DeckTreeNode?

    enum DeckSheet: Identifiable {
        /// A new deck, optionally inside `parent` (a full name).
        case newDeck(parent: String?)
        case rename(DeckTreeNode)
        case options(DeckTreeNode)
        case customStudy(DeckTreeNode)
        /// A new filtered deck (nil) or an existing one to edit.
        case filteredDeck(DeckID?)
        /// One deck as .apkg, or the whole collection (nil).
        case export(DeckID?)
        case checkMedia
        case emptyCards

        var id: String {
            switch self {
            case .newDeck(let parent): "new-\(parent ?? "")"
            case .rename(let node): "rename-\(node.id.rawValue)"
            case .options(let node): "options-\(node.id.rawValue)"
            case .customStudy(let node): "custom-\(node.id.rawValue)"
            case .filteredDeck(let id): "filtered-\(id?.rawValue ?? 0)"
            case .export(let id): "export-\(id?.rawValue ?? 0)"
            case .checkMedia: "check-media"
            case .emptyCards: "empty-cards"
            }
        }
    }

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.syncClient) private var syncClient
    @ObservationIgnored @Dependency(\.importExportService) private var importExportService

    struct ImportResult: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    struct PendingCollectionImport: Identifiable {
        let id = UUID()
        let displayName: String
        let localCopy: URL
    }

    var tree: [DeckTreeNode] {
        if case .loaded(let tree) = state { return tree }
        return []
    }

    /// The selected deck, looked up fresh so its counts follow every reload.
    var selectedNode: DeckTreeNode? {
        guard let selectedDeckID else { return nil }
        return Self.find(selectedDeckID, in: tree)
    }

    func studySelectedDeck() {
        guard let node = selectedNode else { return }
        studyingDeck = node.asDeckInfo
    }

    private static func find(_ id: DeckID, in nodes: [DeckTreeNode]) -> DeckTreeNode? {
        nodes.node(withID: id)
    }

    /// Every deck in tree order, for parent pickers.
    var deckPickerItems: [DeckPickerItem] { tree.pickerItems() }

    // MARK: - Deck management

    /// Creates a deck from its full name (`Parent::Child` nests it) and
    /// selects it. Throws so the sheet can keep the user's input on failure.
    func createDeck(fullName: String) async throws {
        let creation = try await deckClient.create(fullName)
        selectedDeckID = creation.id
        await loadDecks()
        MacCoordinator.shared.collectionDidChange(by: self)
    }

    /// Renames a deck. A new parent in `fullName` moves it, with its subdecks.
    func renameDeck(_ id: DeckID, to fullName: String) async throws {
        _ = try await deckClient.rename(id, fullName)
        await loadDecks()
        MacCoordinator.shared.collectionDidChange(by: self)
    }

    /// Deletes the deck awaiting confirmation, its subdecks and their cards.
    func confirmDeckDeletion() async {
        guard let node = deckPendingDeletion else { return }
        deckPendingDeletion = nil
        do {
            _ = try await deckClient.delete(node.id)
            if let selected = selectedDeckID, node.children.node(withID: selected) != nil || selected == node.id {
                selectedDeckID = nil
            }
            await loadDecks()
            MacCoordinator.shared.collectionDidChange(by: self)
        } catch {
            logger.error("Deck delete failed: \(error)")
            importResult = ImportResult(title: String(localized: "Couldn't Delete Deck"), message: error.localizedDescription)
        }
    }

    /// Selects a deck a sheet just made (Custom Study, a filtered deck).
    func showDeck(_ id: DeckID) async {
        await loadDecks()
        selectedDeckID = id
        MacCoordinator.shared.collectionDidChange(by: self)
    }

    /// Brings back the deck's buried cards.
    func unbury(_ node: DeckTreeNode) async {
        await deckOperation(String(localized: "Couldn't Unbury")) { try await self.deckClient.unbury(node.id) }
    }

    /// Fills a filtered deck again from its searches.
    func rebuild(_ node: DeckTreeNode) async {
        await deckOperation(String(localized: "Couldn't Rebuild Deck")) { _ = try await self.deckClient.rebuildFilteredDeck(node.id) }
    }

    /// Sends a filtered deck's cards back to their home decks.
    func emptyFiltered(_ node: DeckTreeNode) async {
        await deckOperation(String(localized: "Couldn't Empty Deck")) { try await self.deckClient.emptyFilteredDeck(node.id) }
    }

    private func deckOperation(_ failureTitle: String, _ body: @escaping () async throws -> Void) async {
        do {
            try await body()
            await loadDecks()
            MacCoordinator.shared.collectionDidChange(by: self)
        } catch {
            logger.error("\(failureTitle): \(error)")
            importResult = ImportResult(title: failureTitle, message: error.localizedDescription)
        }
    }

    func loadDecks() async {
        do {
            state = .loaded(try await deckClient.fetchTree())
        } catch {
            logger.error("Deck load failed: \(error)")
            state = .failed(error.localizedDescription)
        }
    }

    /// Imports `.apkg` files picked in the File menu, dropped on the window, or
    /// opened from Finder. Each file is copied out of its security scope
    /// first, as on iOS (`ImportHelper`), because the engine reads it by path.
    func importPackages(_ urls: [URL]) async {
        guard !isImporting else { return }
        let decks = urls.filter { $0.pathExtension.lowercased() == "apkg" }
        let collections = urls.filter { $0.pathExtension.lowercased() == "colpkg" }
        guard !decks.isEmpty || !collections.isEmpty else {
            importResult = ImportResult(
                title: String(localized: "Nothing to Import"),
                message: String(localized: "Kanki imports Anki deck packages (.apkg) and collection packages (.colpkg).")
            )
            return
        }

        // A collection package replaces everything, so it is confirmed first.
        // Copy it now while the security scope from the drop or open panel is live.
        if let collection = collections.first {
            do {
                pendingCollectionImport = PendingCollectionImport(
                    displayName: collection.lastPathComponent,
                    localCopy: try Self.copyOutOfScope(collection)
                )
            } catch {
                importResult = ImportResult(title: String(localized: "Couldn't Read File"), message: error.localizedDescription)
            }
        }
        guard !decks.isEmpty else { return }

        isImporting = true
        defer { isImporting = false }
        var summaries: [String] = []
        var failures: [String] = []
        for url in decks {
            do {
                summaries.append("\(url.deletingPathExtension().lastPathComponent): \(try await importDeck(url))")
            } catch {
                logger.error("Import failed for \(url.lastPathComponent): \(error)")
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        await loadDecks()
        MacCoordinator.shared.collectionDidChange(by: self)
        importResult = ImportResult(
            title: failures.isEmpty ? String(localized: "Import Complete") : String(localized: "Import Finished with Errors"),
            message: (summaries + failures).joined(separator: "\n")
        )
    }

    /// Runs the confirmed `.colpkg` import: the collection on this Mac is
    /// backed up, then replaced by the package.
    func confirmCollectionImport() async {
        guard let pending = pendingCollectionImport, !isImporting else { return }
        pendingCollectionImport = nil
        isImporting = true
        defer { isImporting = false }
        defer { try? FileManager.default.removeItem(at: pending.localCopy) }
        let service = importExportService
        let path = pending.localCopy.path
        do {
            let backupPath = try await backendOffload { try service.importCollectionPackage(path) }
            studyingDeck = nil
            selectedDeckID = nil
            await loadDecks()
            MacCoordinator.shared.collectionDidChange(by: self)
            importResult = ImportResult(
                title: String(localized: "Collection Replaced"),
                message: String(localized: "\(pending.displayName) is now your collection. The previous one was saved to:\n\(backupPath)")
            )
        } catch {
            logger.error("Collection import failed: \(error)")
            await loadDecks()
            importResult = ImportResult(title: String(localized: "Collection Import Failed"), message: error.localizedDescription)
        }
    }

    func cancelCollectionImport() {
        if let pending = pendingCollectionImport {
            try? FileManager.default.removeItem(at: pending.localCopy)
        }
        pendingCollectionImport = nil
    }

    private func importDeck(_ url: URL) async throws -> String {
        let copy = try Self.copyOutOfScope(url)
        defer { try? FileManager.default.removeItem(at: copy) }
        let service = importExportService
        let path = copy.path
        return try await backendOffload { try service.importAnkiPackage(path) }
    }

    /// Finder drops and the open panel hand out security-scoped URLs; the
    /// engine wants a plain path inside the sandbox (same as iOS ImportHelper).
    private static func copyOutOfScope(_ url: URL) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension)
        try FileManager.default.copyItem(at: url, to: copy)
        return copy
    }

    func sync() async {
        // Settings can sign out behind this window's back; trust the keychain.
        isLoggedIn = KeychainHelper.loadHostKey() != nil
        guard isLoggedIn else {
            isPresentingLogin = true
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        syncStatus = String(localized: "Syncing…")
        defer { isSyncing = false }
        do {
            let summary = try await syncClient.sync()
            syncStatus = Self.describe(summary)
            await loadDecks()
            MacCoordinator.shared.collectionDidChange(by: self)
        } catch let error as SyncError where error == .fullSyncRequired {
            syncStatus = nil
            fullSyncPrompt = .diverged
        } catch let error as SyncError where error == .fullUploadRequired {
            syncStatus = nil
            fullSyncPrompt = .serverEmpty
        } catch let error as SyncError where error == .authFailed {
            syncStatus = String(localized: "Authentication failed. Sign in again.")
            isLoggedIn = false
            isPresentingLogin = true
        } catch {
            logger.error("Sync failed: \(error)")
            syncStatus = String(localized: "Sync failed: \(error.localizedDescription)")
        }
    }

    func fullSync(_ direction: SyncDirection) async {
        fullSyncPrompt = nil
        isSyncing = true
        syncStatus = direction == .upload ? String(localized: "Uploading collection…") : String(localized: "Downloading collection…")
        defer { isSyncing = false }
        do {
            try await syncClient.fullSync(direction)
            syncStatus = String(localized: "Sync complete")
            await loadDecks()
            MacCoordinator.shared.collectionDidChange(by: self)
        } catch {
            logger.error("Full sync failed: \(error)")
            syncStatus = String(localized: "Sync failed: \(error.localizedDescription)")
        }
    }

    /// Called by the login sheet once the host key is in the keychain.
    func didLogIn() async {
        isLoggedIn = true
        isPresentingLogin = false
        await sync()
    }

    /// Same cleanup as the iOS `SyncCoordinator.signOut()`, plus the shard
    /// redirect so the next server starts from its own address.
    func logOut() {
        KeychainHelper.deleteEndpoint()
        KeychainHelper.deleteCurrentEndpoint()
        KeychainHelper.deleteHostKey()
        KeychainHelper.deleteUsername()
        isLoggedIn = false
        syncStatus = nil
    }

    private static func describe(_ summary: SyncSummary) -> String {
        let pulled = summary.cardsPulled + summary.notesPulled
        let pushed = summary.cardsPushed + summary.notesPushed
        if pulled == 0 && pushed == 0 { return String(localized: "Up to date") }
        return String(localized: "Synced · \(pulled) received, \(pushed) sent")
    }
}
