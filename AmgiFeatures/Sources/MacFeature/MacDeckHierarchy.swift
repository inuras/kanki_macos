//
//  MacDeckHierarchy.swift
//  MacFeature
//

import AnkiKit
import Foundation

/// Anki names a subdeck by its full path, `Parent::Child::Grandchild`.
/// These helpers keep that path out of what the user reads: the UI shows
/// the leaf name inside the tree, and `Parent › Child` wherever a deck
/// appears outside it.
enum DeckPath {
    static let separator = "::"

    static func components(_ fullName: String) -> [String] {
        fullName.components(separatedBy: separator)
    }

    /// `Japanese::Vocab` → `Japanese › Vocab`.
    static func display(_ fullName: String) -> String {
        components(fullName).joined(separator: " › ")
    }

    /// The last component: what the deck is called inside its parent.
    static func leaf(_ fullName: String) -> String {
        components(fullName).last ?? fullName
    }

    /// The parent's full name, or nil for a top-level deck.
    static func parent(_ fullName: String) -> String? {
        let parts = components(fullName)
        guard parts.count > 1 else { return nil }
        return parts.dropLast().joined(separator: separator)
    }

    /// Joins a parent and a leaf name into a full name. The leaf is trimmed
    /// and may itself contain `::`, which nests it further, as in Anki.
    static func join(parent: String?, leaf: String) -> String {
        let leaf = leaf.trimmingCharacters(in: .whitespaces)
        guard let parent, !parent.isEmpty else { return leaf }
        return parent + separator + leaf
    }

    /// True when `fullName` is `ancestor` or sits anywhere below it.
    static func isSelfOrDescendant(_ fullName: String, of ancestor: String) -> Bool {
        fullName == ancestor || fullName.hasPrefix(ancestor + separator)
    }
}

/// One row of a flattened deck tree, for pickers that list every deck.
struct DeckPickerItem: Identifiable, Hashable {
    let id: DeckID
    let fullName: String
    let depth: Int

    var leaf: String { DeckPath.leaf(fullName) }
    var display: String { DeckPath.display(fullName) }
}

extension DeckTreeNode {
    /// `List(children:)` and `OutlineGroup` treat `nil` as a leaf; an empty
    /// array would still draw a disclosure triangle.
    var childNodes: [DeckTreeNode]? {
        children.isEmpty ? nil : children
    }

    var hasChildren: Bool { !children.isEmpty }
}

extension Array where Element == DeckTreeNode {
    /// Depth-first, in tree order: each parent directly above its children.
    func pickerItems(depth: Int = 0) -> [DeckPickerItem] {
        flatMap { node in
            [DeckPickerItem(id: node.id, fullName: node.fullName, depth: depth)]
                + node.children.pickerItems(depth: depth + 1)
        }
    }

    func node(withID id: DeckID) -> DeckTreeNode? {
        for node in self {
            if node.id == id { return node }
            if let match = node.children.node(withID: id) { return match }
        }
        return nil
    }

    /// The chain of nodes from the top level down to `id`, inclusive.
    func path(to id: DeckID) -> [DeckTreeNode]? {
        for node in self {
            if node.id == id { return [node] }
            if let rest = node.children.path(to: id) { return [node] + rest }
        }
        return nil
    }
}
