//
//  MacUpdateViews.swift
//  MacFeature
//

import AppKit
import SwiftUI
import Theme

extension View {
    /// The update offer and the answers to Kanki ▸ Check for Updates…,
    /// shown over the main window. Also starts the once-a-day check.
    func macUpdatePrompts() -> some View {
        modifier(MacUpdatePrompts())
    }
}

private struct MacUpdatePrompts: ViewModifier {
    @Bindable private var updater = MacUpdater.shared

    func body(content: Content) -> some View {
        content
            .sheet(item: $updater.available) { release in
                MacUpdateSheet(release: release, currentVersion: updater.currentVersion)
            }
            .alert(
                outcomeTitle,
                isPresented: Binding(
                    get: { updater.outcome != nil },
                    set: { if !$0 { updater.outcome = nil } }
                ),
                presenting: updater.outcome
            ) { _ in
                Button("OK") {}
            } message: { outcome in
                Text(outcomeMessage(outcome))
            }
            .task { await updater.runAutomaticChecks() }
    }

    private var outcomeTitle: LocalizedStringKey {
        switch updater.outcome {
        case .failed: "Couldn't check for updates"
        case .upToDate, nil: "Kanki is up to date"
        }
    }

    private func outcomeMessage(_ outcome: MacUpdater.Outcome) -> String {
        switch outcome {
        case .upToDate(let version):
            String(localized: "Version \(version) is the newest version.")
        case .failed(let message):
            message
        }
    }
}

/// Offers a newer release: its notes, and where to get it.
private struct MacUpdateSheet: View {
    let release: MacUpdater.Release
    let currentVersion: String

    @Environment(\.palette) private var palette
    private let updater = MacUpdater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: AmgiSpacing.lg) {
            header
            if !release.notes.isEmpty {
                notes
            }
            Text("Open the downloaded Kanki.dmg, quit Kanki, then drag the new Kanki into Applications to replace this one.")
                .amgiFont(.caption)
                .foregroundStyle(palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            buttons
        }
        .padding(AmgiSpacing.xl)
        .frame(width: 540)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: AmgiSpacing.md) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AmgiSpacing.xs) {
                Text("Kanki \(release.version) is available")
                    .amgiFont(.cardTitle)
                Text("You have version \(currentVersion).")
                    .amgiFont(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
    }

    private var notes: some View {
        ScrollView {
            Text(Self.renderedNotes(release.notes))
                .amgiFont(.caption)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(AmgiSpacing.md)
        }
        .frame(height: 240)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: AmgiRadius.small))
        .overlay {
            RoundedRectangle(cornerRadius: AmgiRadius.small)
                .strokeBorder(palette.border)
        }
    }

    private var buttons: some View {
        HStack {
            Button("Skip This Version") { updater.skip(release) }
            Button("Release Notes on GitHub") { updater.openReleasePage(release) }
            Spacer()
            Button("Later") { updater.remindLater() }
                .keyboardShortcut(.cancelAction)
            Button("Download") { updater.download(release) }
                .keyboardShortcut(.defaultAction)
        }
    }

    /// Release notes are GitHub Markdown. Text renders inline Markdown only,
    /// so a heading line becomes a bold line rather than showing its `#`s.
    private static func renderedNotes(_ markdown: String) -> AttributedString {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                let trimmed = line.drop(while: { $0 == "#" })
                guard trimmed.count < line.count, trimmed.first == " " else { return String(line) }
                return "**\(trimmed.dropFirst())**"
            }
        let text = lines.joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
