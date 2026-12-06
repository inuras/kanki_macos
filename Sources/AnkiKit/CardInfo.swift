//
//  CardInfo.swift
//  AnkiKit
//

public import Foundation

/// What Anki's Card Info window shows for one card: where it lives, how it
/// is scheduled, and every review it has had.
public struct CardInfo: Sendable, Equatable {
    public struct Review: Sendable, Equatable, Identifiable {
        public enum Kind: Sendable, Equatable {
            case learning, review, relearning, filtered, manual, rescheduled
        }

        public var id: Date { date }
        public let date: Date
        public let kind: Kind
        /// 1 = Again … 4 = Easy; 0 for a manual change.
        public let button: Int
        /// The interval given by this review, in seconds (negative values are
        /// learning steps in Anki's log, stored as their magnitude here).
        public let intervalSeconds: Int
        /// Ease in per-mille (2500 = 250%), 0 under FSRS.
        public let easePermille: Int
        public let seconds: Double

        public init(date: Date, kind: Kind, button: Int, intervalSeconds: Int, easePermille: Int, seconds: Double) {
            self.date = date
            self.kind = kind
            self.button = button
            self.intervalSeconds = intervalSeconds
            self.easePermille = easePermille
            self.seconds = seconds
        }
    }

    public let cardID: CardID
    public let noteID: NoteID
    public let deck: String
    public let notetype: String
    public let cardType: String
    public let added: Date
    public let firstReview: Date?
    public let latestReview: Date?
    public let due: Date?
    /// The position of a new card in the new queue.
    public let duePosition: Int?
    public let intervalDays: Int
    public let easePermille: Int
    public let reviewCount: Int
    public let lapses: Int
    public let averageSeconds: Double
    public let totalSeconds: Double
    /// FSRS recall probability now, 0…1, when FSRS has a memory state.
    public let retrievability: Double?
    public let stability: Double?
    public let difficulty: Double?
    public let reviews: [Review]

    public init(
        cardID: CardID, noteID: NoteID, deck: String, notetype: String, cardType: String,
        added: Date, firstReview: Date?, latestReview: Date?, due: Date?, duePosition: Int?,
        intervalDays: Int, easePermille: Int, reviewCount: Int, lapses: Int,
        averageSeconds: Double, totalSeconds: Double,
        retrievability: Double?, stability: Double?, difficulty: Double?, reviews: [Review]
    ) {
        self.cardID = cardID
        self.noteID = noteID
        self.deck = deck
        self.notetype = notetype
        self.cardType = cardType
        self.added = added
        self.firstReview = firstReview
        self.latestReview = latestReview
        self.due = due
        self.duePosition = duePosition
        self.intervalDays = intervalDays
        self.easePermille = easePermille
        self.reviewCount = reviewCount
        self.lapses = lapses
        self.averageSeconds = averageSeconds
        self.totalSeconds = totalSeconds
        self.retrievability = retrievability
        self.stability = stability
        self.difficulty = difficulty
        self.reviews = reviews
    }
}
