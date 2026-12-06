//
//  ImportExportService.swift
//  AnkiServices
//
//  Created by Vladimir Gusev on 01.04.2026.
//

import AnkiBackend
import AnkiProtoBridge
import Foundation
public import AnkiKit
public import Dependencies
import DependenciesMacros

@DependencyClient
public struct ImportExportService: Sendable {
    public var importAnkiPackage: @Sendable (_ path: String) throws -> String
    /// Replaces the whole open collection with a `.colpkg`. A backup of the
    /// current collection is exported next to it first; the returned path
    /// points at that backup.
    public var importCollectionPackage: @Sendable (_ path: String) throws -> String
    public var exportCollectionPackage: @Sendable (_ outPath: String, _ includeMedia: Bool) throws -> Void
    public var exportDeckPackage: @Sendable (
        _ deckId: DeckID,
        _ outPath: String,
        _ withScheduling: Bool,
        _ withDeckConfigs: Bool,
        _ withMedia: Bool,
        _ legacy: Bool
    ) throws -> UInt32

    /// Export the entire current collection as an .apkg suitable for the merge
    /// flow (re-importable into another collection). Always includes media,
    /// scheduling, and deck configs.
    public var exportApkgForMerge: @Sendable (_ outPath: String) throws -> Void

    /// Import an .apkg into the current collection using merge-friendly
    /// options (merge notetypes, update notes/notetypes if newer). Returns
    /// the import log summary string.
    public var importApkgForMerge: @Sendable (_ path: String) throws -> String
}

extension ImportExportService: DependencyKey {
    public static let liveValue: Self = {
        @Dependency(\.ankiBackend) var backend
        return Self(
            importAnkiPackage: { path in
                let log = try backend.invoke(.importAnkiPackage(path: path))
                return "Imported: \(log.newCount) new, \(log.updatedCount) updated, \(log.duplicateCount) duplicates"
            },
            importCollectionPackage: { path in
                guard let colPath = backend.currentCollectionPath,
                      let mediaFolder = backend.currentMediaFolderPath,
                      let mediaDb = backend.currentMediaDbPath else {
                    throw BackendError(kind: .invalidInput, message: "No collection is open")
                }
                // Same safety net as Anki desktop: keep the old collection as a
                // .colpkg in <profile>/backups before overwriting it.
                let backupsDir = URL(fileURLWithPath: colPath).deletingLastPathComponent()
                    .appendingPathComponent("backups", isDirectory: true)
                try FileManager.default.createDirectory(at: backupsDir, withIntermediateDirectories: true)
                let stamp = ISO8601DateFormatter.string(
                    from: Date(), timeZone: .current,
                    formatOptions: [.withFullDate, .withTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
                ).replacingOccurrences(of: ":", with: "-")
                let backupPath = backupsDir.appendingPathComponent("before-import-\(stamp).colpkg").path
                let backup = Result { try backend.invoke(.exportCollectionPackage(outPath: backupPath, includeMedia: false)) }
                try backend.reopenCollection()
                try backup.get()

                // The engine refuses to overwrite an open collection.
                try backend.closeCollection()
                let imported = Result {
                    try backend.invoke(.importCollectionPackage(
                        backupPath: path, colPath: colPath, mediaFolder: mediaFolder, mediaDb: mediaDb
                    ))
                }
                // Reopen whichever collection is on disk now, even if the import failed.
                try backend.reopenCollection()
                try imported.get()
                return backupPath
            },
            exportCollectionPackage: { outPath, includeMedia in
                let export = Result { try backend.invoke(.exportCollectionPackage(outPath: outPath, includeMedia: includeMedia)) }
                try backend.reopenCollection()
                try export.get()
            },
            exportDeckPackage: { deckId, outPath, withScheduling, withDeckConfigs, withMedia, legacy in
                try backend.invoke(.exportAnkiPackage(
                    deckId: deckId,
                    outPath: outPath,
                    withScheduling: withScheduling,
                    withDeckConfigs: withDeckConfigs,
                    withMedia: withMedia,
                    legacy: legacy
                ))
            },
            exportApkgForMerge: { outPath in
                try backend.invoke(.exportAnkiPackageForMerge(outPath: outPath))
            },
            importApkgForMerge: { path in
                let log = try backend.invoke(.importAnkiPackageForMerge(path: path))
                return "Merged: \(log.newCount) new, \(log.updatedCount) updated, \(log.duplicateCount) duplicates"
            }
        )
    }()
}

extension ImportExportService: TestDependencyKey {
    public static let testValue = ImportExportService()
}

extension DependencyValues {
    public var importExportService: ImportExportService {
        get { self[ImportExportService.self] }
        set { self[ImportExportService.self] = newValue }
    }
}
