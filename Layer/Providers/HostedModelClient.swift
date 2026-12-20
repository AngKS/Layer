import Foundation
import os

struct HostedConversation: Equatable, Sendable {
    enum Role: String, Sendable { case user, assistant }

    struct Message: Equatable, Sendable {
        var role: Role
        var text: String
        var toolCalls: [HostedToolCall] = []
        var toolResults: [HostedToolResult] = []
    }

    var system: String?
    var messages: [Message] = []
    var tools: [HostedTool] = []
    var requiresTool = false
}

struct HostedTool: Equatable, Sendable {
    var name: String
    var description: String
    var schema: Data
}

struct HostedToolCall: Equatable, Sendable {
    var id: String
    var name: String
    var arguments: String
}

struct HostedToolResult: Equatable, Sendable {
    var callID: String
    var name: String
    var text: String
}

struct HostedReply: Equatable, Sendable {
    var text: String
    var inputTokens = 0
    var outputTokens = 0
}

enum HostedModelClient {
    static let anthropicVersion = "2023-06-01"

    static func models(for provider: HostedProvider, key: String?) async throws -> [HostedModelInfo] {
        var request = URLRequest(url: provider.baseURL.appending(path: "models").appending(queryItems: provider == .anthropic ? [URLQueryItem(name: "limit", value: "100")] : []))
        authorize(&request, for: provider, key: key)
        request.timeoutInterval = 20
        let json = try await send(request, for: provider)
        guard let data = json["data"] as? [[String: Any]] else { throw HostedModelError.unreadableResponse(provider) }
        switch provider {
        case .anthropic:
            return data.compactMap { item in
                guard let id = item["id"] as? String else { return nil }
                return HostedModelInfo(id: id, name: (item["display_name"] as? String) ?? id)
            }
        case .openAI:
            return data
                .compactMap { item -> (HostedModelInfo, Double)? in
                    guard let id = item["id"] as? String, isOpenAIChatModel(id) else { return nil }
                    return (HostedModelInfo(id: id, name: id), (item["created"] as? Double) ?? 0)
                }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
        case .lmStudio:
            return data.compactMap { item in
                guard let id = item["id"] as? String, !id.contains("embed") else { return nil }
                return HostedModelInfo(id: id, name: id)
            }
        }
    }

    static func authorize(_ request: inout URLRequest, for provider: HostedProvider, key: String?) {
        if provider == .anthropic {
            request.setValue(anthropicVersion, forHTTPHeaderField: "anthropic-version")
            if let key { request.setValue(key, forHTTPHeaderField: "x-api-key") }
        } else if let key {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
    }

    static func isOpenAIChatModel(_ id: String) -> Bool {
        let chatFamilies = ["gpt-", "o1", "o3", "o4", "chatgpt-"]
        let otherUses = ["audio", "realtime", "tts", "transcribe", "image", "search", "embedding", "instruct", "dall-e", "whisper", "moderation", "codex"]
        return chatFamilies.contains { id.hasPrefix($0) } && !otherUses.contains { id.contains($0) }
    }

    enum StreamEvent: Equatable, Sendable {
        case text(String)
        case reasoning(String)
        case toolCall(id: String, name: String, arguments: String)
        case usage(input: Int, output: Int)
    }

    static func stream(
        _ conversation: HostedConversation, schema: Data?, maximumTokens: Int?, temperature: Double?,
        provider: HostedProvider, model: String, key: String?
    ) -> AsyncThrowingStream<StreamEvent, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let sendsTools = schema == nil && !conversation.tools.isEmpty
                    var reasoningOff = sendsTools && modelsThatThinkWithoutTools.withLock { $0.contains(model) }
                    var request = try streamingRequest(
                        conversation, schema: schema, maximumTokens: maximumTokens, temperature: temperature,
                        provider: provider, model: model, key: key, reasoningOff: reasoningOff
                    )
                    let lines: AsyncLineSequence<URLSession.AsyncBytes>
                    do {
                        lines = try await openStream(request, for: provider)
                    } catch let error where sendsTools && !reasoningOff && provider == .openAI && refusesToolsWhileReasoning(error) {
                        reasoningOff = true
                        modelsThatThinkWithoutTools.withLock { _ = $0.insert(model) }
                        request = try streamingRequest(
                            conversation, schema: schema, maximumTokens: maximumTokens, temperature: temperature,
                            provider: provider, model: model, key: key, reasoningOff: true
                        )
                        lines = try await openStream(request, for: provider)
                    }
                    var parser = StreamParser(provider: provider, answersInTool: schema != nil)
                    for try await line in lines {
                        for event in try parser.events(forLine: line) { continuation.yield(event) }
                        if parser.isFinished { break }
                    }
                    if parser.wasCutOff, maximumTokens != nil { throw HostedModelError.replyCutOff(provider) }
                    continuation.finish()
                } catch {
                    let sentTools = schema == nil && !conversation.tools.isEmpty
                    continuation.finish(throwing: sentTools ? withoutToolSupport(error, for: provider) : error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func reply(
        to conversation: HostedConversation, schema: Data?, maximumTokens: Int?, temperature: Double?,
        provider: HostedProvider, model: String, key: String?
    ) async throws -> HostedReply {
        var reply = HostedReply(text: "")
        for try await event in stream(
            conversation, schema: schema, maximumTokens: maximumTokens, temperature: temperature, provider: provider, model: model, key: key
        ) {
            switch event {
            case .text(let text): reply.text += text
            case .reasoning, .toolCall: break
            case .usage(let input, let output):
                reply.inputTokens = max(reply.inputTokens, input)
                reply.outputTokens = max(reply.outputTokens, output)
            }
        }
        return reply
    }

    private static let modelsThatThinkWithoutTools = OSAllocatedUnfairLock<Set<String>>(initialState: [])

    static func refusesToolsWhileReasoning(_ error: any Error) -> Bool {
        guard case HostedModelError.server(.openAI, 400, let message?) = error else { return false }
        return message.contains("reasoning_effort") && message.contains("'none'")
    }

    static func object(fromToolArguments arguments: String) throws -> [String: Any] {
        guard let data = arguments.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { throw HostedModelError.malformedToolArguments }
        return object
    }

    static func streamingRequest(
        _ conversation: HostedConversation, schema: Data?, maximumTokens: Int?, temperature: Double?,
        provider: HostedProvider, model: String, key: String?, reasoningOff: Bool = false
    ) throws -> URLRequest {
        for message in conversation.messages {
            for call in message.toolCalls { _ = try object(fromToolArguments: call.arguments) }
        }
        let schemaObject = try schema.map { try JSONSerialization.jsonObject(with: $0) }
        var request: URLRequest
        var body: [String: Any]
        switch provider {
        case .anthropic:
            body = [
                "model": model,
                "max_tokens": maximumTokens ?? 1024,
                "messages": try conversation.messages.map(anthropicMessage),
                "stream": true,
            ]
            if let system = conversation.system, !system.isEmpty { body["system"] = system }
            if let temperature { body["temperature"] = min(max(temperature, 0), 1) }
            if let schemaObject {
                body["tools"] = [["name": "respond", "description": "Give the answer in this structure.", "input_schema": schemaObject]]
                body["tool_choice"] = ["type": "tool", "name": "respond"]
            } else if !conversation.tools.isEmpty {
                body["tools"] = try conversation.tools.map {
                    ["name": $0.name, "description": $0.description, "input_schema": try JSONSerialization.jsonObject(with: $0.schema)]
                }
                body["tool_choice"] = ["type": conversation.requiresTool ? "any" : "auto", "disable_parallel_tool_use": true] as [String: Any]
            }
            request = URLRequest(url: provider.baseURL.appending(path: "messages"))
        case .openAI, .lmStudio:
            var messages: [[String: Any]] = []
            if let system = conversation.system, !system.isEmpty { messages.append(["role": "system", "content": system]) }
            messages += conversation.messages.flatMap(openAIMessages)
            body = ["model": model, "messages": messages, "stream": true, "stream_options": ["include_usage": true]]
            if let maximumTokens { body["max_completion_tokens"] = maximumTokens }
            if provider == .lmStudio, let temperature { body["temperature"] = temperature }
            if let schemaObject {
                body["response_format"] = ["type": "json_schema", "json_schema": ["name": "response", "schema": schemaObject, "strict": false]]
            } else if !conversation.tools.isEmpty {
                body["tools"] = try conversation.tools.map {
                    [
                        "type": "function",
                        "function": ["name": $0.name, "description": $0.description, "parameters": try JSONSerialization.jsonObject(with: $0.schema)],
                    ] as [String: Any]
                }
                body["parallel_tool_calls"] = false
                if reasoningOff { body["reasoning_effort"] = "none" }
                if conversation.requiresTool { body["tool_choice"] = "required" }
            }
            request = URLRequest(url: provider.baseURL.appending(path: "chat/completions"))
        }
        authorize(&request, for: provider, key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("text/event-stream", forHTTPHeaderField: "accept")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 60
        return request
    }

    private static func anthropicMessage(_ message: HostedConversation.Message) throws -> [String: Any] {
        guard !message.toolCalls.isEmpty || !message.toolResults.isEmpty else {
            return ["role": message.role.rawValue, "content": message.text]
        }
        var blocks: [[String: Any]] = message.toolResults.map {
            ["type": "tool_result", "tool_use_id": $0.callID, "content": $0.text]
        }
        if !message.text.isEmpty { blocks.append(["type": "text", "text": message.text]) }
        blocks += try message.toolCalls.map {
            ["type": "tool_use", "id": $0.id, "name": $0.name, "input": try object(fromToolArguments: $0.arguments)]
        }
        return ["role": message.role.rawValue, "content": blocks]
    }

    private static func openAIMessages(_ message: HostedConversation.Message) -> [[String: Any]] {
        var messages: [[String: Any]] = message.toolResults.map {
            ["role": "tool", "tool_call_id": $0.callID, "content": $0.text]
        }
        if !message.toolCalls.isEmpty {
            messages.append([
                "role": "assistant",
                "content": message.text.isEmpty ? NSNull() : message.text as Any,
                "tool_calls": message.toolCalls.map {
                    ["id": $0.id, "type": "function", "function": ["name": $0.name, "arguments": $0.arguments]] as [String: Any]
                },
            ])
        } else if !message.text.isEmpty || message.toolResults.isEmpty {
            messages.append(["role": message.role.rawValue, "content": message.text])
        }
        return messages
    }

    private static func withoutToolSupport(_ error: any Error, for provider: HostedProvider) -> any Error {
        guard provider.isLocal, case HostedModelError.server(_, let status, let message?) = error,
              (400..<500).contains(status), message.localizedCaseInsensitiveContains("tool")
        else { return error }
        return HostedModelError.toolsUnsupported(provider)
    }

    struct StreamParser {
        let provider: HostedProvider
        let answersInTool: Bool
        private(set) var isFinished = false
        private(set) var wasCutOff = false
        private var inputTokens = 0
        private var toolCalls: [Int: (id: String, name: String, hasArguments: Bool)] = [:]

        init(provider: HostedProvider, answersInTool: Bool = false) {
            self.provider = provider
            self.answersInTool = answersInTool
        }

        private mutating func toolCallEvent(at index: Int, arguments: String) -> [StreamEvent] {
            guard let call = toolCalls[index], !arguments.isEmpty else { return [] }
            toolCalls[index]?.hasArguments = true
            return [.toolCall(id: call.id, name: call.name, arguments: arguments)]
        }

        private mutating func finishToolCalls(at index: Int? = nil) -> [StreamEvent] {
            let ending = toolCalls.filter { index == nil || $0.key == index }.sorted { $0.key < $1.key }
            for (key, _) in ending { toolCalls[key] = nil }
            return ending.filter { !$0.value.hasArguments }.map { .toolCall(id: $0.value.id, name: $0.value.name, arguments: "{}") }
        }

        mutating func events(forLine line: String) throws -> [StreamEvent] {
            guard line.hasPrefix("data:") else { return [] }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" {
                isFinished = true
                return []
            }
            guard let data = payload.data(using: .utf8),
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return [] }

            switch provider {
            case .anthropic:
                switch json["type"] as? String {
                case "message_start":
                    let usage = (json["message"] as? [String: Any])?["usage"] as? [String: Any]
                    inputTokens = usage?["input_tokens"] as? Int ?? 0
                    return [.usage(input: inputTokens, output: usage?["output_tokens"] as? Int ?? 0)]
                case "content_block_start":
                    let block = json["content_block"] as? [String: Any]
                    if !answersInTool, block?["type"] as? String == "tool_use",
                       let index = json["index"] as? Int, let id = block?["id"] as? String, let name = block?["name"] as? String {
                        toolCalls[index] = (id, name, false)
                    }
                    return []
                case "content_block_delta":
                    let delta = json["delta"] as? [String: Any]
                    switch delta?["type"] as? String {
                    case "text_delta": return (delta?["text"] as? String).map { [.text($0)] } ?? []
                    case "thinking_delta": return (delta?["thinking"] as? String).map { [.reasoning($0)] } ?? []
                    case "input_json_delta":
                        guard let fragment = delta?["partial_json"] as? String else { return [] }
                        if let index = json["index"] as? Int, toolCalls[index] != nil {
                            return toolCallEvent(at: index, arguments: fragment)
                        }
                        return [.text(fragment)]
                    default: return []
                    }
                case "content_block_stop":
                    return (json["index"] as? Int).map { finishToolCalls(at: $0) } ?? []
                case "message_delta":
                    if (json["delta"] as? [String: Any])?["stop_reason"] as? String == "max_tokens" { wasCutOff = true }
                    let usage = json["usage"] as? [String: Any]
                    return [.usage(input: inputTokens, output: usage?["output_tokens"] as? Int ?? 0)]
                case "message_stop":
                    isFinished = true
                    return []
                case "error":
                    let message = (json["error"] as? [String: Any])?["message"] as? String
                    throw HostedModelError.server(provider, status: 0, message: message)
                default:
                    return []
                }
            case .openAI, .lmStudio:
                if let error = json["error"] as? [String: Any] {
                    throw HostedModelError.server(provider, status: 0, message: error["message"] as? String)
                }
                var events: [StreamEvent] = []
                let choice = (json["choices"] as? [[String: Any]])?.first
                if let delta = choice?["delta"] as? [String: Any] {
                    if let refusal = delta["refusal"] as? String, !refusal.isEmpty { throw HostedModelError.refused(provider, refusal) }
                    if let thought = (delta["reasoning_content"] ?? delta["reasoning"]) as? String, !thought.isEmpty { events.append(.reasoning(thought)) }
                    if let text = delta["content"] as? String, !text.isEmpty { events.append(.text(text)) }
                    for piece in delta["tool_calls"] as? [[String: Any]] ?? [] {
                        let index = piece["index"] as? Int ?? 0
                        let function = piece["function"] as? [String: Any]
                        if toolCalls[index] == nil, let id = piece["id"] as? String, let name = function?["name"] as? String {
                            toolCalls[index] = (id, name, false)
                        }
                        events += toolCallEvent(at: index, arguments: function?["arguments"] as? String ?? "")
                    }
                }
                if let reason = choice?["finish_reason"] as? String {
                    if reason == "length" { wasCutOff = true }
                    events += finishToolCalls()
                }
                if let usage = json["usage"] as? [String: Any] {
                    events.append(.usage(input: usage["prompt_tokens"] as? Int ?? 0, output: usage["completion_tokens"] as? Int ?? 0))
                }
                return events
            }
        }
    }

    private static func openStream(_ request: URLRequest, for provider: HostedProvider) async throws -> AsyncLineSequence<URLSession.AsyncBytes> {
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        } catch let error as URLError {
            throw failure(error, for: provider)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            throw failure(status: status, body: body, for: provider)
        }
        return bytes.lines
    }

    private static func send(_ request: URLRequest, for provider: HostedProvider) async throws -> [String: Any] {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            throw failure(error, for: provider)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw failure(status: status, body: data, for: provider) }
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw HostedModelError.unreadableResponse(provider)
        }
        return json
    }

    private static func failure(_ error: URLError, for provider: HostedProvider) -> HostedModelError {
        if provider.isLocal, [.cannotConnectToHost, .cannotFindHost, .timedOut, .networkConnectionLost].contains(error.code) {
            return .serverUnreachable(provider)
        }
        return switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .cannotConnectToHost,
             .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff:
            .offline
        default:
            .server(provider, status: error.errorCode, message: error.localizedDescription)
        }
    }

    private static func failure(status: Int, body: Data, for provider: HostedProvider) -> HostedModelError {
        switch status {
        case 401, 403: return .keyRejected(provider)
        case 429: return .rateLimited(provider)
        default:
            let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
            return .server(provider, status: status, message: (json?["error"] as? [String: Any])?["message"] as? String)
        }
    }
}
