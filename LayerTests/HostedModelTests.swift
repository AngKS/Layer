import Foundation
@_weakLinked import FoundationModels
import os
import Testing
@testable import Layer

/// Answers the app's HTTPS requests from canned provider responses, and remembers what
/// was asked, so hosted models can be tested without a network or a real key.
final class StubProvider: URLProtocol {
    struct Reply: Sendable {
        var status = 200
        var body: String
        var contentType = "text/event-stream"
    }

    private static let state = OSAllocatedUnfairLock<(replies: [Reply], requests: [(url: URL, headers: [String: String], body: Data)])>(initialState: ([], []))

    static func answer(with reply: Reply) {
        state.withLock { $0 = ([reply], []) }
    }

    /// Answers requests in turn, one reply each; the last goes on answering any after it.
    static func answer(with replies: [Reply]) {
        state.withLock { $0 = (replies, []) }
    }

    /// Requests fail as they do with no network.
    static func failNextRequests() {
        state.withLock { $0 = ([], []) }
    }

    static var requests: [(url: URL, headers: [String: String], body: Data)] { state.withLock { $0.requests } }

    static var lastBody: [String: Any] {
        guard let body = requests.last?.body else { return [:] }
        return (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
    }

    override class func canInit(with request: URLRequest) -> Bool {
        guard let host = request.url?.host else { return false }
        // LM Studio's own machine too, where its server is looked for when no address is set.
        return host == "api.anthropic.com" || host == "api.openai.com" || host == "localhost"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody ?? Data()
        if body.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                body.append(buffer, count: read)
            }
            stream.close()
        }
        let record = (url: request.url!, headers: request.allHTTPHeaderFields ?? [:], body: body)
        let reply = Self.state.withLock { state -> Reply? in
            state.requests.append(record)
            return state.replies.count > 1 ? state.replies.removeFirst() : state.replies.first
        }
        guard let reply else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": reply.contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        // In pieces, the way a stream arrives.
        for line in reply.body.split(separator: "\n", omittingEmptySubsequences: false) {
            client?.urlProtocol(self, didLoad: Data((line + "\n").utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// Server-sent events, as each provider writes them.
enum SSE {
    static func anthropic(text pieces: [String], toolJSON: Bool = false) -> String {
        var lines = [
            #"data: {"type":"message_start","message":{"usage":{"input_tokens":42,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0}"#,
        ]
        for piece in pieces {
            let escaped = String(data: try! JSONSerialization.data(withJSONObject: [piece], options: .fragmentsAllowed), encoding: .utf8)!.dropFirst().dropLast()
            lines.append(toolJSON
                ? #"data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":\#(escaped)}}"#
                : #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":\#(escaped)}}"#)
        }
        lines += [
            #"data: {"type":"message_delta","usage":{"output_tokens":7}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        return lines.map { "event: x\n\($0)\n" }.joined(separator: "\n")
    }

    static func openAI(text pieces: [String], thinking: [String] = []) -> String {
        var lines: [String] = []
        for thought in thinking {
            let escaped = String(data: try! JSONSerialization.data(withJSONObject: [thought], options: .fragmentsAllowed), encoding: .utf8)!.dropFirst().dropLast()
            lines.append(#"data: {"choices":[{"delta":{"reasoning_content":\#(escaped)}}]}"#)
        }
        for piece in pieces {
            let escaped = String(data: try! JSONSerialization.data(withJSONObject: [piece], options: .fragmentsAllowed), encoding: .utf8)!.dropFirst().dropLast()
            lines.append(#"data: {"choices":[{"delta":{"content":\#(escaped)}}]}"#)
        }
        lines.append(#"data: {"choices":[],"usage":{"prompt_tokens":30,"completion_tokens":5}}"#)
        lines.append("data: [DONE]")
        return lines.joined(separator: "\n\n")
    }

    /// OpenAI's or LM Studio's answer, saying why it ended: "length" when it was cut off at its limit, "stop" when the
    /// model finished.
    static func openAI(text pieces: [String], finishing reason: String) -> String {
        var lines = pieces.map { #"data: {"choices":[{"delta":{"content":\#(string($0))}}]}"# }
        lines += [
            #"data: {"choices":[{"delta":{},"finish_reason":"\#(reason)"}]}"#,
            #"data: {"choices":[],"usage":{"prompt_tokens":30,"completion_tokens":50}}"#,
            "data: [DONE]",
        ]
        return lines.joined(separator: "\n\n")
    }

    /// Anthropic's answer, saying why it ended: "max_tokens" when it was cut off at its limit, "end_turn" when the model
    /// finished.
    static func anthropic(text pieces: [String], stopping reason: String) -> String {
        var lines = [
            #"data: {"type":"message_start","message":{"usage":{"input_tokens":42,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
        ]
        lines += pieces.map { #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":\#(string($0))}}"# }
        lines += [
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"\#(reason)"},"usage":{"output_tokens":50}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        return lines.map { "event: x\n\($0)\n" }.joined(separator: "\n")
    }

    /// `text` as a JSON string, quotes and all.
    private static func string(_ text: String) -> String {
        String(String(data: try! JSONSerialization.data(withJSONObject: [text]), encoding: .utf8)!.dropFirst().dropLast())
    }
}

@Suite("Hosted models through Foundation Models", .serialized)
final class HostedModelTests {
    init() throws {
        URLProtocol.registerClass(StubProvider.self)
        try APIKeyStore.setKey("test-key-anthropic", for: .anthropic)
        try APIKeyStore.setKey("test-key-openai", for: .openAI)
    }

    // The tests run inside the app: their keys are kept apart from its own (see
    // `APIKeyStore.service`), and taken out so as not to stay there either.
    deinit {
        try? APIKeyStore.removeKey(for: .anthropic)
        try? APIKeyStore.removeKey(for: .openAI)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func anAnthropicModelAnswersAPlainPromptThroughASession() async throws {
        StubProvider.answer(with: .init(body: SSE.anthropic(text: ["Travel ", "Planner"])))
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .anthropic, model: "claude-test"), instructions: "Name boards.")
        let response = try await session.respond(to: "A board with a map")
        #expect(response.content == "Travel Planner")

        let sent = try #require(StubProvider.requests.last)
        #expect(sent.url.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(sent.headers["x-api-key"] == "test-key-anthropic")
        #expect(sent.headers["anthropic-version"] == HostedModelClient.anthropicVersion)
        let body = StubProvider.lastBody
        #expect(body["model"] as? String == "claude-test")
        #expect(body["stream"] as? Bool == true)
        #expect(body["system"] as? String == "Name boards.")
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages.first?["role"] as? String == "user")
        #expect((messages.first?["content"] as? String)?.contains("A board with a map") == true)
        // The session's transcript records the exchange, as it does for the on-device model.
        #expect(session.transcript.count == 3)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func streamingDeliversTheAnswerPieceByPiece() async throws {
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["One", " two", " three"])))
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .openAI, model: "gpt-test"))
        var snapshots: [String] = []
        for try await snapshot in session.streamResponse(to: "Count") {
            snapshots.append(snapshot.content)
        }
        #expect(snapshots.last == "One two three")
        #expect(snapshots.count >= 2, "partial answers should arrive before the whole one: \(snapshots)")
        let body = StubProvider.lastBody
        #expect(body["stream"] as? Bool == true)
        #expect((body["stream_options"] as? [String: Any])?["include_usage"] as? Bool == true)
        #expect(StubProvider.requests.last?.headers["Authorization"] == "Bearer test-key-openai")
    }

    /// A temperature asked for goes to Anthropic and to LM Studio, whose models all take one; never to OpenAI, whose
    /// reasoning models refuse any but their own (2026-11-26: until then LM Studio was sent none either).
    @Test(arguments: HostedProvider.allCases)
    func aTemperatureGoesToEveryProviderButOpenAI(provider: HostedProvider) throws {
        let request = try HostedModelClient.streamingRequest(
            HostedConversation(messages: [.init(role: .user, text: "Hi")]), schema: nil, maximumTokens: nil, temperature: 0.5,
            provider: provider, model: "m", key: "k")
        let data = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["temperature"] as? Double == (provider == .openAI ? nil : 0.5))
        // None asked for, none sent.
        let plain = try HostedModelClient.streamingRequest(
            HostedConversation(messages: [.init(role: .user, text: "Hi")]), schema: nil, maximumTokens: nil, temperature: nil,
            provider: provider, model: "m", key: "k")
        let plainData = try #require(plain.httpBody)
        let plainBody = try #require(try JSONSerialization.jsonObject(with: plainData) as? [String: Any])
        #expect(plainBody["temperature"] == nil)
    }

    /// Magic Pen asks LM Studio for no temperature, as before 2026-11-26, and Anthropic for 0, as it always has: at
    /// temperature 0 LM Studio's gemma-4 chose the same wrong reading of one close call five times out of five, where it
    /// was right four times in five at its own (docs/benchmarks/screen-prompt.md). Nor does it ask LM Studio for a limit
    /// on its answer's length: only voice sets one (2026-11-27); Anthropic is sent its default, as always.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"), arguments: [HostedProvider.lmStudio, .anthropic])
    func magicPenAsksLMStudioForNoTemperature(provider: HostedProvider) async throws {
        let interpreter = HostedSketchInterpreter(model: HostedLanguageModel(provider: provider, model: "m"))
        let expected: Double? = provider == .lmStudio ? nil : 0

        StubProvider.answer(with: .init(body: provider == .anthropic ? SSE.anthropic(text: ["Sign In"]) : SSE.openAI(text: ["Sign In"])))
        _ = try await interpreter.suggestTitle(for: "The board has one screen.")
        #expect(StubProvider.lastBody["temperature"] as? Double == expected)
        #expect(StubProvider.lastBody["max_completion_tokens"] == nil)
        #expect(StubProvider.lastBody["max_tokens"] as? Int == (provider == .lmStudio ? nil : 1024))

        let resources = try #require(Bundle(for: MagicPenBundleMarker.self).resourceURL)
        let fixtures = try SketchFixtureCorpus.load(from: resources)
        let request = try #require(fixtures.lazy.compactMap { $0.makeRequest() }.first { $0.options.count > 1 })
        let names = request.options.map(SketchPrompt.name(for:))
        let json = #"{"chosen":""# + names[0] + #""}"#
        StubProvider.answer(with: .init(body: provider == .anthropic ? SSE.anthropic(text: [json], toolJSON: true) : SSE.openAI(text: [json])))
        _ = try await interpreter.decide(request)
        #expect(StubProvider.lastBody["temperature"] as? Double == expected)
        #expect(StubProvider.lastBody["max_completion_tokens"] == nil)
        #expect(StubProvider.lastBody["max_tokens"] as? Int == (provider == .lmStudio ? nil : 1024))
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"), arguments: [HostedProvider.anthropic, .openAI])
    func aSchemaGivesAStructuredAnswer(provider: HostedProvider) async throws {
        let json = #"{"chosen": "button", "runnerUp": "textField"}"#
        let pieces = [String(json.prefix(12)), String(json.dropFirst(12))]
        StubProvider.answer(with: .init(body: provider == .anthropic ? SSE.anthropic(text: pieces, toolJSON: true) : SSE.openAI(text: pieces)))
        let schema = try HostedSketchInterpreter.decisionSchema(for: ["button", "textField", "image"])
        let session = LanguageModelSession(model: HostedLanguageModel(provider: provider, model: "m"))
        let response = try await session.respond(to: "Which is it?", schema: schema)
        #expect(try response.content.value(String.self, forProperty: "chosen") == "button")

        // The schema went to the provider in its own form.
        let body = StubProvider.lastBody
        switch provider {
        case .anthropic:
            let tool = try #require((body["tools"] as? [[String: Any]])?.first)
            #expect((tool["input_schema"] as? [String: Any])?["type"] as? String == "object")
            #expect((body["tool_choice"] as? [String: Any])?["name"] as? String == "respond")
        case .openAI, .lmStudio:
            let format = try #require(body["response_format"] as? [String: Any])
            #expect(format["type"] as? String == "json_schema")
        }
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func aRejectedKeyIsReportedInWords() async throws {
        StubProvider.answer(with: .init(status: 401, body: #"{"error":{"message":"invalid x-api-key"}}"#, contentType: "application/json"))
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .anthropic, model: "m"))
        await #expect(throws: HostedModelError.keyRejected(.anthropic)) {
            try await session.respond(to: "Hello")
        }
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func aMissingKeyIsReportedBeforeAnythingIsSent() async throws {
        try APIKeyStore.removeKey(for: .openAI)
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["x"])))
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .openAI, model: "m"))
        await #expect(throws: HostedModelError.missingKey(.openAI)) {
            try await session.respond(to: "Hello")
        }
        #expect(StubProvider.requests.isEmpty)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aGeneratedScreenFillsInOnTheCanvasAndUndoesInOneStep() async throws {
        // The outline, as hosted models write a screen; one line arrives in two pieces, and the last has no newline.
        let lines = ["title: Welcome back\n", "text field: Email\n", "text field: Pass", "word\n", "button: Sign in [blue]"]
        StubProvider.answer(with: .init(body: SSE.openAI(text: lines)))
        let app = AppModel(document: LayerDocument())
        let undo = UndoManager()
        app.store.undoManager = undo
        app.setModelChoice(.hosted(.openAI, model: "gpt-test"))
        let screensBefore = app.store.tree.screens.count

        app.generateScreen(from: "a sign-in screen")
        #expect(app.isGenerating)
        #expect(app.generation?.isThinking == true, "nothing is written yet, so it is thinking")
        let screenID = try #require(app.generation?.screenID)
        #expect(app.store.treeScreen(screenID)?.name == "A sign-in screen")
        let deadline = ContinuousClock.now + .seconds(10)
        while app.isGenerating, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }

        #expect(app.generation?.phase == .finished)
        #expect(app.generation?.isThinking == false)
        #expect(app.generation?.elementCount == 4)
        let screen = try #require(app.store.treeScreen(screenID)).root.leaves
        #expect(screen.map(\.kind) == [.title, .textField, .textField, .button])
        #expect(screen.map(\.content.text) == ["Welcome back", "Email", "Password", "Sign in"])
        // The description went to the design's model, with the generator's instructions.
        // (Switching models also sends the engine's own short check, so it's one of several.)
        let systems = StubProvider.requests.compactMap { request -> String? in
            let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any]
            return (body?["messages"] as? [[String: Any]])?.first?["content"] as? String
        }
        #expect(systems.contains(ScreenGenerator.instructions(for: "a sign-in screen", using: .hosted(.openAI, model: "gpt-test"))))

        // One undo takes the whole generated screen away.
        undo.undo()
        #expect(app.store.tree.screens.count == screensBefore)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func aModelIsThinkingUntilItsAnswerStarts() async throws {
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["title: Hi\n", "button: Go\n"], thinking: ["The user wants", " a short screen."])))
        var updates: [ScreenGenerator.Update] = []
        for try await update in ScreenGenerator.stream(ScreenGenerator.Request(description: "a tiny screen", choice: .hosted(.openAI, model: "m"))) {
            updates.append(update)
        }
        // Its reasoning isn't the answer: writing starts with the first line, once.
        #expect(updates.first == .startedWriting)
        #expect(updates.filter { $0 == .startedWriting }.count == 1)
        let counts = updates.compactMap { if case .screen(let root) = $0 { root.leafCount } else { nil } }
        #expect(counts.last == 2)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aFailedGenerationLeavesNoEmptyScreen() async throws {
        StubProvider.answer(with: .init(status: 401, body: #"{"error":{"message":"bad key"}}"#, contentType: "application/json"))
        let app = AppModel(document: LayerDocument())
        app.setModelChoice(.hosted(.anthropic, model: "m"))
        app.generateScreen(from: "a profile screen")
        let deadline = ContinuousClock.now + .seconds(10)
        while app.isGenerating, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(app.generation?.phase == .failed(HostedModelError.keyRejected(.anthropic).localizedDescription))
        #expect(app.store.tree.screens.isEmpty)
    }

    @Test func modelsAreListedFromEachProvider() async throws {
        StubProvider.answer(with: .init(body: #"{"data":[{"id":"claude-a","display_name":"Claude A"},{"id":"claude-b"}],"has_more":false}"#, contentType: "application/json"))
        let anthropic = try await HostedModelClient.models(for: .anthropic, key: "k")
        #expect(anthropic == [HostedModelInfo(id: "claude-a", name: "Claude A"), HostedModelInfo(id: "claude-b", name: "claude-b")])

        StubProvider.answer(with: .init(body: #"{"data":[{"id":"gpt-old","created":1},{"id":"text-embedding-3-small","created":3},{"id":"gpt-new","created":2},{"id":"gpt-4o-realtime-preview","created":4},{"id":"o4-mini","created":5}]}"#, contentType: "application/json"))
        let openAI = try await HostedModelClient.models(for: .openAI, key: "k")
        #expect(openAI.map(\.id) == ["o4-mini", "gpt-new", "gpt-old"])
    }

    @Test func noNetworkIsReportedInWords() async throws {
        StubProvider.answer(with: .init(body: "")) // replaced below by a failure
        StubProvider.failNextRequests()
        await #expect(throws: HostedModelError.offline) {
            _ = try await HostedModelClient.models(for: .openAI, key: "k")
        }
    }

    @Test(arguments: [HostedProvider.anthropic, .openAI])
    func theClientStreamsTheAnswerAsItArrives(provider: HostedProvider) async throws {
        StubProvider.answer(with: .init(body: provider == .anthropic ? SSE.anthropic(text: ["Sign", " in"]) : SSE.openAI(text: ["Sign", " in"])))
        var events: [HostedModelClient.StreamEvent] = []
        let conversation = HostedConversation(system: "S", messages: [.init(role: .user, text: "Hi")])
        for try await event in HostedModelClient.stream(conversation, schema: nil, maximumTokens: 50, temperature: nil, provider: provider, model: "m", key: "k") {
            events.append(event)
        }
        #expect(events.compactMap { if case .text(let text) = $0 { text } else { nil } } == ["Sign", " in"])
        #expect(events.contains { if case .usage(_, let output) = $0 { output > 0 } else { false } })
        let body = StubProvider.lastBody
        #expect(body["stream"] as? Bool == true)
        switch provider {
        case .anthropic: #expect(body["max_tokens"] as? Int == 50)
        case .openAI, .lmStudio: #expect(body["max_completion_tokens"] as? Int == 50)
        }
    }

    /// A reply cut off at the limit the caller asked for is an error, not an answer: what came of it is part of an
    /// answer, or half a tool's arguments, and nothing to act on.
    @Test(arguments: HostedProvider.allCases)
    func aReplyCutOffAtItsLimitIsAnError(provider: HostedProvider) async throws {
        StubProvider.answer(with: .init(body: provider == .anthropic
            ? SSE.anthropic(text: ["Wait, if the user says", " 'move it down'"], stopping: "max_tokens")
            : SSE.openAI(text: ["Wait, if the user says", " 'move it down'"], finishing: "length")))
        let conversation = HostedConversation(system: "S", messages: [.init(role: .user, text: "Move it down")])
        await #expect(throws: HostedModelError.replyCutOff(provider)) {
            for try await _ in HostedModelClient.stream(conversation, schema: nil, maximumTokens: 50, temperature: nil, provider: provider, model: "m", key: "k") {}
        }
        #expect(HostedModelError.replyCutOff(provider).errorDescription
            == "The model went on too long without finishing, so it was stopped. Try again, or put it another way.")
    }

    /// With no limit asked for, a reply cut off ends as it always has: Anthropic's screens, at its default of 1,024
    /// tokens, and a server that stops at a limit of its own.
    @Test(arguments: HostedProvider.allCases)
    func aReplyCutOffWithNoLimitAskedEndsAsBefore(provider: HostedProvider) async throws {
        let lines = ["title: Hi\n", "button: G"]
        StubProvider.answer(with: .init(body: provider == .anthropic
            ? SSE.anthropic(text: lines, stopping: "max_tokens")
            : SSE.openAI(text: lines, finishing: "length")))
        var texts: [String] = []
        for try await event in HostedModelClient.stream(HostedConversation(messages: [.init(role: .user, text: "A screen")]), schema: nil, maximumTokens: nil, temperature: nil, provider: provider, model: "m", key: "k") {
            if case .text(let text) = event { texts.append(text) }
        }
        #expect(texts == lines)
    }

    /// A reply that ends of itself, in words or with a tool, isn't cut off, with a limit or without.
    @Test func aReplyThatFinishesIsNotCutOff() async throws {
        let call = [#"{"element":"E2","text":"Ahoy"}"#]
        let finished: [(provider: HostedProvider, stream: String)] = [
            (.openAI, SSE.openAI(text: ["Done."], finishing: "stop")),
            (.lmStudio, SSE.openAI(text: ["Done."], finishing: "stop")),
            (.lmStudio, SSE.openAIToolCall(id: "c1", name: "setText", json: call)),
            (.anthropic, SSE.anthropic(text: ["Done."], stopping: "end_turn")),
            (.anthropic, SSE.anthropicToolCall(id: "c1", name: "setText", json: call)),
        ]
        for (provider, stream) in finished {
            StubProvider.answer(with: .init(body: stream))
            var events: [HostedModelClient.StreamEvent] = []
            for try await event in HostedModelClient.stream(HostedConversation(messages: [.init(role: .user, text: "Hi")]), schema: nil, maximumTokens: 50, temperature: nil, provider: provider, model: "m", key: "k") {
                events.append(event)
            }
            #expect(events.contains { if case .text = $0 { true } else if case .toolCall = $0 { true } else { false } }, "\(provider)")
        }
    }

    @Test func aStreamThatFailsPartWayIsReported() async throws {
        let failing = #"data: {"type":"message_start","message":{"usage":{"input_tokens":1}}}"# + "\n\n" + #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        StubProvider.answer(with: .init(body: failing))
        await #expect(throws: HostedModelError.server(.anthropic, status: 0, message: "Overloaded")) {
            for try await _ in HostedModelClient.stream(HostedConversation(), schema: nil, maximumTokens: nil, temperature: nil, provider: .anthropic, model: "m", key: "k") {}
        }
    }

    @Test func aRejectedKeyIsReportedByTheClient() async throws {
        StubProvider.answer(with: .init(status: 401, body: #"{"error":{"message":"Incorrect API key"}}"#, contentType: "application/json"))
        await #expect(throws: HostedModelError.keyRejected(.openAI)) {
            _ = try await HostedModelClient.models(for: .openAI, key: "bad")
        }
        await #expect(throws: HostedModelError.keyRejected(.openAI)) {
            for try await _ in HostedModelClient.stream(HostedConversation(), schema: nil, maximumTokens: nil, temperature: nil, provider: .openAI, model: "m", key: "bad") {}
        }
    }

    @Test func aTranscriptBecomesTheProvidersConversation() {
        let transcript = Transcript(entries: [
            .instructions(.init(segments: [.text(.init(content: "Be brief."))], toolDefinitions: [])),
            .prompt(.init(segments: [.text(.init(content: "Hi"))])),
            .response(.init(assetIDs: [], segments: [.text(.init(content: "Hello"))])),
            .prompt(.init(segments: [.text(.init(content: "Again"))])),
        ])
        let conversation = HostedModelExecutor.conversation(from: transcript)
        #expect(conversation.system == "Be brief.")
        #expect(conversation.messages == [.init(role: .user, text: "Hi"), .init(role: .assistant, text: "Hello"), .init(role: .user, text: "Again")])
    }
}

/// API keys in the Keychain. In the same suite as the tests above, which run one at a
/// time: the Keychain is one place for the whole process, every one of those tests puts
/// a key for OpenAI there as it starts, and suites run side by side. As a suite of its
/// own this failed now and then, finding their key where it had just put "first".
extension HostedModelTests {
    @Test func aKeyIsSavedReplacedAndRemoved() throws {
        let provider = HostedProvider.openAI
        try APIKeyStore.setKey("  first  ", for: provider)
        #expect(APIKeyStore.key(for: provider) == "first")
        #expect(APIKeyStore.hasKey(for: provider))
        try APIKeyStore.setKey("second", for: provider)
        #expect(APIKeyStore.key(for: provider) == "second")
        try APIKeyStore.setKey("", for: provider)
        #expect(APIKeyStore.key(for: provider) == nil)
        #expect(!APIKeyStore.hasKey(for: provider))
        // Not kept anywhere else.
        #expect(UserDefaults.standard.dictionaryRepresentation().values.contains { ($0 as? String) == "second" } == false)
        #expect(AppSettings.defaults.dictionaryRepresentation().values.contains { ($0 as? String) == "second" } == false)
    }
}

@Suite("Each design remembers its model", .serialized)
struct ModelChoiceTests {
    @Test func theChoiceIsSavedInTheDesignFileAndReadBack() throws {
        var saved = DesignFile()
        saved.content.settings.model = .hosted(.anthropic, model: "claude-sonnet-test")
        let reopened = try DesignFile(wrapper: saved.wrapper())
        #expect(reopened.content.settings.model == .hosted(.anthropic, model: "claude-sonnet-test"))
        #expect(reopened.content.settings.resolvedModel.hostedProvider == .anthropic)
    }

    /// The default is the app's, so it is never changed here, even for a moment: other
    /// tests running alongside read it.
    @Test func aDesignSavedBeforeThereWasAChoiceUsesTheDefault() throws {
        let old = #"{"screens":[],"canvas":[],"settings":{"showsGrid":true}}"#
        let content = try JSONDecoder().decode(TreeContent.self, from: Data(old.utf8))
        #expect(content.settings.model == nil)
        #expect(content.settings.resolvedModel(defaultingTo: .hosted(.openAI, model: "gpt-test")) == .hosted(.openAI, model: "gpt-test"))
        #expect(content.settings.resolvedModel == ModelPreferences.defaultChoice)
    }

    @Test func theDefaultIsKeptInTheSettings() throws {
        let suite = "ModelChoiceTests-\(#function)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ModelPreferences.defaultChoice(in: defaults) == .appleIntelligence)
        ModelPreferences.setDefaultChoice(.hosted(.openAI, model: "gpt-test"), in: defaults)
        #expect(ModelPreferences.defaultChoice(in: defaults) == .hosted(.openAI, model: "gpt-test"))
    }

    @Test func aChoiceFromANewerLayerStillOpens() throws {
        let newer = #"{"canvas":[],"settings":{"model":{"provider":42}}}"#
        let content = try JSONDecoder().decode(TreeContent.self, from: Data(newer.utf8))
        #expect(content.settings.model == nil)
    }

    @Test func aNewDesignStartsWithTheDefaultModel() {
        #expect(LayerDocument(model: .hosted(.anthropic, model: "claude-new")).current.content.settings.model == .hosted(.anthropic, model: "claude-new"))
        #expect(LayerDocument().current.content.settings.model == ModelPreferences.defaultChoice)
    }

    @Test func aHostedChoiceRunsItsModelWhereItCan() {
        let choice = ModelChoice.hosted(.openAI, model: "gpt-x")
        if HostedLanguageModel.isSupported {
            #expect(choice.sketchProvider.id == "openai:gpt-x")
            #expect(choice.sketchProvider.needsAPIKey)
        } else {
            #expect(choice.sketchProvider.id == SketchProvider.appleIntelligence.id)
        }
        #expect(ModelChoice.appleIntelligence.sketchProvider.id == SketchProvider.appleIntelligence.id)
        #expect(ModelChoice(provider: "someday-provider", model: "m").sketchProvider.id == SketchProvider.appleIntelligence.id)
    }
}

/// Finds the test bundle's resources, where the sketch corpus is.
private final class MagicPenBundleMarker {}

/// LM Studio keeps to the limit a voice reply is sent with (`VoiceProfile.hostedReplyLimit`), and says so with
/// `finish_reason: "length"`, which the client reads as a reply cut off. Asked for with:
///
///     TEST_RUNNER_LAYER_LMSTUDIO=google/gemma-4-26b-a4b xcodebuild test \
///       -only-testing:LayerTests/HostedReplyLimitLiveTests ...
///
/// Run it on its own, as the live voice suites are: once the stubbed suite above has started, it answers LM Studio's
/// address for the rest of the run. It needs LM Studio's server running with that model downloaded, and prints a line
/// beginning `HOSTED-LIMIT` with what came back.
@Suite(
    "A hosted reply's limit with a real model in LM Studio", .serialized,
    .enabled(if: ProcessInfo.processInfo.environment["LAYER_LMSTUDIO"] != nil && HostedLanguageModel.isSupported, "set TEST_RUNNER_LAYER_LMSTUDIO=<model id> to run")
)
@MainActor
struct HostedReplyLimitLiveTests {
    let model = ProcessInfo.processInfo.environment["LAYER_LMSTUDIO"] ?? ""

    /// A voice command as a call sends it, the rules and every tool, with a limit far under what any reply takes: the
    /// model reasons before it answers, and its shortest replies were well over 64 tokens.
    @Test func anLMStudioReplyStopsAtItsLimit() async throws {
        let (app, _) = VoiceFixture.login()
        let tools = try VoiceTools.all(VoiceToolbox(model: app, handles: VoiceHandles())).map {
            HostedTool(name: $0.name, description: $0.description, schema: try HostedModelExecutor.jsonSchema(of: $0.parameters))
        }
        #expect(tools.count == 25)
        let conversation = HostedConversation(system: VoiceRules.full, messages: [.init(role: .user, text: "Make the title bigger")], tools: tools)
        await QuietWindow.wait()
        var events: [HostedModelClient.StreamEvent] = []
        var thrown: (any Error)?
        do {
            for try await event in HostedModelClient.stream(
                conversation, schema: nil, maximumTokens: 64, temperature: nil, provider: .lmStudio, model: model, key: APIKeyStore.key(for: .lmStudio)
            ) {
                events.append(event)
            }
        } catch {
            thrown = error
        }
        let output = events.compactMap { if case .usage(_, let output) = $0 { output } else { nil } }.max()
        let calls = events.filter { if case .toolCall = $0 { true } else { false } }.count
        print("HOSTED-LIMIT completion tokens \(output.map(String.init) ?? "unknown"), \(events.count) events, \(calls) tool call pieces, "
            + "ended with \(thrown.map { String(reflecting: $0) } ?? "no error")")
        #expect(thrown as? HostedModelError == .replyCutOff(.lmStudio))
        #expect(output.map { $0 <= 64 } ?? true)
    }
}
