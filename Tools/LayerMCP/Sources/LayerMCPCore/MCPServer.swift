import Foundation

public final class MCPServer {
    public init() {}

    public func handle(_ data: Data) -> Data? {
        let object: [String: Any]
        do {
            object = try JSONRPC.parse(data)
        } catch let failure as JSONRPC.Failure {
            return try? JSONRPC.encode(JSONRPC.error(id: nil, code: failure.code, message: failure.message))
        } catch {
            return try? JSONRPC.encode(JSONRPC.error(id: nil, code: -32700, message: "The request wasn't a JSON object."))
        }
        let id = object["id"]
        guard let method = object["method"] as? String else {
            return try? JSONRPC.encode(JSONRPC.error(id: id, code: -32600, message: "The request needs a method."))
        }
        if method == "notifications/initialized" || method.hasPrefix("notifications/") { return nil }
        do {
            let result = try dispatch(method: method, params: object["params"])
            guard id != nil else { return nil }
            return try JSONRPC.encode(JSONRPC.result(id: id, result))
        } catch let failure as JSONRPC.Failure {
            return try? JSONRPC.encode(JSONRPC.error(id: id, code: failure.code, message: failure.message))
        } catch let failure as LayerEditor.Failure {
            return try? JSONRPC.encode(JSONRPC.result(id: id, [
                "content": [["type": "text", "text": failure.line]],
                "isError": true,
            ]))
        } catch {
            return try? JSONRPC.encode(JSONRPC.error(id: id, code: -32603, message: error.localizedDescription))
        }
    }

    public func run() {
        let input = FileHandle.standardInput
        let output = FileHandle.standardOutput
        while true {
            do {
                guard let message = try JSONRPC.readMessage(from: input) else { break }
                if let reply = handle(message) { JSONRPC.writeMessage(reply, to: output) }
            } catch {
                let reply = (try? JSONRPC.encode(JSONRPC.error(id: nil, code: -32700, message: "The request wasn't a JSON-RPC message."))) ?? Data()
                JSONRPC.writeMessage(reply, to: output)
            }
        }
    }

    private func dispatch(method: String, params: Any?) throws -> Any {
        switch method {
        case "initialize":
            return [
                "protocolVersion": "2024-11-05",
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "LayerMCP", "version": "0.3.0"],
            ]
        case "tools/list":
            return ["tools": tools]
        case "tools/call":
            return try call(params)
        case "ping":
            return [String: String]()
        default:
            throw JSONRPC.Failure(code: -32601, message: "There is no method \(method).")
        }
    }

    private func call(_ params: Any?) throws -> [String: Any] {
        guard let params = params as? [String: Any], let name = params["name"] as? String else {
            throw JSONRPC.Failure(code: -32602, message: "tools/call needs a name.")
        }
        let arguments = params["arguments"]
        guard arguments == nil || arguments is [String: Any] else {
            throw JSONRPC.Failure(code: -32602, message: "The tool arguments weren't a JSON object.")
        }
        let object = arguments as? [String: Any] ?? [:]
        let text: String
        switch name {
        case "inspect":
            text = try inspect(object)
        case "batchEdit":
            text = try batchEdit(object)
        case "generateSwiftUI":
            text = try generate(object)
        default:
            throw JSONRPC.Failure(code: -32602, message: "There is no tool \(name).")
        }
        return ["content": [["type": "text", "text": text]], "isError": false]
    }

    private func inspect(_ arguments: [String: Any]) throws -> String {
        let bundle = try load(arguments)
        let handles = LayerHandles()
        LayerEditor.assign(bundle.content, handles: handles)
        return LayerInspect.report(bundle.content, handles: handles)
    }

    private func batchEdit(_ arguments: [String: Any]) throws -> String {
        var bundle = try load(arguments)
        let handles = LayerHandles()
        LayerEditor.assign(bundle.content, handles: handles)
        let operations = try LayerEditor.operations(from: arguments)
        let delta = try LayerEditor.apply(operations, to: &bundle.content, handles: handles)
        try bundle.save()
        return delta
    }

    private func generate(_ arguments: [String: Any]) throws -> String {
        let bundle = try load(arguments)
        let handles = LayerHandles()
        LayerEditor.assign(bundle.content, handles: handles)
        return try LayerGenerate.swiftUI(for: bundle.content, screen: arguments["screen"] as? String, handles: handles)
    }

    private func load(_ arguments: [String: Any]) throws -> LayerBundle {
        guard let path = arguments["path"] as? String, !path.isEmpty else {
            throw LayerEditor.Failure(line: "Name the .layer bundle's path.")
        }
        do {
            return try LayerBundle.load(from: URL(fileURLWithPath: path))
        } catch {
            throw LayerEditor.Failure(line: "The .layer bundle couldn't be read.")
        }
    }

    private var tools: [[String: Any]] {
        [
            [
                "name": "inspect",
                "description": "Lists a .layer bundle's screens and elements by S1 and E1 handles.",
                "inputSchema": [
                    "type": "object",
                    "properties": ["path": ["type": "string", "description": "The .layer bundle path."]],
                    "required": ["path"],
                ],
            ],
            [
                "name": "batchEdit",
                "description": "Applies add, update, move, delete, restyle and rename to a .layer bundle in one atomic step.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string"],
                        "operations": ["type": "array"],
                    ],
                    "required": ["path", "operations"],
                ],
            ],
            [
                "name": "generateSwiftUI",
                "description": "Prints SwiftUI for a .layer bundle, or for one screen.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string"],
                        "screen": ["type": "string"],
                    ],
                    "required": ["path"],
                ],
            ],
        ]
    }
}
