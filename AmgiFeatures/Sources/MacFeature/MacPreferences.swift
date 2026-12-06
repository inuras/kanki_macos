//
//  MacPreferences.swift
//  MacFeature
//

import AppCore
import Foundation
import UniformTypeIdentifiers

/// Mac-only preference keys. Shared review keys come from
/// `ReviewPreferences.Keys`; both are stored in `AppGroup.defaults`, like
/// `ThemeManager`.
enum MacPreferences {
    static let autoplayAudio = "mac_review_autoplay_audio"
}

extension UTType {
    /// Declared in the Mac target's Info.plist (`UTImportedTypeDeclarations`).
    static let ankiPackage = UTType(importedAs: "com.azizkhalfat.kanki.anki-package")
    /// A whole-collection backup (`.colpkg`); importing one replaces the collection.
    static let ankiCollectionPackage = UTType(importedAs: "com.azizkhalfat.kanki.anki-collection-package")
}
