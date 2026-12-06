import ProjectDescription
import ProjectDescriptionHelpers

// Keep these flags on both the app and its hosted tests: Swift's dependency
// scanner needs the C++ flag as well as the build setting for CHoshiDicts.
let cxxSettings: SettingsDictionary = [
    "SWIFT_CXX_INTEROPERABILITY_MODE": "default",
    "CLANG_CXX_LANGUAGE_STANDARD": "c++20",
    "CLANG_CXX_LIBRARY": "libc++",
    "OTHER_SWIFT_FLAGS": "$(inherited) -cxx-interoperability-mode=default",
]

// Every executable that links the static first-party frameworks needs this.
// `DeckClient+Live.swift` and `StatsClient+Live.swift` hold nothing but a
// `DependencyKey` conformance; no symbol in them is referenced, so ld drops
// the archive member and swift-dependencies falls back to the unimplemented
// test client ("DependenciesMacros.Unimplemented error 1" at runtime). `-ObjC`
// loads every member that carries Objective-C/Swift image info, which keeps
// the conformances. See agents/known-issues.md.
let staticLinkSettings: SettingsDictionary = [
    "OTHER_LDFLAGS": "$(inherited) -ObjC",
]

let project = Project(
    name: "AmgiApp",
    options: .options(
        automaticSchemesOptions: .disabled,
        disableSynthesizedResourceAccessors: true
    ),
    settings: AmgiModule.settings,
    targets: [
        .target(
            name: "AmgiApp",
            destinations: .iOS,
            product: .app,
            bundleId: "com.amgiapp.AmgiApp",
            deploymentTargets: .iOS("18.0"),
            infoPlist: .file(path: "Info.plist"),
            sources: [.glob("Sources/**", excluding: ["Sources/Widgets/**", "Sources/Watch/**", "Sources/Mac/**"])],
            resources: [
                "Resources/Assets.xcassets",
                "Resources/AppIcons/**",
                .folderReference(path: "Resources/mathjax"),
                .folderReference(path: "Resources/Review"),
                .folderReference(path: "Resources/Fonts"),
                .folderReference(path: "Resources/EPUBReader"),
            ],
            entitlements: .file(path: "AmgiApp.entitlements"),
            dependencies: [
                .project(target: "RootFeature", path: .relativeToRoot("AmgiFeatures")),
                .project(target: "IntentsFeature", path: .relativeToRoot("AmgiFeatures")),
                .sdk(name: "WidgetKit", type: .framework),
                .target(name: "AmgiWidget"),
            ],
            settings: .settings(base: cxxSettings.merging(staticLinkSettings).merging([
                "ASSETCATALOG_COMPILER_APPICON_NAME": "Dojang",
                "ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES[sdk=iphone*]": "Handwritten DeepTeal Midnight Celadon Persimmon",
            ]) { _, value in value })
        ),
        .target(
            name: "AmgiWidget",
            destinations: .iOS,
            product: .appExtension,
            bundleId: "com.amgiapp.AmgiApp.widget",
            deploymentTargets: .iOS("18.0"),
            infoPlist: .file(path: "Sources/Widgets/Info.plist"),
            sources: ["Sources/Widgets/**"],
            entitlements: .file(path: "AmgiWidget.entitlements"),
            dependencies: [
                .project(target: "WidgetFeature", path: .relativeToRoot("AmgiFeatures")),
                .sdk(name: "WidgetKit", type: .framework),
                .sdk(name: "SwiftUI", type: .framework),
            ]
        ),
        .target(
            name: "AmgiWatchApp",
            destinations: [.appleWatch],
            product: .app,
            bundleId: "com.amgiapp.AmgiApp.watch",
            deploymentTargets: .watchOS("11.0"),
            infoPlist: .extendingDefault(with: [
                "CFBundleShortVersionString": "$(MARKETING_VERSION)",
                "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
                "WKCompanionAppBundleIdentifier": "com.amgiapp.AmgiApp",
            ]),
            sources: ["Sources/Watch/**"],
            dependencies: [
                .project(target: "AnkiKit", path: .relativeToRoot(".")),
                .project(target: "Theme", path: .relativeToRoot("AmgiUI")),
                .project(target: "UI", path: .relativeToRoot("AmgiUI")),
                .project(target: "AnkiServices", path: .relativeToRoot(".")),
                .project(target: "AnkiClients", path: .relativeToRoot(".")),
                .project(target: "AnkiSync", path: .relativeToRoot(".")),
                .project(target: "AnkiBackend", path: .relativeToRoot(".")),
                .project(target: "AmgiCardWeb", path: .relativeToRoot(".")),
                .project(target: "AppCore", path: .relativeToRoot("AmgiFeatures")),
                .project(target: "StatsCharts", path: .relativeToRoot("AmgiFeatures")),
                .project(target: "ReviewCore", path: .relativeToRoot("AmgiFeatures")),
                .project(target: "WatchFeature", path: .relativeToRoot("AmgiFeatures")),
                .external(name: "SwiftNavigation"),
                .external(name: "Sharing"),
            ],
            settings: .settings(base: staticLinkSettings.merging([
                "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
                "SKIP_INSTALL": "YES",
            ]) { _, value in value })
        ),
        .target(
            name: "AmgiMac",
            destinations: [.mac],
            product: .app,
            bundleId: "com.azizkhalfat.Kanki",
            deploymentTargets: .macOS("15.0"),
            infoPlist: .extendingDefault(with: [
                "CFBundleDisplayName": "Kanki",
                "CFBundleName": "Kanki",
                "CFBundleShortVersionString": "$(MARKETING_VERSION)",
                "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
                "LSApplicationCategoryType": "public.app-category.education",
                // Shown by the standard About panel, with Credits.rtf below it.
                "NSHumanReadableCopyright": "© 2026 Aziz Khalfat. Licensed under the GNU AGPL v3.",
                // Lets Finder open .apkg files with the app (double-click, drop on the Dock icon).
                "CFBundleDocumentTypes": .array([
                    .dictionary([
                        "CFBundleTypeName": "Anki Deck Package",
                        "CFBundleTypeRole": "Viewer",
                        "LSHandlerRank": "Alternate",
                        "LSItemContentTypes": .array(["com.azizkhalfat.kanki.anki-package"]),
                    ]),
                    .dictionary([
                        "CFBundleTypeName": "Anki Collection Package",
                        "CFBundleTypeRole": "Viewer",
                        "LSHandlerRank": "Alternate",
                        "LSItemContentTypes": .array(["com.azizkhalfat.kanki.anki-collection-package"]),
                    ]),
                ]),
                "UTImportedTypeDeclarations": .array([
                    .dictionary([
                        "UTTypeIdentifier": "com.azizkhalfat.kanki.anki-package",
                        "UTTypeDescription": "Anki Deck Package",
                        "UTTypeConformsTo": .array(["public.data", "public.archive"]),
                        "UTTypeTagSpecification": .dictionary([
                            "public.filename-extension": .array(["apkg"]),
                        ]),
                    ]),
                    .dictionary([
                        "UTTypeIdentifier": "com.azizkhalfat.kanki.anki-collection-package",
                        "UTTypeDescription": "Anki Collection Package",
                        "UTTypeConformsTo": .array(["public.data", "public.archive"]),
                        "UTTypeTagSpecification": .dictionary([
                            "public.filename-extension": .array(["colpkg"]),
                        ]),
                    ]),
                ]),
            ]),
            sources: ["Sources/Mac/**"],
            // No Fonts folder: the bundled Korean fonts serve the iOS EPUB
            // reader's font picker, which the Mac app doesn't have (3.1 MB).
            resources: [
                "Resources/MacAssets.xcassets",
                "Resources/Mac/Credits.rtf",
                // The interface's translations. SwiftUI looks strings up in
                // the app bundle, so this one catalog also covers MacFeature
                // and the statistics charts.
                "Resources/Mac/Localizable.xcstrings",
                .folderReference(path: "Resources/mathjax"),
            ],
            entitlements: .file(path: "AmgiMac.entitlements"),
            dependencies: [
                .project(target: "MacFeature", path: .relativeToRoot("AmgiFeatures")),
                .project(target: "AppCore", path: .relativeToRoot("AmgiFeatures")),
                .project(target: "AnkiBackend", path: .relativeToRoot(".")),
                .project(target: "AnkiClients", path: .relativeToRoot(".")),
                .project(target: "Theme", path: .relativeToRoot("AmgiUI")),
                .external(name: "Dependencies"),
            ],
            settings: .settings(base: staticLinkSettings.merging([
                // The target keeps its AmgiMac name; the shipped app is Kanki.app.
                "PRODUCT_NAME": "Kanki",
                "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
                // Off while Kanki is signed ad hoc (no paid Developer ID): under
                // the hardened runtime, library validation refuses to load the
                // ad-hoc-signed AnkiRustLib.framework ("different Team IDs") and
                // the app dies at launch. Turn it on together with Developer ID
                // signing; notarization requires it.
                "ENABLE_HARDENED_RUNTIME": "NO",
            ]) { _, value in value }, configurations: [
                .debug(name: .debug),
                // Strip the symbol table from every Release build, not only
                // archives: an unstripped Kanki binary is 24 MB, stripped
                // 9 MB. Crash reports still symbolicate from the dSYM.
                .release(name: .release, settings: ["DEPLOYMENT_POSTPROCESSING": "YES"]),
            ])
        ),
        .target(
            name: "AmgiAppTests",
            destinations: .iOS,
            product: .unitTests,
            bundleId: "com.amgiapp.AmgiAppTests",
            deploymentTargets: .iOS("18.0"),
            sources: ["Tests/AmgiAppTests/**"],
            resources: ["Tests/AmgiAppTests/*.mp3", "Tests/AmgiAppTests/*.zip"],
            dependencies: [.target(name: "AmgiApp")],
            settings: .settings(base: cxxSettings)
        ),
        .target(
            name: "AmgiAppUITests",
            destinations: .iOS,
            product: .uiTests,
            bundleId: "com.amgiapp.AmgiAppUITests",
            deploymentTargets: .iOS("18.0"),
            sources: ["Tests/AmgiAppUITests/**"],
            dependencies: [.target(name: "AmgiApp")]
        ),
    ],
    schemes: [
        .scheme(
            name: "AmgiMac",
            buildAction: .buildAction(targets: ["AmgiMac"]),
            runAction: .runAction(configuration: .debug, executable: "AmgiMac"),
            archiveAction: .archiveAction(configuration: .release),
            profileAction: .profileAction(configuration: .release, executable: "AmgiMac"),
            analyzeAction: .analyzeAction(configuration: .debug)
        ),
        .scheme(
            name: "AmgiWatchApp",
            buildAction: .buildAction(targets: ["AmgiWatchApp"]),
            runAction: .runAction(configuration: .debug),
            archiveAction: .archiveAction(configuration: .release),
            profileAction: .profileAction(configuration: .release),
            analyzeAction: .analyzeAction(configuration: .debug)
        ),
    ],
    resourceSynthesizers: []
)
