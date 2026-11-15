//
//  MacAppModel.swift
//  MacFeature
//

import AnkiClients
import AnkiKit
import AnkiSync
import Dependencies
import Foundation
import Observation
import os

private let logger = Logger(subsystem: "com.amgiapp.AmgiMac", category: "MacAppModel")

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
    /// Set while a review session owns the detail column.
    var studyingDeck: DeckInfo?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient
    @ObservationIgnored @Dependency(\.syncClient) private var syncClient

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
        for node in nodes {
            if node.id == id { return node }
            if let match = find(id, in: node.children) { return match }
        }
        return nil
    }

    func loadDecks() async {
        do {
            state = .loaded(try await deckClient.fetchTree())
        } catch {
            logger.error("Deck load failed: \(error)")
            state = .failed(error.localizedDescription)
        }
    }

    func sync() async {
        guard isLoggedIn else {
            isPresentingLogin = true
            return
        }
        guard !isSyncing else { return }
        isSyncing = true
        syncStatus = "Syncing…"
        defer { isSyncing = false }
        do {
            let summary = try await syncClient.sync()
            syncStatus = Self.describe(summary)
            await loadDecks()
        } catch let error as SyncError where error == .fullSyncRequired {
            syncStatus = nil
            fullSyncPrompt = .diverged
        } catch let error as SyncError where error == .fullUploadRequired {
            syncStatus = nil
            fullSyncPrompt = .serverEmpty
        } catch let error as SyncError where error == .authFailed {
            syncStatus = "Authentication failed. Sign in again."
            isLoggedIn = false
            isPresentingLogin = true
        } catch {
            logger.error("Sync failed: \(error)")
            syncStatus = "Sync failed: \(error.localizedDescription)"
        }
    }

    func fullSync(_ direction: SyncDirection) async {
        fullSyncPrompt = nil
        isSyncing = true
        syncStatus = direction == .upload ? "Uploading collection…" : "Downloading collection…"
        defer { isSyncing = false }
        do {
            try await syncClient.fullSync(direction)
            syncStatus = "Sync complete"
            await loadDecks()
        } catch {
            logger.error("Full sync failed: \(error)")
            syncStatus = "Sync failed: \(error.localizedDescription)"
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
        if pulled == 0 && pushed == 0 { return "Up to date" }
        return "Synced · \(pulled) received, \(pushed) sent"
    }
}
