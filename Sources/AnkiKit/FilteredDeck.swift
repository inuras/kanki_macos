//
//  FilteredDeck.swift
//  AnkiKit
//
//  A filtered deck's settings, as desktop Anki's Filtered Deck window
//  edits them: the searches that pull cards in, and how they are scheduled.
//

/// The settings of a filtered deck, new or existing.
public struct FilteredDeckSpec: Sendable, Equatable {
    /// One search that fills the deck.
    public struct Term: Sendable, Equatable {
        public var search: String
        public var limit: Int
        public var order: Order

        public init(search: String, limit: Int, order: Order) {
            self.search = search
            self.limit = limit
            self.order = order
        }
    }

    /// The order cards are picked in, in Anki's numbering.
    public enum Order: Int, Sendable, CaseIterable, Identifiable {
        case oldestReviewedFirst = 0
        case random
        case intervalsAscending
        case intervalsDescending
        case lapses
        case added
        case due
        case reverseAdded
        case retrievabilityAscending
        case retrievabilityDescending
        case relativeOverdueness

        public var id: Self { self }
    }

    /// 0 for a deck that doesn't exist yet.
    public var id: DeckID
    public var name: String
    /// The first term fills the deck; a second one, if any, adds to it.
    public var terms: [Term]
    /// Whether answers in the deck change the cards' schedule.
    public var reschedule: Bool
    /// When `reschedule` is off: how long before Again / Hard / Good bring
    /// a card back, in seconds (0 returns it to its home deck).
    public var previewAgainSeconds: Int
    public var previewHardSeconds: Int
    public var previewGoodSeconds: Int
    /// Settings of older schedulers, carried through unchanged.
    public var legacyDelays: [Float]
    public var legacyPreviewDelay: Int

    public init(
        id: DeckID, name: String, terms: [Term], reschedule: Bool,
        previewAgainSeconds: Int, previewHardSeconds: Int, previewGoodSeconds: Int,
        legacyDelays: [Float] = [], legacyPreviewDelay: Int = 0
    ) {
        self.id = id
        self.name = name
        self.terms = terms
        self.reschedule = reschedule
        self.previewAgainSeconds = previewAgainSeconds
        self.previewHardSeconds = previewHardSeconds
        self.previewGoodSeconds = previewGoodSeconds
        self.legacyDelays = legacyDelays
        self.legacyPreviewDelay = legacyPreviewDelay
    }

    public var isNew: Bool { id.rawValue == 0 }
}
