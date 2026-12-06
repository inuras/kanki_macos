//
//  CollectionPreferences.swift
//  AnkiKit
//

package import Foundation

/// The collection-wide preferences desktop Anki shows in its Preferences
/// window, the ones stored in (and synced with) the collection rather than
/// on one device.
///
/// Only the fields an app edits are mirrored. A save starts from `raw`, the
/// message as it was read, so every field not mirrored here is written back
/// unchanged.
public struct CollectionPreferences: Sendable, Equatable {
    /// Hour of the day (0–23) at which the next study day starts.
    public var rolloverHour: Int
    /// How far ahead learning cards may be shown when nothing else is due.
    public var learnAheadMinutes: Int
    /// Timebox: how often to report progress during a review session. 0 is off.
    public var timeboxMinutes: Int
    /// Whether the review screen shows the remaining new/learning/due counts.
    public var showRemainingDueCounts: Bool

    package let raw: Data

    package init(
        rolloverHour: Int,
        learnAheadMinutes: Int,
        timeboxMinutes: Int,
        showRemainingDueCounts: Bool,
        raw: Data
    ) {
        self.rolloverHour = rolloverHour
        self.learnAheadMinutes = learnAheadMinutes
        self.timeboxMinutes = timeboxMinutes
        self.showRemainingDueCounts = showRemainingDueCounts
        self.raw = raw
    }
}
