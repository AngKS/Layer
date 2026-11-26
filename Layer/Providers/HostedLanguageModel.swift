import Foundation
// Weakly linked: the channel calls an executor makes aren't in every iPadOS 27 release
// (they're missing from the 27.0 simulator), so the app must still launch where they're
// absent. Hosted models are only offered where they are, see `isSupported`.
@_weakLinked import FoundationModels

/// A model hosted by Anthropic or OpenAI, as a Foundation Models `LanguageModel`. It goes
/// wherever the on-device `SystemLanguageModel` does: into a `LanguageModelSession`, with
/// the same instructions, prompts, `respond` and `streamResponse` calls, and the same
/// guided generation from a `GenerationSchema` or a `@Generable` type.
///
///     let session = LanguageModelSession(model: HostedLanguageModel(provider: .anthropic, model: "claude-sonnet-4-5"))
///     for try await partial in session.streamResponse(to: "Name this board") { … }
///
/// The framework does the session's bookkeeping (its transcript, parsing structured
/// answers, partial results while streaming); `HostedModelExecutor` turns each request
/// into the provider's own HTTP call and streams the answer back as it arrives.
struct HostedLanguageModel: LanguageModel {
    typealias Executor = HostedModelExecutor

    /// Whether this system's Foundation Models can run a model of the app's own. Before
    /// iPadOS 27.2 only Apple Intelligence is offered.
    static var isSupported: Bool {
        if #available(iOS 27.2, *) { true } else { false }
    }

    var provider: HostedProvider
    var model: String

    var capabilities: LanguageModelCapabilities {
        // Every provider can answer in a JSON structure and call tools. Pictures aren't wired up.
        LanguageModelCapabilities([.guidedGeneration, .toolCalling])
    }

    var executorConfiguration: HostedModelExecutor.Configuration {
        HostedModelExecutor.Configuration(provider: provider, model: model)
    }
}

/// Runs requests for a `HostedLanguageModel`: the transcript becomes the provider's
/// messages, a schema becomes its JSON-structured answer, and the answer streams into the
/// framework's channel one fragment at a time.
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
        // Which of each tool's arguments are text, by its name, to read a number given for one.
        var textArgumentsByTool: [String: Set<String>] = [:]
        // The session's tools go to the provider as its own. When the model asks for
        // one, the session runs it and comes back here with the call and its result in
        // the transcript.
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
                // Providers don't count tokens per fragment; one per fragment is what
                // the framework is told until the real totals arrive with the usage.
                await channel.send(.response(action: .appendText(fragment, tokenCount: 1)))
            case .reasoning(let thought):
                // What a reasoning model thought before answering goes into the
                // transcript as reasoning, apart from the answer.
                await channel.send(.reasoning(action: .appendText(thought, tokenCount: 1)))
            case .toolCall(let id, let name, let arguments):
                // One tool an answer. The session runs tools asked for together at the
                // same time and in no fixed order, and a server may ask for several
                // however it was told. The rest are left: the model asks for the next
                // when it is shown this one's result.
                if firstToolCall == nil { firstToolCall = (id, name, "", 0) }
                guard id == firstToolCall?.id else { continue }
                // Gathered, not passed on piece by piece: a number given for text can
                // only be rewritten in the whole JSON, and the session runs a tool only
                // once its answer has ended anyway.
                firstToolCall?.arguments += arguments
                firstToolCall?.pieces += 1
            case .usage(let input, let output):
                usage = (input, output)
            }
        }
        if let call = firstToolCall {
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

    /// The transcript as a provider's conversation: instructions become the system
    /// prompt, prompts and responses become turns, and a tool the model asked for is
    /// followed by what it answered. Structured segments are sent as their JSON.
    /// Reasoning and attachments aren't sent.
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
                // The results of tools asked for together go back together, in one turn.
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

    /// A `GenerationSchema` as a JSON Schema object, which is how it encodes.
    static func jsonSchema(of schema: GenerationSchema) throws -> Data {
        try JSONEncoder().encode(schema)
    }

    // MARK: A number given where a tool takes text

    /// The names of a tool's arguments that its schema says are text: `"type": "string"`,
    /// a list of types holding "string", or one of several schemas (`anyOf`, `oneOf`) that
    /// is. That covers however a `GenerationSchema` writes an optional `String`. Empty for
    /// a schema that can't be read.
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

    /// A tool call's arguments with each number or yes-or-no given for an argument in
    /// `textArguments` written as text, so that the session can read them into the tool's
    /// text arguments. A hosted model sometimes writes `"spacing": 24` where the tool takes
    /// `"24"`, and the session can't read a number as text: the command ended there.
    ///
    /// A whole number has no fraction (24 and 24.0 are "24"); any other is its shortest
    /// decimal ("12.5"); `true` and `false` are "true" and "false". Anything else (`null`,
    /// a list, an object, text, an argument not in `textArguments`) is left as it is, and
    /// arguments that aren't a JSON object come back as they were. Rewritten arguments
    /// are written out again, their keys in alphabetical order; ones with nothing to
    /// rewrite come back exactly as given.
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

    /// A number as a person would write it, or a yes-or-no as "true" or "false". JSON's
    /// `true` and `false` arrive as numbers too, told apart from 1 and 0 by their type.
    private static func text(of number: NSNumber) -> String {
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "true" : "false" }
        let value = number.doubleValue
        guard value.isFinite else { return number.stringValue }
        if value == value.rounded() {
            return abs(value) < 1e15 ? String(Int64(value)) : number.stringValue
        }
        // Swift writes a Double as the shortest decimal that reads back as the same number.
        return String(value)
    }
}
