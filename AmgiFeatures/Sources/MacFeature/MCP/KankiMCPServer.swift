//
//  KankiMCPServer.swift
//  MacFeature
//

import Foundation
import Network
public import Observation

/// An MCP server inside Kanki, so an AI assistant (Claude Code, Claude
/// Desktop, any MCP client) can create decks and add notes in the open
/// collection.
///
/// It speaks MCP's Streamable HTTP transport on 127.0.0.1 only, is off until
/// the user turns it on in Settings ▸ AI, and every request must carry the
/// token shown there. The app hosts it rather than a separate process
/// because only one process may have the collection open.
@Observable @MainActor
public final class KankiMCPServer {
    public static let shared = KankiMCPServer()

    enum Status: Equatable {
        case stopped
        case starting
        case running
        case failed(String)
    }

    private(set) var status: Status = .stopped

    /// What assistants did this session, newest first, so the user can see
    /// (and open in Browse) what an AI changed.
    private(set) var activity: [Activity] = []

    /// The app that connected last, from its `initialize` request.
    private(set) var clientName: String?

    struct Activity: Identifiable, Equatable {
        enum Kind: Equatable {
            case connected, deckCreated, notesAdded, noteUpdated, failed

            var systemImage: String {
                switch self {
                case .connected: "link"
                case .deckCreated: "folder.badge.plus"
                case .notesAdded: "plus.rectangle.on.rectangle"
                case .noteUpdated: "pencil"
                case .failed: "exclamationmark.triangle"
                }
            }
        }

        let id = UUID()
        let date = Date.now
        let kind: Kind
        let text: String
        /// An Anki search that shows what changed, if anything did.
        let search: String?
    }

    static let maximumActivity = 50

    func record(_ kind: Activity.Kind, _ text: String, search: String? = nil) {
        activity.insert(Activity(kind: kind, text: text, search: search), at: 0)
        if activity.count > Self.maximumActivity { activity.removeLast(activity.count - Self.maximumActivity) }
    }

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.enabled)
            applySettings()
        }
    }

    var port: Int {
        didSet {
            defaults.set(port, forKey: Keys.port)
            if isEnabled { start() }
        }
    }

    private(set) var token: String

    /// What a client connects to.
    var endpoint: String { "http://127.0.0.1:\(port)/mcp" }

    static let defaultPort = 47821
    static let portRange = 1024...65535

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private let queue = DispatchQueue(label: "Kanki.MCPServer")
    @ObservationIgnored private let tools = MCPTools()
    @ObservationIgnored private let defaults = UserDefaults.standard

    private enum Keys {
        static let enabled = "mcp.enabled"
        static let port = "mcp.port"
        static let token = "mcp.token"
    }

    /// Protocol revisions this server answers to, newest first.
    private static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    private init() {
        isEnabled = defaults.bool(forKey: Keys.enabled)
        let storedPort = defaults.integer(forKey: Keys.port)
        port = Self.portRange.contains(storedPort) ? storedPort : Self.defaultPort
        if let stored = defaults.string(forKey: Keys.token), !stored.isEmpty {
            token = stored
        } else {
            token = Self.makeToken()
            defaults.set(token, forKey: Keys.token)
        }
    }

    /// Starts or stops the server to match the saved setting. Called once the
    /// collection is open.
    public func applySettings() {
        if isEnabled { start() } else { stop() }
    }

    /// Stops listening without changing the setting, before the app quits.
    func shutDown() {
        stop()
    }

    /// Replaces the token. Clients set up with the old one stop working.
    func regenerateToken() {
        token = Self.makeToken()
        defaults.set(token, forKey: Keys.token)
    }

    private static func makeToken() -> String {
        (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }

    // MARK: - Listener

    private func start() {
        stop()
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else {
            status = .failed(String(localized: "The port number is not valid."))
            return
        }
        let parameters = NWParameters.tcp
        // Loopback only: nothing on the network can reach the collection.
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: port)
        parameters.acceptLocalOnly = true
        parameters.allowLocalEndpointReuse = true

        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            status = .failed(error.localizedDescription)
            return
        }
        status = .starting
        listener.stateUpdateHandler = { [weak self] state in
            let status: Status? = switch state {
            case .ready: .running
            case .failed(let error): .failed(error.localizedDescription)
            case .cancelled: .stopped
            default: nil
            }
            guard let status else { return }
            Task { @MainActor in self?.status = status }
        }
        let queue = queue
        listener.newConnectionHandler = { [weak self] connection in
            HTTPConnection.serve(connection, on: queue) { [weak self] request in
                guard let self else { return .notFound }
                return await self.handle(request)
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func stop() {
        listener?.cancel()
        listener = nil
        status = .stopped
    }

    // MARK: - HTTP

    private func handle(_ request: HTTPRequest) async -> HTTPResponse {
        guard request.path == "/mcp" else { return .notFound }
        // A web page must not be able to drive the server through the
        // browser (DNS rebinding): only local origins, or none, are accepted.
        if let origin = request.headers["origin"], !Self.isLocalOrigin(origin) { return .forbidden }
        guard request.headers["authorization"] == "Bearer \(token)" else { return .unauthorized }
        // No server-initiated stream (GET) and no sessions to end (DELETE).
        guard request.method == "POST" else { return .methodNotAllowed }

        guard let message = try? JSONDecoder().decode(JSONValue.self, from: request.body) else {
            return .json(Self.errorResponse(id: .null, code: -32700, message: "Parse error"))
        }
        if case .array(let batch) = message {
            var responses: [JSONValue] = []
            for item in batch {
                if let response = await respond(to: item) { responses.append(response) }
            }
            return responses.isEmpty ? .accepted : .json(.array(responses))
        }
        guard let response = await respond(to: message) else { return .accepted }
        return .json(response)
    }

    /// "claude-code" → "Claude Code"; names that already read well are kept.
    private static func displayName(ofClient name: String) -> String {
        guard !name.contains(" ") else { return name }
        return name.split(whereSeparator: { $0 == "-" || $0 == "_" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static func isLocalOrigin(_ origin: String) -> Bool {
        guard let host = URL(string: origin)?.host() else { return false }
        return ["localhost", "127.0.0.1", "::1"].contains(host)
    }

    // MARK: - JSON-RPC

    /// The response to one message, or nil for a notification (no `id`) or
    /// a client's own response, which are only acknowledged.
    private func respond(to message: JSONValue) async -> JSONValue? {
        guard let method = message["method"]?.stringValue, let id = message["id"] else { return nil }
        let params = message["params"] ?? [:]
        switch method {
        case "initialize":
            let name = params["clientInfo"]?["title"]?.stringValue ?? params["clientInfo"]?["name"]?.stringValue
            clientName = name.map(Self.displayName(ofClient:))
            // A client reconnects for every conversation: one line per app.
            let line = String(localized: "\(clientName ?? String(localized: "An assistant")) connected")
            if activity.first?.text != line { record(.connected, line) }
            let requested = params["protocolVersion"]?.stringValue
            let version = requested.flatMap { Self.protocolVersions.contains($0) ? $0 : nil }
                ?? Self.protocolVersions[0]
            return Self.result(id: id, [
                "protocolVersion": .string(version),
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": [
                    "name": "kanki",
                    "title": "Kanki",
                    "version": .string(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"),
                ],
                "instructions": .string(MCPTools.instructions),
            ])
        case "ping":
            return Self.result(id: id, [:])
        case "tools/list":
            return Self.result(id: id, ["tools": .array(MCPTools.definitions)])
        case "tools/call":
            guard let name = params["name"]?.stringValue else {
                return Self.errorResponse(id: id, code: -32602, message: "Missing tool name")
            }
            guard MCPTools.names.contains(name) else {
                return Self.errorResponse(id: id, code: -32602, message: "Unknown tool: \(name)")
            }
            return Self.result(id: id, await tools.call(name, arguments: params["arguments"] ?? [:]))
        default:
            return Self.errorResponse(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private static func result(id: JSONValue, _ result: JSONValue) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    private static func errorResponse(id: JSONValue, code: Int, message: String) -> JSONValue {
        ["jsonrpc": "2.0", "id": id, "error": ["code": JSONValue(code), "message": .string(message)]]
    }
}
