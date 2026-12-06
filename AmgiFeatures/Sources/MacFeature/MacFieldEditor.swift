//
//  MacFieldEditor.swift
//  MacFeature
//
//  The note field editor for Add Cards and Browse. Plain text (fields are
//  HTML, line breaks shown as new lines) with desktop Anki's editing keys:
//  ⌘⇧C wraps the selection in the next cloze, ⌘⌥⇧C in the same one,
//  ⌘B / ⌘I / ⌘U wrap it in <b>, <i>, <u>. Images and sounds pasted or
//  dropped in are copied to the media folder and referenced.
//

import AnkiClients
import AppKit
import CryptoKit
import Dependencies
import SwiftUI
import UniformTypeIdentifiers

struct FieldEditor: View {
    @Binding var text: String
    var noteText: () -> String = { "" }
    var focusToken: Int?

    var body: some View {
        FieldTextEditor(text: $text, noteText: noteText, focusToken: focusToken)
            .background(.background, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }
}

struct FieldTextEditor: NSViewRepresentable {
    @Binding var text: String
    /// The whole note's text, so a new cloze takes the next free number.
    var noteText: () -> String = { "" }
    /// Each new value makes this field the first responder.
    var focusToken: Int?

    private static let inset: CGFloat = 6

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FieldTextView {
        let view = FieldTextView(usingTextLayoutManager: false)
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.font = .preferredFont(forTextStyle: .body)
        view.textContainerInset = NSSize(width: Self.inset, height: Self.inset)
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainer?.widthTracksTextView = true
        view.registerForDraggedTypes([.fileURL, .png, .tiff])
        view.delegate = context.coordinator
        view.string = text
        view.owner = context.coordinator
        return view
    }

    func updateNSView(_ view: FieldTextView, context: Context) {
        context.coordinator.parent = self
        if view.string != text {
            view.string = text
            view.invalidateIntrinsicContentSize()
        }
        if let focusToken, focusToken != context.coordinator.lastFocusToken {
            context.coordinator.lastFocusToken = focusToken
            DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: FieldTextView, context: Context) -> CGSize? {
        let width = max(proposal.width ?? 320, 80)
        guard let container = view.textContainer, let layout = view.layoutManager else { return nil }
        container.containerSize = NSSize(width: width - Self.inset * 2, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let height = layout.usedRect(for: container).height + Self.inset * 2
        return CGSize(width: width, height: max(height.rounded(.up), 56))
    }

    static func dismantleNSView(_ view: FieldTextView, coordinator: Coordinator) {
        view.owner = nil
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: FieldTextEditor
        var lastFocusToken: Int?
        @Dependency(\.mediaClient) private var mediaClient

        init(_ parent: FieldTextEditor) {
            self.parent = parent
            lastFocusToken = parent.focusToken
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            view.invalidateIntrinsicContentSize()
        }

        /// The highest cloze number in the note.
        func highestCloze() -> Int {
            let text = parent.noteText() + "\n" + parent.text
            return text.matches(of: #/\{\{c(\d+)::/#).compactMap { Int($0.output.1) }.max() ?? 0
        }

        /// Copies media files into the collection and returns what to put in
        /// the field for them.
        func insertMedia(from urls: [URL]) async -> String? {
            var references: [String] = []
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url),
                      let name = await save(data, preferredName: url.lastPathComponent)
                else { continue }
                references.append(Self.reference(to: name))
            }
            return references.isEmpty ? nil : references.joined(separator: " ")
        }

        func insertImage(_ data: Data, ext: String) async -> String? {
            let name = "paste-\(Self.digest(data).prefix(16)).\(ext)"
            return await save(data, preferredName: name).map(Self.reference(to:))
        }

        /// Saves under the file's own name unless a different file already
        /// has it, as Anki does: then the content hash is added to the name.
        private func save(_ data: Data, preferredName: String) async -> String? {
            var name = preferredName
            if let existing = mediaClient.localURL(name),
               let current = try? Data(contentsOf: existing) {
                if current == data { return name }
                let base = (preferredName as NSString).deletingPathExtension
                let ext = (preferredName as NSString).pathExtension
                name = "\(base)-\(Self.digest(data).prefix(8))" + (ext.isEmpty ? "" : ".\(ext)")
            }
            do {
                try await mediaClient.save(data, name)
                return name
            } catch {
                NSSound.beep()
                return nil
            }
        }

        private static func digest(_ data: Data) -> String {
            Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }

        static func reference(to name: String) -> String {
            let type = UTType(filenameExtension: (name as NSString).pathExtension)
            if let type, type.conforms(to: .audio) || type.conforms(to: .movie) || type.conforms(to: .audiovisualContent) {
                return "[sound:\(name)]"
            }
            let escaped = name.replacingOccurrences(of: "\"", with: "&quot;")
            return "<img src=\"\(escaped)\">"
        }

        static func isMedia(_ url: URL) -> Bool {
            guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .audio) || type.conforms(to: .audiovisualContent)
        }
    }
}

/// The text view behind `FieldEditor`, with Anki's editing keys.
final class FieldTextView: NSTextView {
    weak var owner: FieldTextEditor.Coordinator?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        switch (key, flags) {
        case ("c", [.command, .shift]):
            cloze(sameNumber: false)
            return true
        case ("c", [.command, .shift, .option]):
            cloze(sameNumber: true)
            return true
        case ("b", [.command]):
            wrap("<b>", "</b>")
            return true
        case ("i", [.command]):
            wrap("<i>", "</i>")
            return true
        case ("u", [.command]):
            wrap("<u>", "</u>")
            return true
        default:
            return super.performKeyEquivalent(with: event)
        }
    }

    private func cloze(sameNumber: Bool) {
        let highest = owner?.highestCloze() ?? 0
        let number = sameNumber ? max(highest, 1) : highest + 1
        wrap("{{c\(number)::", "}}")
    }

    /// Wraps the selection (or inserts an empty pair with the caret inside).
    private func wrap(_ open: String, _ close: String) {
        let range = selectedRange()
        let selected = (string as NSString).substring(with: range)
        insertText(open + selected + close, replacementRange: range)
        if selected.isEmpty {
            setSelectedRange(NSRange(location: range.location + (open as NSString).length, length: 0))
        }
    }

    // MARK: Media

    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty, urls.allSatisfy(FieldTextEditor.Coordinator.isMedia) {
            insertMedia(urls)
            return
        }
        if let png = pasteboard.data(forType: .png) {
            insertImage(png, ext: "png")
            return
        }
        if let tiff = pasteboard.data(forType: .tiff),
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            insertImage(png, ext: "png")
            return
        }
        super.paste(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pasteboard = sender.draggingPasteboard
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty, urls.contains(where: FieldTextEditor.Coordinator.isMedia) {
            let point = convert(sender.draggingLocation, from: nil)
            let index = characterIndexForInsertion(at: point)
            setSelectedRange(NSRange(location: index, length: 0))
            insertMedia(urls.filter(FieldTextEditor.Coordinator.isMedia))
            return true
        }
        return super.performDragOperation(sender)
    }

    private func insertMedia(_ urls: [URL]) {
        guard let owner else { return }
        Task { @MainActor in
            if let text = await owner.insertMedia(from: urls) { insertAtSelection(text) }
        }
    }

    private func insertImage(_ data: Data, ext: String) {
        guard let owner else { return }
        Task { @MainActor in
            if let text = await owner.insertImage(data, ext: ext) { insertAtSelection(text) }
        }
    }

    private func insertAtSelection(_ text: String) {
        insertText(text, replacementRange: selectedRange())
    }
}
