//
//  CardClient.swift
//  AnkiClients
//
//  Created by Vladimir Gusev on 27.03.2026.
//

public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CardClient: Sendable {
    public var fetchDue: @Sendable (_ deckId: DeckID) async throws -> [CardRecord]
    public var fetchByNote: @Sendable (_ noteId: NoteID) async throws -> [CardRecord]
    public var suspend: @Sendable (_ cardId: CardID) async throws -> Void
    public var bury: @Sendable (_ cardId: CardID) async throws -> Void
    public var flag: @Sendable (_ cardId: CardID, _ value: UInt32) async throws -> Void
    public var resetToNew: @Sendable (_ cardId: CardID) async throws -> Void
    public var setDueDate: @Sendable (_ cardId: CardID, _ days: String) async throws -> Void
    public var undoLast: @Sendable () async throws -> Void
    public var getCardFlags: @Sendable (_ cardId: CardID) async throws -> UInt32
    public var hasUndoableAction: @Sendable () async throws -> Bool
    public var removeCards: @Sendable (_ cardIds: [CardID]) async throws -> Void

    // Batch forms: one engine call, so one undo step, however many cards.
    /// Card ids matching an Anki search, such as "nid:1,2,3".
    public var searchIDs: @Sendable (_ query: String) async throws -> [CardID]
    public var suspendCards: @Sendable (_ cardIds: [CardID]) async throws -> Void
    public var buryCards: @Sendable (_ cardIds: [CardID]) async throws -> Void
    /// Unsuspends and unburies.
    public var restoreCards: @Sendable (_ cardIds: [CardID]) async throws -> Void
    public var flagCards: @Sendable (_ cardIds: [CardID], _ value: UInt32) async throws -> Void
    public var forgetCards: @Sendable (_ cardIds: [CardID]) async throws -> Void
    /// `days` uses Anki's syntax: "0" today, "1-7" a random day in a week,
    /// "3!" also sets the interval.
    public var setDueDateCards: @Sendable (_ cardIds: [CardID], _ days: String) async throws -> Void
    public var setDeck: @Sendable (_ cardIds: [CardID], _ deckId: DeckID) async throws -> Void
    public var info: @Sendable (_ cardId: CardID) async throws -> CardInfo
}

extension CardClient: TestDependencyKey {
    public static let testValue = CardClient()
}

extension DependencyValues {
    public var cardClient: CardClient {
        get { self[CardClient.self] }
        set { self[CardClient.self] = newValue }
    }
}
