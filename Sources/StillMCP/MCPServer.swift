import Foundation
import StillCore

public struct MCPServer: Sendable {
    static let protocolVersion = "2025-06-18"

    private let tools: MeetingTools

    public init(library: Library) {
        tools = MeetingTools(library: library)
    }

    public func respond(to line: Data) -> Data? {
        guard let request = try? JSONDecoder().decode(JSON.self, from: line), case .object = request else {
            return encode(["jsonrpc": "2.0", "id": .null, "error": ["code": -32700, "message": "Parse error"]])
        }
        guard let id = request["id"], let method = request["method"]?.string else { return nil }

        switch reply(to: method, params: request["params"] ?? [:]) {
        case .success(let result):
            return encode(["jsonrpc": "2.0", "id": id, "result": result])
        case .failure(let error):
            return encode(["jsonrpc": "2.0", "id": id, "error": ["code": .number(Double(error.code)), "message": .string(error.message)]])
        }
    }

    private func reply(to method: String, params: JSON) -> Result<JSON, RPCError> {
        switch method {
        case "initialize":
            return .success([
                "protocolVersion": .string(params["protocolVersion"]?.string ?? Self.protocolVersion),
                "capabilities": ["tools": [:]],
                "serverInfo": ["name": "still", "version": "1.0"],
            ])
        case "ping":
            return .success([:])
        case "tools/list":
            return .success(["tools": .array(MeetingTools.definitions)])
        case "tools/call":
            guard let name = params["name"]?.string else { return .failure(RPCError(code: -32602, message: "Missing tool name")) }
            return .success(tools.call(name, arguments: params["arguments"] ?? [:]))
        default:
            return .failure(RPCError(code: -32601, message: "Method not found: \(method)"))
        }
    }

    private func encode(_ value: JSON) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(value)
    }
}

struct RPCError: Error {
    let code: Int
    let message: String
}
