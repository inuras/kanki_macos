//
//  CardActionRequests.swift
//  AnkiProtoBridge
//
//  The card and deck operations behind the Mac app's Anki-desktop parity:
//  moving cards between decks, unsuspending, unburying, Custom Study and
//  Card Info.
//

import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

extension Request where Response == Void {
    /// Moves cards to another deck (Browse ▸ Change Deck).
    public static func setDeck(cardIds: [CardID], deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.cards,
            methodId: CardsMethod.setDeck,
            encode: {
                var proto = Anki_Cards_SetDeckRequest()
                proto.cardIds = cardIds.map(\.rawValue)
                proto.deckID = deckId.rawValue
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Unsuspends and unburies the given cards.
    public static func restoreBuriedAndSuspendedCards(cardIds: [CardID]) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.restoreBuriedAndSuspendedCards,
            encode: {
                var proto = Anki_Cards_CardIds()
                proto.cids = cardIds.map(\.rawValue)
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Brings back every card buried in a deck and its subdecks.
    public static func unburyDeck(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.unburyDeck,
            encode: {
                var proto = Anki_Scheduler_UnburyDeckRequest()
                proto.deckID = deckId.rawValue
                proto.mode = .all
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }

    /// Runs one Custom Study option on a deck. Options other than raising a
    /// limit leave a "Custom Study Session" filtered deck as the current deck.
    public static func customStudy(deckId: DeckID, option: CustomStudyOption) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.customStudy,
            encode: {
                var proto = Anki_Scheduler_CustomStudyRequest()
                proto.deckID = deckId.rawValue
                switch option {
                case .increaseNewLimit(let delta): proto.newLimitDelta = Int32(clamping: delta)
                case .increaseReviewLimit(let delta): proto.reviewLimitDelta = Int32(clamping: delta)
                case .reviewForgotten(let days): proto.forgotDays = UInt32(clamping: days)
                case .reviewAhead(let days): proto.reviewAheadDays = UInt32(clamping: days)
                case .previewNew(let days): proto.previewDays = UInt32(clamping: days)
                case .cram(let kind, let limit, let tags):
                    var cram = Anki_Scheduler_CustomStudyRequest.Cram()
                    cram.kind = switch kind {
                    case .new: .new
                    case .due: .due
                    case .review: .review
                    case .all: .all
                    }
                    cram.cardLimit = UInt32(clamping: limit)
                    cram.tagsToInclude = tags
                    proto.cram = cram
                }
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }
}

extension Request where Response == CustomStudyDefaults {
    public static func customStudyDefaults(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.scheduler,
            methodId: SchedulerMethod.customStudyDefaults,
            encode: {
                var proto = Anki_Scheduler_CustomStudyDefaultsRequest()
                proto.deckID = deckId.rawValue
                return try proto.serializedData()
            },
            decode: { bytes in
                let resp = try Anki_Scheduler_CustomStudyDefaultsResponse(serializedBytes: bytes)
                return CustomStudyDefaults(
                    availableNew: Int(resp.availableNew + resp.availableNewInChildren),
                    availableReview: Int(resp.availableReview + resp.availableReviewInChildren),
                    extendNew: Int(resp.extendNew),
                    extendReview: Int(resp.extendReview),
                    tags: resp.tags.map(\.name)
                )
            }
        )
    }
}

extension Request where Response == [CardID] {
    /// Card ids matching an Anki search, such as "nid:1,2,3".
    public static func searchCardIds(query: String) -> Self {
        Self(
            serviceId: ServiceID.search,
            methodId: SearchMethod.searchCards,
            encode: {
                var proto = Anki_Search_SearchRequest()
                proto.search = query.isEmpty ? "deck:*" : query
                return try proto.serializedData()
            },
            decode: { bytes in
                try Anki_Search_SearchResponse(serializedBytes: bytes).ids.map { CardID($0) }
            }
        )
    }
}

extension Request where Response == CardInfo {
    /// Everything Anki's Card Info window shows for one card.
    public static func cardInfo(id: CardID) -> Self {
        Self(
            serviceId: ServiceID.stats,
            methodId: StatsMethod.cardStats,
            encode: {
                var proto = Anki_Cards_CardId()
                proto.cid = id.rawValue
                return try proto.serializedData()
            },
            decode: { bytes in
                let r = try Anki_Stats_CardStatsResponse(serializedBytes: bytes)
                func date(_ seconds: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(seconds)) }
                func reviewKind(_ kind: Anki_Stats_RevlogEntry.ReviewKind) -> CardInfo.Review.Kind {
                    switch kind {
                    case .learning: .learning
                    case .review: .review
                    case .relearning: .relearning
                    case .filtered: .filtered
                    case .manual: .manual
                    case .rescheduled: .rescheduled
                    case .UNRECOGNIZED: .manual
                    }
                }
                return CardInfo(
                    cardID: CardID(r.cardID),
                    noteID: NoteID(r.noteID),
                    deck: r.deck,
                    notetype: r.notetype,
                    cardType: r.cardType,
                    added: date(r.added),
                    firstReview: r.hasFirstReview ? date(r.firstReview) : nil,
                    latestReview: r.hasLatestReview ? date(r.latestReview) : nil,
                    due: r.hasDueDate ? date(r.dueDate) : nil,
                    duePosition: r.hasDuePosition ? Int(r.duePosition) : nil,
                    intervalDays: Int(r.interval),
                    easePermille: Int(r.ease),
                    reviewCount: Int(r.reviews),
                    lapses: Int(r.lapses),
                    averageSeconds: Double(r.averageSecs),
                    totalSeconds: Double(r.totalSecs),
                    retrievability: r.hasFsrsRetrievability ? Double(r.fsrsRetrievability) : nil,
                    stability: r.hasMemoryState ? Double(r.memoryState.stability) : nil,
                    difficulty: r.hasMemoryState ? Double(r.memoryState.difficulty) : nil,
                    reviews: r.revlog.map { entry in
                        CardInfo.Review(
                            date: date(entry.time),
                            kind: reviewKind(entry.reviewKind),
                            button: Int(entry.buttonChosen),
                            intervalSeconds: Int(entry.interval),
                            easePermille: Int(entry.ease),
                            seconds: Double(entry.takenSecs)
                        )
                    }
                )
            }
        )
    }
}
