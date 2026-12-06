//
//  CustomStudy.swift
//  AnkiKit
//

/// One of the options of Anki's Custom Study dialog.
public enum CustomStudyOption: Sendable, Equatable {
    /// Add to today's new-card limit.
    case increaseNewLimit(Int)
    /// Add to today's review limit.
    case increaseReviewLimit(Int)
    /// Study cards answered Again in the last `days` days.
    case reviewForgotten(days: Int)
    /// Review cards due in the next `days` days.
    case reviewAhead(days: Int)
    /// Preview new cards added in the last `days` days.
    case previewNew(days: Int)
    /// Study `limit` cards of one kind, optionally only those with `tags`.
    case cram(CramKind, limit: Int, tags: [String])

    public enum CramKind: Sendable, Equatable, CaseIterable {
        case new, due, review, all
    }

    /// Options other than raising a limit build a filtered deck named
    /// "Custom Study Session".
    public var createsFilteredDeck: Bool {
        switch self {
        case .increaseNewLimit, .increaseReviewLimit: false
        default: true
        }
    }
}

/// What the Custom Study dialog needs to show its limits and tag list.
public struct CustomStudyDefaults: Sendable, Equatable {
    public let availableNew: Int
    public let availableReview: Int
    public let extendNew: Int
    public let extendReview: Int
    public let tags: [String]

    public init(availableNew: Int, availableReview: Int, extendNew: Int, extendReview: Int, tags: [String]) {
        self.availableNew = availableNew
        self.availableReview = availableReview
        self.extendNew = extendNew
        self.extendReview = extendReview
        self.tags = tags
    }
}
