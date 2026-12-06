//
//  MCPTools.swift
//  MacFeature
//

import AnkiBackend
import AnkiClients
import AnkiKit
import AnkiServices
import Dependencies
import Foundation

/// The tools Kanki's MCP server offers: read the deck list and note types,
/// create decks, add notes in bulk, search and update notes. Each goes
/// through the same engine clients the app's own windows use.
@MainActor
final class MCPTools {
    @Dependency(\.deckClient) private var deckClient
    @Dependency(\.noteClient) private var noteClient
    @Dependency(\.notesService) private var notesService
    @Dependency(\.notetypesService) private var notetypesService

    static let instructions = """
    Kanki is an Anki-compatible flashcard app. Call list_decks and list_note_types \
    before adding notes. Subdecks use "::" in their names, e.g. "Japanese::Vocab". \
    Field values are HTML (use <br> for line breaks, <b> for bold). Use search_notes \
    to avoid adding duplicates.
    """

    /// Notes per add_notes call.
    private static let maximumBatch = 500

    struct ToolError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    // MARK: - Definitions

    static let names: Set<String> = Set(definitions.compactMap { $0["name"]?.stringValue })

    static let definitions: [JSONValue] = [
        [
            "name": "list_decks",
            "title": "List decks",
            "description": "Lists every deck with its full name (subdecks as Parent::Child) and today's new, learning and due counts.",
            "inputSchema": ["type": "object", "properties": [:]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "create_deck",
            "title": "Create deck",
            "description": "Creates a deck. Use Parent::Child to create a subdeck; missing parents are created too. Returns the existing deck if one already has that name.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "name": ["type": "string", "description": "Full deck name, e.g. \"Japanese::Vocab::N5\"."],
                ],
                "required": ["name"],
            ],
        ],
        [
            "name": "list_note_types",
            "title": "List note types",
            "description": "Lists the note types (such as Basic or Cloze) and the names of their fields, in order.",
            "inputSchema": ["type": "object", "properties": [:]],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "add_notes",
            "title": "Add notes",
            "description": "Adds notes (each makes one or more cards) to a deck, using one note type for the whole batch. Field values are HTML. At most 500 notes per call.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "deck": ["type": "string", "description": "Full deck name. Created if it doesn't exist, unless create_missing_deck is false."],
                    "note_type": ["type": "string", "description": "Note type name from list_note_types, e.g. \"Basic\"."],
                    "notes": [
                        "type": "array",
                        "description": "The notes to add.",
                        "items": [
                            "type": "object",
                            "properties": [
                                "fields": [
                                    "type": "object",
                                    "description": "Field name to HTML value, e.g. {\"Front\": \"chien\", \"Back\": \"dog\"}. The first field must not be empty.",
                                    "additionalProperties": ["type": "string"],
                                ],
                                "tags": ["type": "array", "items": ["type": "string"]],
                            ],
                            "required": ["fields"],
                        ],
                    ],
                    "create_missing_deck": ["type": "boolean", "default": true],
                ],
                "required": ["deck", "note_type", "notes"],
            ],
        ],
        [
            "name": "search_notes",
            "title": "Search notes",
            "description": "Searches notes with Anki search syntax, e.g. \"deck:Japanese dog\", \"tag:verb\", \"front:chien\", \"added:1\". Returns each note's id, note type, fields and tags.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "query": ["type": "string", "description": "Anki search. An empty string matches every note."],
                    "limit": ["type": "integer", "minimum": 1, "maximum": 100, "default": 20],
                ],
                "required": ["query"],
            ],
            "annotations": ["readOnlyHint": true],
        ],
        [
            "name": "update_note",
            "title": "Update note",
            "description": "Changes some fields and/or the tags of an existing note, by id (from search_notes). Fields not given keep their value.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "id": ["type": "integer"],
                    "fields": ["type": "object", "additionalProperties": ["type": "string"]],
                    "tags": ["type": "array", "items": ["type": "string"], "description": "Replaces all of the note's tags."],
                ],
                "required": ["id"],
            ],
        ],
    ]

    // MARK: - Calls

    /// A `tools/call` result. A failure is reported as a tool error the model
    /// can read and correct, not as a protocol error.
    func call(_ name: String, arguments: JSONValue) async -> JSONValue {
        do {
            let result = try await run(name, arguments)
            return [
                "content": [["type": "text", "text": .string(String(decoding: result.encoded(pretty: true), as: UTF8.self))]],
                "isError": false,
            ]
        } catch {
            let message = (error as? ToolError)?.message ?? error.localizedDescription
            return ["content": [["type": "text", "text": .string(message)]], "isError": true]
        }
    }

    private func run(_ name: String, _ arguments: JSONValue) async throws -> JSONValue {
        switch name {
        case "list_decks": try await listDecks()
        case "create_deck": try await createDeck(arguments)
        case "list_note_types": try await listNoteTypes()
        case "add_notes": try await addNotes(arguments)
        case "search_notes": try await searchNotes(arguments)
        case "update_note": try await updateNote(arguments)
        default: throw ToolError("Unknown tool: \(name)")
        }
    }

    // MARK: - Decks

    private func listDecks() async throws -> JSONValue {
        func flatten(_ nodes: [DeckTreeNode]) -> [JSONValue] {
            nodes.flatMap { node -> [JSONValue] in
                let entry: JSONValue = [
                    "name": .string(node.fullName),
                    "new": JSONValue(node.counts.newCount),
                    "learning": JSONValue(node.counts.learnCount),
                    "due": JSONValue(node.counts.reviewCount),
                ]
                return [entry] + flatten(node.children)
            }
        }
        return ["decks": .array(flatten(try await deckClient.fetchTree()))]
    }

    private func createDeck(_ arguments: JSONValue) async throws -> JSONValue {
        let name = try Self.deckName(arguments["name"])
        let (deck, created) = try await resolveDeck(named: name, createIfMissing: true)
        return ["name": .string(deck.name), "id": Self.id(deck.id.rawValue), "created": .bool(created)]
    }

    /// Finds a deck by full name, ignoring case as Anki does, or creates it.
    private func resolveDeck(named name: String, createIfMissing: Bool) async throws -> (DeckInfo, created: Bool) {
        if let existing = try await deckClient.fetchAll().first(where: {
            $0.name.compare(name, options: .caseInsensitive) == .orderedSame
        }) {
            return (existing, false)
        }
        guard createIfMissing else { throw ToolError("No deck is named \"\(name)\". Call list_decks to see the decks.") }
        let creation = try await deckClient.create(name)
        MacCoordinator.shared.collectionDidChange()
        KankiMCPServer.shared.record(
            .deckCreated,
            String(localized: "Created the deck \(DeckPath.display(name))"),
            search: DeckSearch.term(name)
        )
        return (DeckInfo(id: creation.id, name: name), true)
    }

    private static func deckName(_ value: JSONValue?) throws -> String {
        guard let name = value?.stringValue?.trimmingCharacters(in: .whitespaces), !name.isEmpty else {
            throw ToolError("A deck name is required.")
        }
        guard DeckPath.components(name).allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            throw ToolError("\"\(name)\" has an empty part between \"::\" separators.")
        }
        return name
    }

    // MARK: - Note types

    private func noteTypes() async throws -> [NotetypeInfo] {
        let service = notetypesService
        return try await backendOffload {
            try service.getNotetypeNames().map { try service.getNotetype($0.id) }
        }
    }

    private func listNoteTypes() async throws -> JSONValue {
        let types = try await noteTypes()
        return ["note_types": .array(types.map { type in
            ["name": .string(type.name), "fields": .array(type.fieldNames.map(JSONValue.string))]
        })]
    }

    // MARK: - Adding

    private func addNotes(_ arguments: JSONValue) async throws -> JSONValue {
        let deckName = try Self.deckName(arguments["deck"])
        guard let typeName = arguments["note_type"]?.stringValue else { throw ToolError("note_type is required.") }
        guard let notes = arguments["notes"]?.arrayValue, !notes.isEmpty else {
            throw ToolError("notes must be a non-empty array.")
        }
        guard notes.count <= Self.maximumBatch else {
            throw ToolError("At most \(Self.maximumBatch) notes per call; split the batch.")
        }
        let types = try await noteTypes()
        guard let type = types.first(where: { $0.name.compare(typeName, options: .caseInsensitive) == .orderedSame }) else {
            throw ToolError("No note type is named \"\(typeName)\". Available: \(types.map(\.name).joined(separator: ", ")).")
        }
        let createDeck = arguments["create_missing_deck"]?.boolValue ?? true
        let (deck, _) = try await resolveDeck(named: deckName, createIfMissing: createDeck)

        // Check every note before writing any, so a malformed one is reported
        // with its index rather than half a batch landing.
        struct Prepared: Sendable {
            let index: Int
            let fields: [String]
            let tags: [String]
        }
        var prepared: [Prepared] = []
        var failures: [JSONValue] = []
        for (index, note) in notes.enumerated() {
            do {
                let fields = try Self.fieldValues(note["fields"], names: type.fieldNames, existing: nil)
                guard !(fields.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw ToolError("The first field (\(type.fieldNames.first ?? "")) is empty.")
                }
                prepared.append(Prepared(index: index, fields: fields, tags: try Self.tags(note["tags"]) ?? []))
            } catch {
                failures.append(["index": JSONValue(index), "error": .string(Self.message(error))])
            }
        }

        let service = notesService
        let batch = prepared
        let notetypeID = type.id
        let deckID = deck.id
        let writeErrors: [(index: Int, message: String)] = try await backendOffload {
            batch.compactMap { note in
                do {
                    var new = try service.newNote(notetypeID)
                    new.fields = note.fields
                    new.tags = note.tags
                    try service.addNote(new, deckID)
                    return nil
                } catch {
                    return (note.index, error.localizedDescription)
                }
            }
        }
        failures += writeErrors.map { ["index": JSONValue($0.index), "error": .string($0.message)] }
        let added = prepared.count - writeErrors.count
        if added > 0 {
            MacCoordinator.shared.collectionDidChange()
            KankiMCPServer.shared.record(
                .notesAdded,
                String(localized: "Added \(added) notes to \(DeckPath.display(deck.name))"),
                search: "\(DeckSearch.term(deck.name)) added:1"
            )
        }
        if !failures.isEmpty {
            KankiMCPServer.shared.record(.failed, String(localized: "\(failures.count) notes couldn't be added"))
        }
        return [
            "deck": .string(deck.name),
            "note_type": .string(type.name),
            "added": JSONValue(added),
            "failed": .array(failures),
        ]
    }

    /// Field values in the note type's order. Starts from `existing` when
    /// updating, so fields not mentioned keep their value.
    private static func fieldValues(_ value: JSONValue?, names: [String], existing: [String]?) throws -> [String] {
        guard let given = value?.objectValue else { throw ToolError("fields must be an object of field name to value.") }
        var values = existing ?? Array(repeating: "", count: names.count)
        for (name, value) in given {
            guard let index = names.firstIndex(where: { $0.compare(name, options: .caseInsensitive) == .orderedSame }) else {
                throw ToolError("Unknown field \"\(name)\". Fields: \(names.joined(separator: ", ")).")
            }
            guard let text = value.stringValue else { throw ToolError("Field \"\(name)\" must be a string.") }
            values[index] = text
        }
        return values
    }

    /// Tags from an array, or from one space-separated string.
    private static func tags(_ value: JSONValue?) throws -> [String]? {
        guard let value else { return nil }
        if let text = value.stringValue { return text.split(whereSeparator: \.isWhitespace).map(String.init) }
        guard let array = value.arrayValue else { throw ToolError("tags must be an array of strings.") }
        return try array.map { tag in
            guard let text = tag.stringValue, !text.contains(where: \.isWhitespace) else {
                throw ToolError("Each tag must be a string without spaces.")
            }
            return text
        }
    }

    // MARK: - Searching and updating

    private func searchNotes(_ arguments: JSONValue) async throws -> JSONValue {
        guard let query = arguments["query"]?.stringValue else { throw ToolError("query is required.") }
        let limit = min(max(arguments["limit"]?.intValue ?? 20, 1), 100)
        let notes = try await noteClient.searchAll(query, limit)
        let fieldNames = Dictionary(
            try await noteTypes().map { ($0.id, (name: $0.name, fields: $0.fieldNames)) },
            uniquingKeysWith: { first, _ in first }
        )
        return ["notes": .array(notes.map { note in
            let type = fieldNames[note.mid]
            let values = note.flds.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            var fields: [String: JSONValue] = [:]
            for (index, value) in values.enumerated() {
                let name = type?.fields.indices.contains(index) == true ? type!.fields[index] : "Field \(index + 1)"
                fields[name] = .string(value)
            }
            return [
                "id": Self.id(note.id.rawValue),
                "note_type": .string(type?.name ?? ""),
                "fields": .object(fields),
                "tags": .array(note.tags.split(whereSeparator: \.isWhitespace).map { .string(String($0)) }),
            ]
        })]
    }

    private func updateNote(_ arguments: JSONValue) async throws -> JSONValue {
        guard let raw = arguments["id"]?.intValue else { throw ToolError("id is required.") }
        guard var note = try await noteClient.fetch(NoteID(Int64(raw))) else {
            throw ToolError("No note has id \(raw).")
        }
        let service = notetypesService
        let mid = note.mid
        let type = try await backendOffload { try service.getNotetype(mid) }
        if arguments["fields"] != nil {
            var current = note.flds.split(separator: "\u{1f}", omittingEmptySubsequences: false).map(String.init)
            while current.count < type.fieldNames.count { current.append("") }
            let values = try Self.fieldValues(arguments["fields"], names: type.fieldNames, existing: current)
            note.flds = values.joined(separator: "\u{1f}")
        }
        if let tags = try Self.tags(arguments["tags"]) {
            note.tags = " \(tags.joined(separator: " ")) "
        }
        try await noteClient.save(note)
        MacCoordinator.shared.collectionDidChange()
        KankiMCPServer.shared.record(
            .noteUpdated,
            String(localized: "Edited a note"),
            search: "nid:\(note.id.rawValue)"
        )
        return ["id": Self.id(note.id.rawValue), "updated": true]
    }

    // MARK: - Helpers

    /// Anki ids are millisecond timestamps, well inside a JSON number's
    /// exact range.
    private static func id(_ raw: Int64) -> JSONValue {
        .number(Double(raw))
    }

    private static func message(_ error: any Error) -> String {
        (error as? ToolError)?.message ?? error.localizedDescription
    }
}
