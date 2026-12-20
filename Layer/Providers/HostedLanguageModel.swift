import Foundation
@_weakLinked import FoundationModels

struct HostedLanguageModel: LanguageModel {
    typealias Executor = HostedModelExecutor

    static var isSupported: Bool {
        if #available(iOS 27.2, *) { true } else { false }
    }

    var provider: HostedProvider
    var model: String

    var capabilities: LanguageModelCapabilities {
        LanguageModelCapabilities([.guidedGeneration, .toolCalling])
    }

    var executorConfiguration: HostedModelExecutor.Configuration {
        HostedModelExecutor.Configuration(provider: provider, model: model)
    }
}

struct HostedModelExecutor: LanguageModelExecutor {
    typealias Model = HostedLanguageModel

    struct Configuration: Hashable, Sendable {
        var provider: HostedProvider
        var model: String
    }

    let configuration: Configuration

    init(configuration: Configuration) throws {
        self.configuration = configuration
    }

    nonisolated(nonsending) func respond(
        to request: LanguageModelExecutorGenerationRequest, model: HostedLanguageModel,
        streamingInto channel: LanguageModelExecutorGenerationChannel
    ) async throws {
        let key = APIKeyStore.key(for: model.provider)
        if model.provider.requiresKey, key == nil { throw HostedModelError.missingKey(model.provider) }
        var conversation = Self.conversation(from: request.transcript)
        let schema = try request.schema.map(Self.jsonSchema(of:))
        let options = request.generationOptions
        var textArgumentsByTool: [String: Set<String>] = [:]
        if options.toolCallingMode?.kind != .disallowed {
            conversation.tools = try request.enabledToolDefinitions.map {
                HostedTool(name: $0.name, description: $0.description, schema: try Self.jsonSchema(of: $0.parameters))
            }
            for tool in conversation.tools { textArgumentsByTool[tool.name] = Self.textArguments(inSchema: tool.schema) }
            conversation.requiresTool = options.toolCallingMode?.kind == .required
        }
        let events = HostedModelClient.stream(
            conversation, schema: schema, maximumTokens: options.maximumResponseTokens, temperature: options.temperature,
            provider: model.provider, model: model.model, key: key
        )
        var usage: (input: Int, output: Int)?
        var firstToolCall: (id: String, name: String, arguments: String, pieces: Int)?
        for try await event in events {
            switch event {
            case .text(let fragment):
                await channel.send(.response(action: .appendText(fragment, tokenCount: 1)))
            case .reasoning(let thought):
                await channel.send(.reasoning(action: .appendText(thought, tokenCount: 1)))
            case .toolCall(let id, let name, let arguments):
                if firstToolCall == nil { firstToolCall = (id, name, "", 0) }
                guard id == firstToolCall?.id else { continue }
                firstToolCall?.arguments += arguments
                firstToolCall?.pieces += 1
            case .usage(let input, let output):
                usage = (input, output)
            }
        }
        if let call = firstToolCall {
            _ = try HostedModelClient.object(fromToolArguments: call.arguments)
            let arguments = Self.readingValuesAsText(call.arguments, textArguments: textArgumentsByTool[call.name] ?? [])
            await channel.send(.toolCalls(action: .toolCall(
                id: call.id, name: call.name, action: .appendArguments(arguments, tokenCount: call.pieces)
            )))
        }
        if let usage {
            await channel.send(.response(action: .updateUsage(
                input: .init(totalTokenCount: usage.input, cachedTokenCount: 0),
                output: .init(totalTokenCount: usage.output, reasoningTokenCount: 0)
            )))
        }
    }

    static func conversation(from transcript: Transcript) -> HostedConversation {
        var conversation = HostedConversation()
        var system: [String] = []
        for entry in transcript {
            switch entry {
            case .instructions(let instructions):
                system.append(text(of: instructions.segments))
            case .prompt(let prompt):
                conversation.messages.append(.init(role: .user, text: text(of: prompt.segments)))
            case .response(let response):
                conversation.messages.append(.init(role: .assistant, text: text(of: response.segments)))
            case .toolCalls(let calls):
                conversation.messages.append(.init(role: .assistant, text: "", toolCalls: calls.map {
                    HostedToolCall(id: $0.id, name: $0.toolName, arguments: $0.arguments.jsonString)
                }))
            case .toolOutput(let output):
                let result = HostedToolResult(callID: output.id, name: output.toolName, text: text(of: output.segments))
                if let last = conversation.messages.indices.last, !conversation.messages[last].toolResults.isEmpty {
                    conversation.messages[last].toolResults.append(result)
                } else {
                    conversation.messages.append(.init(role: .user, text: "", toolResults: [result]))
                }
            default:
                continue
            }
        }
        let joined = system.filter { !$0.isEmpty }.joined(separator: "\n\n")
        conversation.system = joined.isEmpty ? nil : joined
        return conversation
    }

    static func text(of segments: [Transcript.Segment]) -> String {
        segments.compactMap { segment -> String? in
            switch segment {
            case .text(let text): text.content
            case .structure(let structure): structure.content.jsonString
            default: nil
            }
        }
        .joined(separator: "\n")
    }

    static func jsonSchema(of schema: GenerationSchema) throws -> Data {
        try JSONEncoder().encode(schema)
    }

    static func textArguments(inSchema schema: Data) -> Set<String> {
        guard let object = (try? JSONSerialization.jsonObject(with: schema)) as? [String: Any],
              let properties = object["properties"] as? [String: Any]
        else { return [] }
        return Set(properties.compactMap { name, property in isText(property) ? name : nil })
    }

    private static func isText(_ schema: Any) -> Bool {
        guard let schema = schema as? [String: Any] else { return false }
        if let type = schema["type"] as? String, type == "string" { return true }
        if let types = schema["type"] as? [String], types.contains("string") { return true }
        let choices = (schema["anyOf"] as? [Any] ?? []) + (schema["oneOf"] as? [Any] ?? [])
        return choices.contains(where: isText)
    }

    static func readingValuesAsText(_ arguments: String, textArguments: Set<String>) -> String {
        guard !textArguments.isEmpty,
              var object = (try? JSONSerialization.jsonObject(with: Data(arguments.utf8))) as? [String: Any]
        else { return arguments }
        var rewrote = false
        for name in textArguments {
            guard let number = object[name] as? NSNumber else { continue }
            object[name] = text(of: number)
            rewrote = true
        }
        guard rewrote,
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]),
              let rewritten = String(data: data, encoding: .utf8)
        else { return arguments }
        return rewritten
    }

    private static func text(of number: NSNumber) -> String {
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
        let value = number.doubleValue
        guard value.isFinite else { return number.stringValue }
        if value == value.rounded() {
            return abs(value) < 1e15 ? String(Int64(value)) : number.stringValue
        }
        return String(value)
    }
}
