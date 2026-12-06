//
//  MacCoordinator.swift
//  MacFeature
//

import AnkiKit
import Foundation
import Observation

/// What the app's windows tell each other. The main window, Browse and Add
/// Cards are separate scenes, each with its own model; this carries the two
/// things that cross between them.
@Observable @MainActor
final class MacCoordinator {
    static let shared = MacCoordinator()

    /// The last change a window made to the collection (a note added, edited
    /// or deleted, a deck created or renamed, options saved). Other windows
    /// watch it and reload what they show; the window that made it already
    /// has, so it checks `isExternal(to:)` first.
    private(set) var lastChange: Change?

    /// A request for the Browse window to show a deck, set just before the
    /// window is opened or brought forward.
    private(set) var browseRequest: BrowseRequest?

    /// The deck the Add Cards window should switch to, set just before the
    /// window is opened or brought forward.
    private(set) var addCardsRequest: AddCardsRequest?

    struct Change: Equatable {
        let id = UUID()
        /// The model that made the change, or nil when no window owns it.
        let source: ObjectIdentifier?

        func isExternal(to model: AnyObject) -> Bool {
            source != ObjectIdentifier(model)
        }
    }

    struct BrowseRequest: Equatable {
        let id = UUID()
        let deckFullName: String?
        /// An Anki search to run instead of showing a deck.
        var search: String?
    }

    struct AddCardsRequest: Equatable {
        let id = UUID()
        let deckID: DeckID
    }

    private init() {}

    func collectionDidChange(by source: AnyObject? = nil) {
        lastChange = Change(source: source.map(ObjectIdentifier.init))
    }

    func requestBrowse(deckFullName: String?) {
        browseRequest = BrowseRequest(deckFullName: deckFullName)
    }

    func requestBrowse(search: String) {
        browseRequest = BrowseRequest(deckFullName: nil, search: search)
    }

    func requestAddCards(in deckID: DeckID) {
        addCardsRequest = AddCardsRequest(deckID: deckID)
    }
}
