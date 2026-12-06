//
//  CollectionService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct CollectionService: Sendable {
    public var checkDatabase: @Sendable () throws -> [String]
    public var undoLast: @Sendable () throws -> Void
    /// Collection-wide preferences (next day starts at, learn-ahead limit…).
    public var getPreferences: @Sendable () throws -> CollectionPreferences
    public var setPreferences: @Sendable (_ preferences: CollectionPreferences) throws -> Void
}

extension CollectionService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            checkDatabase: {
                try backend.invoke(.checkDatabase)
            },
            undoLast: {
                try backend.invoke(.undoLastAction)
            },
            getPreferences: {
                try backend.invoke(.getPreferences)
            },
            setPreferences: { preferences in
                try backend.invoke(.setPreferences(preferences))
            }
        )
    }()
}

extension CollectionService: TestDependencyKey {
    public static let testValue = CollectionService()
}

extension DependencyValues {
    public var collectionService: CollectionService {
        get { self[CollectionService.self] }
        set { self[CollectionService.self] = newValue }
    }
}
