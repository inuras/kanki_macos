//
//  ConfigRequests.swift
//  AnkiProtoBridge
//

import Foundation
public import AnkiBackend
public import AnkiKit
import AnkiProto
import SwiftProtobuf

// MARK: - getPreferences

extension Request where Response == CollectionPreferences {
    /// Reads the collection-wide preferences (`ConfigService.GetPreferences`).
    public static var getPreferences: Self {
        .empty(
            serviceId: ServiceID.config,
            methodId: ConfigMethod.getPreferences,
            decode: { bytes in
                let proto = try Anki_Config_Preferences(serializedBytes: bytes)
                return CollectionPreferences(
                    rolloverHour: Int(proto.scheduling.rollover),
                    learnAheadMinutes: Int(proto.scheduling.learnAheadSecs / 60),
                    timeboxMinutes: Int(proto.reviewing.timeLimitSecs / 60),
                    showRemainingDueCounts: proto.reviewing.showRemainingDueCounts,
                    raw: bytes
                )
            }
        )
    }
}

// MARK: - setPreferences

extension Request where Response == Void {
    /// Writes the collection-wide preferences. Starts from the message the
    /// preferences were read from, so fields `CollectionPreferences` does not
    /// mirror keep their values.
    public static func setPreferences(_ preferences: CollectionPreferences) -> Self {
        Self(
            serviceId: ServiceID.config,
            methodId: ConfigMethod.setPreferences,
            encode: {
                var proto = try Anki_Config_Preferences(serializedBytes: preferences.raw)
                proto.scheduling.rollover = UInt32(clamping: min(max(preferences.rolloverHour, 0), 23))
                proto.scheduling.learnAheadSecs = UInt32(clamping: max(preferences.learnAheadMinutes, 0) * 60)
                proto.reviewing.timeLimitSecs = UInt32(clamping: max(preferences.timeboxMinutes, 0) * 60)
                proto.reviewing.showRemainingDueCounts = preferences.showRemainingDueCounts
                return try proto.serializedData()
            },
            decode: { _ in () }
        )
    }
}
