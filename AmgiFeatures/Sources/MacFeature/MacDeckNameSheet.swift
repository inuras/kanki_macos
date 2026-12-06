//
//  MacDeckNameSheet.swift
//  MacFeature
//

import AnkiKit
import SwiftUI

/// Creates a deck, or renames and moves one. Instead of asking the user to
/// type Anki's `Parent::Child` syntax, the parent is a picker and the result
/// is previewed as a path.
struct MacDeckNameSheet: View {
    enum Mode {
        case create
        case rename(DeckTreeNode)
    }

    let mode: Mode
    /// Every deck in tree order.
    let decks: [DeckPickerItem]
    let onSubmit: (_ fullName: String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var parent: String?
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(
        mode: Mode,
        parent: String?,
        decks: [DeckPickerItem],
        onSubmit: @escaping (_ fullName: String) async throws -> Void
    ) {
        self.mode = mode
        self.decks = decks
        self.onSubmit = onSubmit
        switch mode {
        case .create:
            _name = State(initialValue: "")
            _parent = State(initialValue: parent)
        case .rename(let node):
            _name = State(initialValue: DeckPath.leaf(node.fullName))
            _parent = State(initialValue: DeckPath.parent(node.fullName))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2.weight(.semibold))

            Form {
                TextField("Name", text: $name, prompt: Text("Deck name"))
                Picker("Inside", selection: $parent) {
                    Text("Nothing (top level)").tag(String?.none)
                    Divider()
                    ForEach(parentCandidates) { item in
                        Text(item.display).tag(Optional(item.fullName))
                    }
                }
            }
            .formStyle(.columns)
            .onSubmit { submit() }

            VStack(alignment: .leading, spacing: 4) {
                if let fullName {
                    Label {
                        Text(DeckPath.display(fullName))
                            .fontWeight(.medium)
                    } icon: {
                        Image(systemName: parent == nil ? "rectangle.stack" : "folder")
                    }
                }
                Text("A deck inside another is a subdeck: studying the parent also studies it. Anki stores this as Parent::Child.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(submitTitle, action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(fullName == nil || isUnchanged || isSaving)
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private var title: String {
        switch mode {
        case .create: String(localized: "New Deck")
        case .rename(let node): String(localized: "Rename or Move “\(node.name)”")
        }
    }

    private var submitTitle: String {
        switch mode {
        case .create: String(localized: "Create")
        case .rename: String(localized: "Save")
        }
    }

    /// A deck can't be moved inside itself or one of its own subdecks.
    private var parentCandidates: [DeckPickerItem] {
        guard case .rename(let node) = mode else { return decks }
        return decks.filter { !DeckPath.isSelfOrDescendant($0.fullName, of: node.fullName) }
    }

    /// The full name to save, or nil while the name is not valid.
    private var fullName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let parts = DeckPath.components(trimmed)
        guard !trimmed.isEmpty,
              parts.allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty })
        else { return nil }
        return DeckPath.join(parent: parent, leaf: trimmed)
    }

    private var isUnchanged: Bool {
        if case .rename(let node) = mode { return fullName == node.fullName }
        return false
    }

    private func submit() {
        guard let fullName, !isUnchanged, !isSaving else { return }
        isSaving = true
        errorMessage = nil
        Task {
            defer { isSaving = false }
            do {
                try await onSubmit(fullName)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
