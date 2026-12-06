//
//  FilteredDeckRequests.swift
//  AnkiProtoBridge
//

import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

extension Request where Response == FilteredDeckSpec {
    /// The settings of a filtered deck, or the defaults for a new one when
    /// `deckId` is 0 (Anki fills in a search from the current deck).
    public static func filteredDeck(deckId: DeckID) -> Self {
        Self(
            serviceId: ServiceID.decks,
            methodId: DecksMethod.getOrCreateFilteredDeck,
            encode: {
                var proto = Anki_Decks_DeckId()
                proto.did = deckId.rawValue
                return try proto.serializedData()
            },
            decode: { bytes in
                let deck = try Anki_Decks_FilteredDeckForUpdate(serializedBytes: bytes)
                let config = deck.config
                return FilteredDeckSpec(
                    id: DeckID(deck.id),
                    name: deck.name,
                    terms: config.searchTerms.map { term in
                        FilteredDeckSpec.Term(
                            search: term.search,
                            limit: Int(term.limit),
                            order: FilteredDeckSpec.Order(rawValue: term.order.rawValue) ?? .random
                        )
                    },
                    reschedule: config.reschedule,
                    previewAgainSeconds: Int(config.previewAgainSecs),
                    previewHardSeconds: Int(config.previewHardSecs),
                    previewGoodSeconds: Int(config.previewGoodSecs),
                    legacyDelays: config.delays,
                    legacyPreviewDelay: Int(config.previewDelay)
                )
            }
        )
    }
}

extension Request where Response == DeckID {
    /// Creates or updates a filtered deck and fills it. Fails when no card
    /// matches, as in Anki.
    public static func saveFilteredDeck(_ spec: FilteredDeckSpec) -> Self {
        Self(
            serviceId: ServiceID.decks,
            methodId: DecksMethod.addOrUpdateFilteredDeck,
            encode: {
                var config = Anki_Decks_Deck.Filtered()
                config.reschedule = spec.reschedule
                config.searchTerms = spec.terms.map { term in
                    var proto = Anki_Decks_Deck.Filtered.SearchTerm()
                    proto.search = term.search
                    proto.limit = UInt32(clamping: term.limit)
                    proto.order = .init(rawValue: term.order.rawValue) ?? .random
                    return proto
                }
                config.previewAgainSecs = UInt32(clamping: spec.previewAgainSeconds)
                config.previewHardSecs = UInt32(clamping: spec.previewHardSeconds)
                config.previewGoodSecs = UInt32(clamping: spec.previewGoodSeconds)
                config.delays = spec.legacyDelays
                config.previewDelay = UInt32(clamping: spec.legacyPreviewDelay)
                var proto = Anki_Decks_FilteredDeckForUpdate()
                proto.id = spec.id.rawValue
                proto.name = spec.name
                proto.config = config
                return try proto.serializedData()
            },
            decode: { bytes in
                DeckID(try Anki_Collection_OpChangesWithId(serializedBytes: bytes).id)
            }
        )
    }
}
