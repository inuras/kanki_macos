//
//  PaletteEnvironment.swift
//  Theme
//
//  Created by Vladimir Gusev on 28.04.2026.
//

public import SwiftUI
#if os(macOS)
import AppKit
#endif

public extension EnvironmentValues {
    @Entry var palette: Palette = .vividLight
}

public extension View {
    /// Apply at the app's root view. Reads `ThemeManager` and writes the resolved
    /// `Palette` into the environment plus applies `.preferredColorScheme(...)`
    /// when the user has overridden the system appearance.
    func themedRoot(manager: ThemeManager = .shared) -> some View {
        modifier(ThemedRootModifier(manager: manager))
    }
}

private struct ThemedRootModifier: ViewModifier {
    @Bindable var manager: ThemeManager
    @Environment(\.colorScheme) private var systemScheme

    func body(content: Content) -> some View {
        let palette = manager.palette(for: systemScheme)
        #if os(macOS)
        // On the Mac the appearance is app-wide: `NSApp.appearance` reaches
        // every window, menu, alert and sheet, and setting it back to nil
        // really returns to the system setting, which `.preferredColorScheme`
        // does not reliably do there. The palette also tints the controls and
        // paints the window, since macOS views otherwise keep system colors.
        content
            .environment(\.palette, palette)
            .tint(palette.accent)
            .containerBackground(palette.background, for: .window)
            .onChange(of: manager.appearance, initial: true) { _, appearance in
                NSApplication.shared.appearance = switch appearance {
                case .system: nil
                case .light: NSAppearance(named: .aqua)
                case .dark: NSAppearance(named: .darkAqua)
                }
            }
        #else
        content
            .environment(\.palette, palette)
            .preferredColorScheme(preferredScheme)
        #endif
    }

    private var preferredScheme: ColorScheme? {
        switch manager.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
