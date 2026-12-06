//
//  MCPHTTP.swift
//  MacFeature
//

import Foundation
import Network

/// The little HTTP/1.1 the MCP Streamable HTTP transport needs: one request
/// per connection, a JSON body in, a JSON body out, then close.
struct HTTPRequest: Sendable {
    let method: String
    let path: String
    /// Header names lowercased.
    let headers: [String: String]
    let body: Data

    enum ParseResult: Sendable {
        case incomplete
        case complete(HTTPRequest)
        case invalid
    }

    /// Requests larger than this are refused: a batch of a few hundred notes
    /// is well under it.
    static let maximumSize = 8 * 1024 * 1024

    static func parse(_ data: Data) -> ParseResult {
        guard data.count <= maximumSize else { return .invalid }
        guard let headerEnd = data.firstRange(of: Data("\r\n\r\n".utf8)) else { return .incomplete }
        guard let head = String(data: data[data.startIndex..<headerEnd.lowerBound], encoding: .utf8) else {
            return .invalid
        }
        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        guard requestLine.count >= 2 else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }

        let length = headers["content-length"].flatMap(Int.init) ?? 0
        guard length >= 0, length <= maximumSize else { return .invalid }
        let bodyStart = headerEnd.upperBound
        guard data.distance(from: bodyStart, to: data.endIndex) >= length else { return .incomplete }
        let body = data[bodyStart..<data.index(bodyStart, offsetBy: length)]

        // The query string plays no part in routing.
        let path = String(requestLine[1].split(separator: "?", maxSplits: 1).first ?? "")
        return .complete(HTTPRequest(method: String(requestLine[0]), path: path, headers: headers, body: Data(body)))
    }
}

struct HTTPResponse: Sendable {
    let status: Int
    let reason: String
    var headers: [String: String] = [:]
    var body = Data()

    static func json(_ value: JSONValue) -> HTTPResponse {
        HTTPResponse(status: 200, reason: "OK", headers: ["Content-Type": "application/json"], body: value.encoded())
    }

    static let accepted = HTTPResponse(status: 202, reason: "Accepted")
    static let badRequest = HTTPResponse(status: 400, reason: "Bad Request")
    static let unauthorized = HTTPResponse(
        status: 401, reason: "Unauthorized", headers: ["WWW-Authenticate": "Bearer"]
    )
    static let forbidden = HTTPResponse(status: 403, reason: "Forbidden")
    static let notFound = HTTPResponse(status: 404, reason: "Not Found")
    static let methodNotAllowed = HTTPResponse(status: 405, reason: "Method Not Allowed", headers: ["Allow": "POST"])

    var serialized: Data {
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        var headers = headers
        headers["Content-Length"] = String(body.count)
        headers["Connection"] = "close"
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            head += "\(name): \(value)\r\n"
        }
        head += "\r\n"
        return Data(head.utf8) + body
    }
}

/// Reads one request from a connection, answers it with `handler`, closes.
enum HTTPConnection {
    static func serve(
        _ connection: NWConnection,
        on queue: DispatchQueue,
        handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse
    ) {
        connection.start(queue: queue)
        receive(connection, buffer: Data(), handler: handler)
    }

    private static func receive(
        _ connection: NWConnection,
        buffer: Data,
        handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse
    ) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { data, _, isComplete, error in
            var buffer = buffer
            if let data { buffer.append(data) }
            switch HTTPRequest.parse(buffer) {
            case .complete(let request):
                Task {
                    let response = await handler(request)
                    send(response, on: connection)
                }
            case .invalid:
                send(.badRequest, on: connection)
            case .incomplete:
                if isComplete || error != nil {
                    connection.cancel()
                } else {
                    receive(connection, buffer: buffer, handler: handler)
                }
            }
        }
    }

    private static func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.serialized, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
