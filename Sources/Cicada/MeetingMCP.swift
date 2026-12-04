import CoreFoundation
import Foundation

final class MeetingMCP {
    typealias Object = [String: Any]

    struct ToolError: Error {
        let message: String
        init(_ message: String) { self.message = message }
    }

    private static let current = "2026-07-28"
    private static let legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    private static let prefix = "io.modelcontextprotocol/"
    private let info = ["name": "thoth", "version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"]
    private let library: MeetingLibrary
    private let catalog: [Object]
    private var initialized = false

    private init(library: MeetingLibrary, catalog: [Object]) {
        self.library = library
        self.catalog = catalog
    }

    static func configuration(executable: String) -> String {
        let server: Object = ["command": executable, "args": ["--mcp"]]
        let data = try! JSONSerialization.data(withJSONObject: ["mcpServers": ["thoth": server]],
                                               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    static func run() throws {
        var url = Bundle.main.url(forResource: "mcp-tools", withExtension: "json")
        #if DEBUG
        if url == nil {
            let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            url = source.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/mcp-tools.json")
        }
        #endif
        guard let url, let tools = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [Object] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let server = MeetingMCP(library: MeetingLibrary(root: SessionStore.defaultRoot), catalog: tools)
        while let line = readLine() {
            guard let reply = autoreleasepool(invoking: { server.response(to: line) }) else { continue }
            var data = try JSONSerialization.data(withJSONObject: reply, options: [.withoutEscapingSlashes])
            data.append(10)
            try FileHandle.standardOutput.write(contentsOf: data)
        }
    }

    private func response(to line: String) -> Object? {
        func failure(_ code: Int, _ message: String, id: Any = NSNull(), data: Object? = nil) -> Object {
            var error: Object = ["code": code, "message": message]
            error["data"] = data
            return ["jsonrpc": "2.0", "id": id, "error": error]
        }
        guard let raw = try? JSONSerialization.jsonObject(with: Data(line.utf8), options: [.fragmentsAllowed]) else {
            return failure(-32700, "Parse error")
        }
        guard let request = raw as? Object, request["jsonrpc"] as? String == "2.0" else {
            return failure(-32600, "Invalid request")
        }
        guard let method = request["method"] as? String else {
            if request["result"] != nil || request["error"] != nil { return nil }
            return failure(-32600, "Invalid request")
        }
        guard let id = request["id"] else { return nil }
        guard id is String || Self.integer(id) != nil else { return failure(-32600, "Invalid request id") }
        let params = request["params"] as? Object ?? [:]
        guard request["params"] == nil || request["params"] is Object else { return failure(-32602, "Invalid params", id: id) }
        guard params["_meta"] == nil || params["_meta"] is Object else { return failure(-32602, "Invalid metadata", id: id) }
        let meta = params["_meta"] as? Object ?? [:]
        let modern = method == "server/discover" || ["protocolVersion", "clientCapabilities", "clientInfo"].contains { meta[Self.prefix + $0] != nil }
        if modern {
            guard let version = meta[Self.prefix + "protocolVersion"] as? String else { return failure(-32602, "Missing protocol version", id: id) }
            guard version == Self.current else {
                return failure(-32022, "Unsupported protocol version", id: id,
                               data: ["requested": version, "supported": [Self.current] + Self.legacy])
            }
            guard meta[Self.prefix + "clientCapabilities"] is Object else { return failure(-32602, "Missing client capabilities", id: id) }
            if let rawInfo = meta[Self.prefix + "clientInfo"] {
                guard let client = rawInfo as? Object, client["name"] is String, client["version"] is String else {
                    return failure(-32602, "Invalid clientInfo", id: id)
                }
            }
        }
        let capabilities: Object = ["tools": Object()]
        var result: Object
        switch method {
        case "server/discover" where modern:
            result = ["supportedVersions": [Self.current] + Self.legacy, "capabilities": capabilities]
        case "initialize" where !modern:
            guard let requested = params["protocolVersion"] as? String else {
                return failure(-32602, "Missing protocolVersion", id: id)
            }
            result = ["protocolVersion": Self.legacy.contains(requested) ? requested : Self.legacy[0],
                      "capabilities": capabilities, "serverInfo": info]
            initialized = true
        case "ping":
            result = [:]
        case "tools/list", "tools/call":
            guard modern || initialized else { return failure(-32600, "Initialize the MCP session first", id: id) }
            if method == "tools/list" {
                result = ["tools": catalog]
            } else {
                guard let name = params["name"] as? String, let tool = catalog.first(where: { $0["name"] as? String == name }),
                      let schema = tool["inputSchema"] as? Object, let properties = schema["properties"] as? Object else {
                    return failure(-32602, "Unknown tool", id: id)
                }
                guard params["arguments"] == nil || params["arguments"] is Object else {
                    return failure(-32602, "Tool arguments must be an object", id: id)
                }
                do {
                    let arguments = params["arguments"] as? Object ?? [:]
                    guard arguments.keys.allSatisfy({ properties[$0] != nil }) else { throw ToolError("Unknown argument.") }
                    let output = try call(name, arguments: arguments)
                    let data = try JSONSerialization.data(withJSONObject: output, options: [.sortedKeys, .withoutEscapingSlashes])
                    result = ["content": [["type": "text", "text": String(decoding: data, as: UTF8.self)]],
                              "structuredContent": output]
                } catch {
                    let message = (error as? ToolError)?.message ?? "Unable to read the meeting library."
                    result = ["content": [["type": "text", "text": message]], "isError": true]
                }
            }
        default:
            return failure(-32601, "Method not found", id: id)
        }
        if modern {
            result["resultType"] = "complete"
            result["_meta"] = [Self.prefix + "serverInfo": info]
        }
        return ["jsonrpc": "2.0", "id": id, "result": result]
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number as? Int
    }

    private func call(_ name: String, arguments: Object) throws -> Object {
        let offset = Self.integer(arguments["offset"] ?? 0)
        let limit = Self.integer(arguments["limit"] ?? (name == "list_meetings" ? 20 : 50))
        guard let offset, offset >= 0, let limit, (1...100).contains(limit) else {
            throw ToolError("offset must be a nonnegative integer and limit must be between 1 and 100.")
        }
        if name == "list_meetings" {
            guard let query = (arguments["query"] ?? "") as? String else { throw ToolError("query must be a string.") }
            return try library.list(query: query.trimmingCharacters(in: .whitespacesAndNewlines), offset: offset, limit: limit)
        }
        guard let id = arguments["meeting_id"] as? String, !id.isEmpty else { throw ToolError("Supply a meeting_id from list_meetings.") }
        switch name {
        case "get_meeting_notes": return try library.notes(id: id)
        case "get_meeting_transcript": return try library.transcript(id: id, offset: offset, limit: limit)
        default: throw ToolError("Unknown tool.")
        }
    }
}
