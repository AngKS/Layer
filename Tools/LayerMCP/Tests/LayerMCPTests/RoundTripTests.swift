import Foundation
@testable import LayerMCPCore
import Testing

@Suite("Layer MCP round trip")
struct RoundTripTests {
    @Test func inspectEditGenerateAndReload() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LayerMCP-\(UUID().uuidString).layer")
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try LayerBundle.writeSample(to: folder)
        let server = MCPServer()

        let initialized = try reply(server, id: 1, method: "initialize", params: [
            "protocolVersion": "2024-11-05",
            "capabilities": [:] as [String: String],
            "clientInfo": ["name": "test", "version": "1"],
        ])
        let info = try #require(initialized["result"] as? [String: Any])
        #expect((info["serverInfo"] as? [String: Any])?["name"] as? String == "LayerMCP")

        let listed = try reply(server, id: 2, method: "tools/list", params: [:] as [String: String])
        let tools = try #require((listed["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        #expect(Set(tools.compactMap { $0["name"] as? String }) == ["inspect", "batchEdit", "generateSwiftUI"])

        let inspected = try call(server, id: 3, name: "inspect", arguments: ["path": folder.path])
        #expect(inspected.contains("S1"))
        #expect(inspected.contains("E1"))
        #expect(inspected.contains("E2"))
        #expect(inspected.contains("Welcome back"))
        #expect(inspected.contains("Sign in"))

        let edited = try call(server, id: 4, name: "batchEdit", arguments: [
            "path": folder.path,
            "operations": [
                ["op": "rename", "screen": "S1", "name": "Welcome"],
                ["op": "update", "element": "E2", "text": "Continue"],
                ["op": "add", "screen": "S1", "kind": "button", "text": "Cancel"],
            ],
        ])
        #expect(edited.contains("S1"))
        #expect(edited.contains("E2"))
        #expect(!edited.contains("\"kind\""))

        let generated = try call(server, id: 5, name: "generateSwiftUI", arguments: ["path": folder.path, "screen": "S1"])
        #expect(generated.contains("Continue"))
        #expect(generated.contains("Cancel"))
        #expect(generated.contains("struct "))

        let reloaded = try LayerBundle.load(from: folder)
        #expect(reloaded.content.screens.first?.name == "Welcome")
        let words = reloaded.content.screens.first?.root.leaves.map(\.writtenWords) ?? []
        #expect(words.contains("Continue"))
        #expect(words.contains("Cancel"))

        let again = try call(server, id: 6, name: "inspect", arguments: ["path": folder.path])
        #expect(again.contains("Welcome"))
        #expect(again.contains("Continue"))
        #expect(again.contains("Cancel"))
    }

    @Test func aFailedBatchLeavesTheBundleUnchanged() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LayerMCP-\(UUID().uuidString).layer")
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try LayerBundle.writeSample(to: folder)
        let server = MCPServer()
        let result = try callResult(server, id: 1, name: "batchEdit", arguments: [
            "path": folder.path,
            "operations": [
                ["op": "update", "element": "E2", "text": "Continue"],
                ["op": "move", "element": "E9", "x": "10"],
            ],
        ])
        #expect(result["isError"] as? Bool == true)
        let text = ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        #expect(text.contains("Nothing was changed."))
        let after = try LayerBundle.load(from: folder)
        #expect(after.content == before.content)
    }

    @Test func malformedArgumentsAreRefused() throws {
        let server = MCPServer()
        let listed = try reply(server, id: 1, method: "tools/call", params: [
            "name": "inspect",
            "arguments": ["path"],
        ])
        let error = try #require(listed["error"] as? [String: Any])
        #expect(error["message"] as? String == "The tool arguments weren't a JSON object.")

        let raw = try #require(server.handle(Data("[]".utf8)))
        let parsed = try JSONRPC.parse(raw)
        #expect((parsed["error"] as? [String: Any])?["code"] as? Int == -32700)
    }

    private func reply(_ server: MCPServer, id: Int, method: String, params: Any) throws -> [String: Any] {
        let request: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        let data = try JSONRPC.encode(request)
        let response = try #require(server.handle(data))
        return try JSONRPC.parse(response)
    }

    private func call(_ server: MCPServer, id: Int, name: String, arguments: [String: Any]) throws -> String {
        let result = try callResult(server, id: id, name: name, arguments: arguments)
        #expect(result["isError"] as? Bool == false)
        return ((result["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
    }

    private func callResult(_ server: MCPServer, id: Int, name: String, arguments: [String: Any]) throws -> [String: Any] {
        let listed = try reply(server, id: id, method: "tools/call", params: ["name": name, "arguments": arguments])
        return try #require(listed["result"] as? [String: Any])
    }
}
