import Foundation
@_weakLinked import FoundationModels
import Testing
@testable import Layer

/// What a tool was called with, gathered across the threads tools run on.
actor ToolLog {
    private(set) var calls: [String] = []

    func add(_ call: String) {
        calls.append(call)
    }
}

/// A tool that only writes down what it was asked.
struct RecordingTool: Tool {
    let log: ToolLog
    let name = "setText"
    let description = "Changes the words on an element."

    @Generable
    struct Arguments {
        var element: String
        var text: String
    }

    func call(arguments: Arguments) async throws -> String {
        await log.add("\(arguments.element)=\(arguments.text)")
        return "Reworded \(arguments.element)."
    }
}

extension SSE {
    /// Anthropic asking for a tool, its arguments arriving in pieces.
    static func anthropicToolCall(id: String, name: String, json pieces: [String]) -> String {
        var lines = [
            #"data: {"type":"message_start","message":{"usage":{"input_tokens":42,"output_tokens":1}}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":{}}}"#,
        ]
        for piece in pieces {
            lines.append(#"data: {"type":"content_block_delta","index":0,"delta":{"type":"input_json_delta","partial_json":\#(quoted(piece))}}"#)
        }
        lines += [
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"output_tokens":7}}"#,
            #"data: {"type":"message_stop"}"#,
        ]
        return lines.map { "event: x\n\($0)\n" }.joined(separator: "\n")
    }

    /// OpenAI asking for a tool: its name first, then its arguments in pieces. It ends asking for the tool, or with
    /// `reason`: "length" for a reply cut off at its limit part way through the call.
    static func openAIToolCall(id: String, name: String, json pieces: [String], finishing reason: String = "tool_calls") -> String {
        var lines = [
            #"data: {"choices":[{"delta":{"role":"assistant","tool_calls":[{"index":0,"id":"\#(id)","type":"function","function":{"name":"\#(name)","arguments":""}}]}}]}"#,
        ]
        for piece in pieces {
            lines.append(#"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":\#(quoted(piece))}}]}}]}"#)
        }
        lines += [
            #"data: {"choices":[{"delta":{},"finish_reason":"\#(reason)"}]}"#,
            #"data: {"choices":[],"usage":{"prompt_tokens":30,"completion_tokens":5}}"#,
            "data: [DONE]",
        ]
        return lines.joined(separator: "\n\n")
    }

    private static func quoted(_ text: String) -> String {
        String(String(data: try! JSONSerialization.data(withJSONObject: [text]), encoding: .utf8)!.dropFirst().dropLast())
    }

    /// A screen of a heading and a button, as a hosted model writes one: the outline, a line each.
    static func screen(title: String, button: String) -> [String] {
        ["title: \(title)\n", "button: \(button)\n"]
    }
}

/// These share the stubbed providers and their keys with the rest of the suite, so they
/// are part of it and run in turn with it.
extension HostedModelTests {
    private static let argumentPieces = [#"{"element":"E2","#, #""text":"Ahoy"}"#]

    private func body(ofRequest index: Int) throws -> [String: Any] {
        let requests = StubProvider.requests
        try #require(requests.count > index, "only \(requests.count) requests were sent")
        return try #require(try JSONSerialization.jsonObject(with: requests[index].body) as? [String: Any])
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func anthropicIsSentTheToolsAndAnswersWithACall() async throws {
        StubProvider.answer(with: [
            .init(body: SSE.anthropicToolCall(id: "toolu_1", name: "setText", json: Self.argumentPieces)),
            .init(body: SSE.anthropic(text: ["Done."])),
        ])
        let log = ToolLog()
        let session = LanguageModelSession(
            model: HostedLanguageModel(provider: .anthropic, model: "claude-test"),
            tools: [RecordingTool(log: log)], instructions: "You edit designs."
        )
        let response = try await session.respond(to: "make the button say ahoy")
        #expect(response.content == "Done.")
        #expect(await log.calls == ["E2=Ahoy"])
        #expect(StubProvider.requests.count == 2)

        // The tool went to Anthropic in its own form, one call at a time.
        let first = try body(ofRequest: 0)
        let tool = try #require((first["tools"] as? [[String: Any]])?.first)
        #expect(tool["name"] as? String == "setText")
        #expect(tool["description"] as? String == "Changes the words on an element.")
        let schema = try #require(tool["input_schema"] as? [String: Any])
        #expect(schema["type"] as? String == "object")
        #expect(Set((schema["properties"] as? [String: Any] ?? [:]).keys) == ["element", "text"])
        let choice = try #require(first["tool_choice"] as? [String: Any])
        #expect(choice["type"] as? String == "auto")
        #expect(choice["disable_parallel_tool_use"] as? Bool == true)

        // Its result went back as Anthropic expects: the call, then what came of it.
        let messages = try #require(try body(ofRequest: 1)["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["user", "assistant", "user"])
        let call = try #require((messages[1]["content"] as? [[String: Any]])?.last)
        #expect(call["type"] as? String == "tool_use")
        #expect(call["id"] as? String == "toolu_1")
        #expect(call["name"] as? String == "setText")
        #expect(call["input"] as? [String: String] == ["element": "E2", "text": "Ahoy"])
        let result = try #require((messages[2]["content"] as? [[String: Any]])?.first)
        #expect(result["type"] as? String == "tool_result")
        #expect(result["tool_use_id"] as? String == "toolu_1")
        #expect(result["content"] as? String == "Reworded E2.")
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func openAIIsSentTheToolsAndAnswersWithACall() async throws {
        StubProvider.answer(with: [
            .init(body: SSE.openAIToolCall(id: "call_1", name: "setText", json: Self.argumentPieces)),
            .init(body: SSE.openAI(text: ["Done."])),
        ])
        let log = ToolLog()
        let session = LanguageModelSession(
            model: HostedLanguageModel(provider: .openAI, model: "gpt-test"),
            tools: [RecordingTool(log: log)], instructions: "You edit designs."
        )
        let response = try await session.respond(to: "make the button say ahoy")
        #expect(response.content == "Done.")
        #expect(await log.calls == ["E2=Ahoy"])

        let first = try body(ofRequest: 0)
        let tool = try #require((first["tools"] as? [[String: Any]])?.first)
        #expect(tool["type"] as? String == "function")
        let function = try #require(tool["function"] as? [String: Any])
        #expect(function["name"] as? String == "setText")
        #expect((function["parameters"] as? [String: Any])?["type"] as? String == "object")
        #expect(first["parallel_tool_calls"] as? Bool == false)
        #expect(first["tool_choice"] == nil)

        let messages = try #require(try body(ofRequest: 1)["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["system", "user", "assistant", "tool"])
        let call = try #require((messages[2]["tool_calls"] as? [[String: Any]])?.first)
        #expect(call["id"] as? String == "call_1")
        #expect(call["type"] as? String == "function")
        let called = try #require(call["function"] as? [String: Any])
        #expect(called["name"] as? String == "setText")
        let arguments = try #require((called["arguments"] as? String)?.data(using: .utf8))
        #expect(try JSONSerialization.jsonObject(with: arguments) as? [String: String] == ["element": "E2", "text": "Ahoy"])
        #expect(messages[3]["tool_call_id"] as? String == "call_1")
        #expect(messages[3]["content"] as? String == "Reworded E2.")
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"), arguments: [HostedProvider.anthropic, .openAI])
    func aModelCanBeMadeToUseATool(provider: HostedProvider) async throws {
        StubProvider.answer(with: [
            .init(body: provider == .anthropic
                ? SSE.anthropicToolCall(id: "t1", name: "setText", json: Self.argumentPieces)
                : SSE.openAIToolCall(id: "t1", name: "setText", json: Self.argumentPieces)),
            .init(body: provider == .anthropic ? SSE.anthropic(text: ["Done."]) : SSE.openAI(text: ["Done."])),
        ])
        let session = LanguageModelSession(model: HostedLanguageModel(provider: provider, model: "m"), tools: [RecordingTool(log: ToolLog())])
        _ = try await session.respond(to: "reword it", options: GenerationOptions(toolCallingMode: .required))
        let first = try body(ofRequest: 0)
        switch provider {
        case .anthropic: #expect((first["tool_choice"] as? [String: Any])?["type"] as? String == "any")
        case .openAI, .lmStudio: #expect(first["tool_choice"] as? String == "required")
        }
    }

    /// A server may ignore being asked for one tool at a time. Tools asked for together
    /// would be run together, in no fixed order, on the one design; so only the first is
    /// taken, and the model asks for the next once it has that one's result.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func onlyTheFirstToolOfAnAnswerIsRun() async throws {
        let twoAtOnce = [
            #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"setText","arguments":"{\"element\":\"E2\",\"text\":\"One\"}"}}]}}]}"#,
            #"data: {"choices":[{"delta":{"tool_calls":[{"index":1,"id":"call_2","type":"function","function":{"name":"setText","arguments":"{\"element\":\"E3\",\"text\":\"Two\"}"}}]}}]}"#,
            #"data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}]}"#,
            "data: [DONE]",
        ].joined(separator: "\n\n")
        StubProvider.answer(with: [
            .init(body: twoAtOnce),
            .init(body: SSE.openAIToolCall(id: "call_3", name: "setText", json: [#"{"element":"E3","text":"Two"}"#])),
            .init(body: SSE.openAI(text: ["Done."])),
        ])
        let log = ToolLog()
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .lmStudio, model: "local"), tools: [RecordingTool(log: log)])
        let response = try await session.respond(to: "reword both")
        #expect(response.content == "Done.")
        #expect(await log.calls == ["E2=One", "E3=Two"])
        // The model is shown the one call that was run, and its result, before it goes on.
        let messages = try #require(try body(ofRequest: 1)["messages"] as? [[String: Any]])
        let asked = try #require(messages.first { $0["role"] as? String == "assistant" }?["tool_calls"] as? [[String: Any]])
        #expect(asked.map { $0["id"] as? String } == ["call_1"])
    }

    @Test func toolCallsAreReadFromEachProvidersStream() throws {
        func events(_ stream: String, from provider: HostedProvider) throws -> [HostedModelClient.StreamEvent] {
            var parser = HostedModelClient.StreamParser(provider: provider)
            return try stream.split(separator: "\n").flatMap { try parser.events(forLine: String($0)) }
        }
        for (provider, stream) in [
            (HostedProvider.anthropic, SSE.anthropicToolCall(id: "c1", name: "setText", json: Self.argumentPieces)),
            (.openAI, SSE.openAIToolCall(id: "c1", name: "setText", json: Self.argumentPieces)),
        ] {
            let calls = try events(stream, from: provider).compactMap { event -> String? in
                guard case .toolCall(let id, let name, let arguments) = event else { return nil }
                #expect(id == "c1")
                #expect(name == "setText")
                return arguments
            }
            #expect(calls.joined() == Self.argumentPieces.joined(), "\(provider)")
        }
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func aLocalServerThatRejectsToolsSaysSo() async throws {
        StubProvider.answer(with: .init(status: 400, body: #"{"error":{"message":"This model does not support tools."}}"#, contentType: "application/json"))
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .lmStudio, model: "tiny"), tools: [RecordingTool(log: ToolLog())])
        await #expect(throws: HostedModelError.toolsUnsupported(.lmStudio)) {
            try await session.respond(to: "reword it")
        }
        #expect(HostedModelError.toolsUnsupported(.lmStudio).errorDescription == "This model can't take voice commands. Choose another in Settings.")
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func aLocalServerErrorWithoutToolsIsStillItsOwn() async throws {
        StubProvider.answer(with: .init(status: 400, body: #"{"error":{"message":"This model does not support tools."}}"#, contentType: "application/json"))
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .lmStudio, model: "tiny"))
        await #expect(throws: HostedModelError.server(.lmStudio, status: 400, message: "This model does not support tools.")) {
            try await session.respond(to: "hello")
        }
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aSpokenCommandRunsThroughTheDesignsHostedModel() async throws {
        let (app, screen) = VoiceFixture.undoableLogin()
        // Choosing a model has the sketch engine try it out. That request is let through
        // first, so that the replies below go to the command's own two.
        StubProvider.answer(with: .init(body: SSE.anthropic(text: ["ok"])))
        app.setModelChoice(.hosted(.anthropic, model: "claude-test"))
        try await Task.sleep(for: .milliseconds(400))
        StubProvider.answer(with: [
            .init(body: SSE.anthropicToolCall(id: "toolu_1", name: "styleElement", json: [#"{"element":"E2","#, #""look":"green"}"#])),
            .init(body: SSE.anthropic(text: ["Done."])),
        ])
        let agent = VoiceAgent(model: app)

        let outcome = await agent.run("make the sign in button green")

        #expect(outcome.problem == nil)
        #expect(outcome.lines == ["Restyled the button “Sign in”."])
        #expect(app.store.screenLeaves(screen).first { $0.kind == .button }?.resolvedTint == ColourWords.parse("green"))
        // The model was sent the rules, the whole canvas and every tool, as Anthropic takes them.
        let first = try body(ofRequest: 0)
        let system = try #require(first["system"] as? String)
        #expect(system.contains(VoiceRules.full))
        #expect(system.contains(#"E2 button "Sign in" x20 y420 w353 h50"#))
        #expect((first["tools"] as? [[String: Any]])?.count == 25)
        #expect(first["model"] as? String == "claude-test")
        // Its second look at the canvas is after the change.
        let second = try #require(try body(ofRequest: 1)["system"] as? String)
        #expect(second.contains("colour green"))
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aCallDoesNotStartWithoutAUsableModel() async throws {
        let (app, _) = VoiceFixture.undoableLogin()
        app.setModelChoice(.hosted(.openAI, model: "gpt-test"))
        try APIKeyStore.removeKey(for: .openAI)
        app.tool = .draw

        app.startVoiceCall()

        // Told why, in the words the model settings use, and nothing else has changed.
        #expect(app.voice == nil)
        #expect(app.voiceNotice == HostedModelError.missingKey(.openAI).errorDescription)
        #expect(app.tool == .draw)
        try APIKeyStore.setKey("test-key-openai", for: .openAI)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aHostedModelThatCannotBeReachedIsSaidInWords() async throws {
        let (app, _) = VoiceFixture.undoableLogin()
        app.setModelChoice(.hosted(.openAI, model: "gpt-test"))
        StubProvider.failNextRequests()
        let before = app.store.content
        let outcome = await VoiceAgent(model: app).run("make the button green")
        #expect(outcome.problem == HostedModelError.offline.errorDescription)
        #expect(app.store.content == before)
        #expect(!app.store.isHoldingEdit)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aSpokenScreenIsWrittenByTheDesignsModel() async throws {
        StubProvider.answer(with: .init(body: SSE.openAI(text: SSE.screen(title: "Welcome", button: "Sign in"))))
        let (app, _) = VoiceFixture.undoableLogin()
        app.setModelChoice(.hosted(.openAI, model: "gpt-test"))
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)

        let line = try await box.createScreen(name: "the Welcome screen", description: "a simple login screen")

        #expect(app.store.tree.screens.count == 2)
        let made = try #require(app.store.tree.screens.last)
        #expect(made.root.leaves.map(\.kind) == [.title, .button])
        // Named as the model named it, without the words that say it is a screen.
        #expect(made.name == "Welcome")
        // The model is told what to call the new screen, and how much is on it.
        #expect(line.contains("S2"))
        #expect(line.contains("2 elements"))
        #expect(handles.screen("S2") == made.id)
        #expect(line == "Made the screen “Welcome” as S2, with 2 elements. It is the S2 now in the canvas list.")
        // The pill is told what was made, without the handle.
        #expect(box.lines == ["Made the screen “Welcome”, with 2 elements."])
        // The canvas's own notice isn't left up: the call's pill has said it.
        #expect(app.generation == nil)
    }

    /// The device named in what was said is the new screen's, when the model names none.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aSpokenScreenIsOnTheDeviceAskedFor() async throws {
        StubProvider.answer(with: .init(body: SSE.openAI(text: SSE.screen(title: "Dashboard", button: "Refresh"))))
        let (app, _) = VoiceFixture.undoableLogin()
        app.setModelChoice(.hosted(.openAI, model: "gpt-test"))
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        box.spokenCommand = "I want an admin dashboard on the MacBook."

        _ = try await box.createScreen(name: "Admin Dashboard", description: "an admin dashboard", device: nil)

        #expect(app.store.tree.screens.last.map(app.store.tree.device(of:))?.id == "macbook-air")
        // Shown, but not selected.
        #expect(app.selection == nil)

        _ = try await box.createScreen(name: "Settings", description: "settings", device: "iPad")
        #expect(app.store.tree.screens.last.map(app.store.tree.device(of:))?.id == "ipad")
    }

    /// gpt-6-luna turns tools down while it reasons, and says to send reasoning_effort
    /// "none". Asked again that way it answers, and is asked that way from then on.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func anOpenAIModelThatWontReasonWithToolsIsAskedWithReasoningOff() async throws {
        let (app, screen) = VoiceFixture.undoableLogin()
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["ok"])))
        app.setModelChoice(.hosted(.openAI, model: "gpt-test-reasoning"))
        try await Task.sleep(for: .milliseconds(400))
        let refusal = #"{"error":{"message":"Function tools with reasoning_effort are not supported for gpt-test-reasoning in /v1/chat/completions. To use function tools, use /v1/responses or set reasoning_effort to 'none'."}}"#
        StubProvider.answer(with: [
            .init(status: 400, body: refusal, contentType: "application/json"),
            .init(body: SSE.openAIToolCall(id: "call_1", name: "styleElement", json: [#"{"element":"E2","look":"green"}"#])),
            .init(body: SSE.openAI(text: ["Done."])),
        ])

        let outcome = await VoiceAgent(model: app).run("make the sign in button green")

        #expect(outcome.problem == nil)
        #expect(app.store.screenLeaves(screen).first { $0.kind == .button }?.resolvedTint == ColourWords.parse("green"))
        let bodies = try StubProvider.requests.map { try #require(JSONSerialization.jsonObject(with: $0.body) as? [String: Any]) }
        #expect(bodies.count == 3)
        #expect(bodies[0]["reasoning_effort"] == nil)
        #expect(bodies[1]["reasoning_effort"] as? String == "none")
        // The next request didn't have to be turned down first.
        #expect(bodies[2]["reasoning_effort"] as? String == "none")
    }

    /// Someone can be dragging an element while a spoken screen is written. The screen
    /// being finished must not close the step under the finger: every move after it
    /// would then be an undo step of its own, and push the earlier history out.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aDragHeldThroughASpokenScreenIsStillOneStep() async throws {
        StubProvider.answer(with: .init(body: SSE.openAI(text: SSE.screen(title: "Welcome", button: "Sign in"))))
        let (app, screen) = VoiceFixture.undoableLogin()
        app.setModelChoice(.hosted(.openAI, model: "gpt-test"))
        let undo = try #require(app.store.undoManager)
        undo.removeAllActions()
        let before = app.store.content
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        let image = NodeRef(host: .screen(screen), node: try #require(app.store.screenLeaves(screen).last).id)

        app.store.beginHeldEdit()                  // the spoken command starts
        app.store.beginEdit()                      // a finger starts to drag the image
        app.store.update(image.node) { $0.frame.origin.x = 40 }
        let mark = app.store.historyMark           // the drag's step, from its first change
        _ = try await box.createScreen(name: nil, description: "a simple login screen")
        app.store.endHeldEdit()                    // the command is over; the finger is still down
        app.store.update(image.node) { $0.frame.origin.x = 60 }
        app.store.update(image.node) { $0.frame.origin.x = 80 }

        #expect(app.store.tree.screens.count == 2)
        // The command's screen is one step; no streamed element or move was a step of its own.
        #expect(app.store.historyMark == mark + 1)
        app.store.endEdit()                        // the finger lifts
        undo.undo()
        #expect(app.store.tree.screens.count == 1)
        #expect(app.store.ownFrame(image.node)?.origin.x == 80)
        undo.undo()
        #expect(app.store.content == before)
        #expect(!undo.canUndo)
    }
}

// MARK: A number given where a tool takes text

/// A tool whose arguments are a layout's, that writes down what it was given.
struct RecordingLayoutTool: Tool {
    let log: ToolLog
    let name = "setLayout"
    let description = "Changes how a row lays out what it holds."

    @Generable
    struct Arguments {
        var target: String
        var spacing: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await log.add("\(arguments.target) spacing \(arguments.spacing ?? "-")")
        return "\(arguments.target)'s spacing is now \(arguments.spacing ?? "-")."
    }
}

/// A call a hosted model makes with a number where the tool takes text, for each tool where a number makes sense.
enum NumberForText: String, CaseIterable, Sendable {
    case spacing, width, angle, turnBy, zoom, words, takeOut

    var tool: String {
        switch self {
        case .spacing: "setLayout"
        case .width, .takeOut: "moveElement"
        case .angle, .turnBy: "rotateElement"
        case .zoom: "zoom"
        case .words: "setText"
        }
    }

    var arguments: String {
        switch self {
        case .spacing: #"{"target":"E5","spacing":24}"#
        case .width: #"{"element":"E2","width":200}"#
        case .angle: #"{"element":"E2","angle":45}"#
        case .turnBy: #"{"element":"E2","by":-15}"#
        case .zoom: #"{"level":150}"#
        case .words: #"{"element":"E1","text":42}"#
        case .takeOut: #"{"element":"E7","takeOut":true,"x":20,"y":310}"#
        }
    }

    /// Whether it is for the structure measurement's "Account" (E5 the row, holding E6 "Wi-Fi" and E7 the toggle, with
    /// the text field E8 below it), rather than the login's title, button and image (E1–E3).
    var isOnTheRow: Bool { self == .spacing || self == .takeOut }
}

extension HostedModelTests {
    @Test func valuesGivenForTextAreReadAsText() throws {
        let text: Set<String> = ["spacing"]
        let read: [(given: String, read: String)] = [
            (#"{"spacing":24}"#, #"{"spacing":"24"}"#),
            (#"{"spacing":24.0}"#, #"{"spacing":"24"}"#),
            (#"{"spacing":12.5}"#, #"{"spacing":"12.5"}"#),
            (#"{"spacing":-15}"#, #"{"spacing":"-15"}"#),
            (#"{"spacing":1e2}"#, #"{"spacing":"100"}"#),
            // 0 and 1 are numbers, not false and true.
            (#"{"spacing":0}"#, #"{"spacing":"0"}"#),
            (#"{"spacing":1}"#, #"{"spacing":"1"}"#),
            (#"{"spacing":true}"#, #"{"spacing":"true"}"#),
            (#"{"spacing":false}"#, #"{"spacing":"false"}"#),
        ]
        for (given, expected) in read {
            #expect(HostedModelExecutor.readingValuesAsText(given, textArguments: text) == expected, "\(given)")
        }
        // Left as written: what is already text, what isn't a number or a yes or no, what the tool doesn't take as text,
        // and what isn't a call's arguments at all.
        for kept in [
            #"{"spacing":null}"#, #"{"spacing":"24"}"#, #"{"spacing":[1]}"#, #"{"spacing":{"a":1}}"#,
            #"{"target":"E5", "other":24}"#, #"{"spacing":24"#, "not json", "[24]", "",
        ] {
            #expect(HostedModelExecutor.readingValuesAsText(kept, textArguments: text) == kept, "\(kept)")
        }
        // Each value is read for itself, and the rest of the call is kept.
        let mixed = HostedModelExecutor.readingValuesAsText(
            #"{"target":"E5","layout":2,"spacing":24,"other":7,"note":"a/b"}"#, textArguments: ["target", "layout", "spacing", "note"])
        let object = try #require(try JSONSerialization.jsonObject(with: Data(mixed.utf8)) as? [String: Any])
        #expect(object["target"] as? String == "E5")
        #expect(object["layout"] as? String == "2")
        #expect(object["spacing"] as? String == "24")
        #expect(object["other"] as? Int == 7)
        #expect(object["note"] as? String == "a/b")
    }

    /// Which of a tool's arguments are text is read from its schema, as the session hands it over: every voice tool's
    /// arguments are text, the optional ones included.
    @Test @MainActor
    func everyVoiceToolsTextArgumentsComeFromItsSchema() throws {
        let (app, _) = VoiceFixture.login()
        let tools = VoiceTools.all(VoiceToolbox(model: app, handles: VoiceHandles()))
        let expected: [String: Set<String>] = [
            "createScreen": ["name", "description", "device"],
            "addElement": ["screen", "kind", "text", "look", "relation", "target"],
            "setText": ["element", "text"],
            "styleElement": ["element", "textColour", "look"],
            "moveElement": ["element", "x", "y", "width", "height", "takeOut"],
            "rotateElement": ["element", "angle", "by"],
            "alignElement": ["element", "alignment"],
            "stackElements": ["elements", "direction"],
            "placeElement": ["element", "relation", "target"],
            "duplicateElement": ["element"],
            "deleteElement": ["element", "named"],
            "groupElements": ["elements", "as"],
            "setLayout": ["target", "layout", "spacing"],
            "ungroup": ["element"],
            "reorder": ["element", "position", "target"],
            "renameScreen": ["screen", "name"],
            "deleteScreen": ["screen", "named"],
            "tidyScreen": ["screen"],
            "changeScreenDevice": ["screen", "device"],
            "show": ["target"],
            "pan": ["direction"],
            "zoom": ["level"],
            "undo": [],
            "redo": [],
            "endCall": [],
        ]
        #expect(tools.count == 25)
        #expect(Set(tools.map(\.name)) == Set(expected.keys))
        for tool in tools {
            let schema = try HostedModelExecutor.jsonSchema(of: tool.parameters)
            #expect(HostedModelExecutor.textArguments(inSchema: schema) == expected[tool.name], "\(tool.name)")
        }
    }

    /// However a schema says a property is text: a type, a list of types, or one of several schemas.
    @Test func textIsFoundInASchemaHoweverItIsWritten() {
        let schema = Data(#"""
        {"type":"object","properties":{
            "a":{"type":"string"},
            "b":{"type":["string","null"]},
            "c":{"anyOf":[{"type":"string"},{"type":"null"}]},
            "d":{"oneOf":[{"type":"null"},{"type":"string"}]},
            "e":{"type":"number"},
            "f":{"type":"array","items":{"type":"string"}},
            "g":{"anyOf":[{"type":"integer"},{"type":"null"}]}
        }}
        """#.utf8)
        #expect(HostedModelExecutor.textArguments(inSchema: schema) == ["a", "b", "c", "d"])
        #expect(HostedModelExecutor.textArguments(inSchema: Data("not a schema".utf8)).isEmpty)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"),
          arguments: NumberForText.allCases)
    @MainActor
    func aNumberForATextArgumentIsReadByTheTool(case number: NumberForText) async throws {
        let account = number.isOnTheRow ? VoiceStructureLiveTests.make(.account) : nil
        let login = number.isOnTheRow ? nil : VoiceFixture.undoableLogin()
        let app = try #require(account?.app ?? login?.app)
        // Choosing a model has the sketch engine try it out. That request is let through first.
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["ok"])))
        app.setModelChoice(.hosted(.lmStudio, model: "local"))
        try await Task.sleep(for: .milliseconds(400))
        StubProvider.answer(with: [
            .init(body: SSE.openAIToolCall(id: "call_1", name: number.tool, json: [number.arguments])),
            .init(body: SSE.openAI(text: ["Done."])),
        ])

        let outcome = await VoiceAgent(model: app).run("change it")

        #expect(outcome.problem == nil)
        let leaves = login.map { app.store.screenLeaves($0.screen) } ?? []
        let title = leaves.first { $0.kind == .title }
        let button = leaves.first { $0.kind == .button }
        switch number {
        case .spacing:
            #expect(account?.node("row")?.layout == .stack(LayerNode.Stack(axis: .horizontal, spacing: 24, alignment: .center)))
        case .width:
            #expect(button.flatMap { app.store.ownFrame($0.id) }?.width == 200)
        case .angle:
            #expect(button?.rotation == 45)
        case .turnBy:
            #expect(button?.rotation == 345)
        case .zoom:
            #expect(outcome.lines == ["Zoomed to 150%."])
        case .words:
            #expect(title?.content.text == "42")
        case .takeOut:
            let account = try #require(account)
            let screen = try #require(app.store.tree.screens.first)
            #expect(account.node("row")?.children.map(\.id) == [account.id("label")])
            #expect(app.store.parent(of: account.id("toggle")) == .screen(screen.id))
            #expect(app.store.ownFrame(account.id("toggle"))?.origin == CGPoint(x: 20, y: 310))
        }
    }

    /// A call's arguments are read once they have all arrived, however the server split them.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func argumentsInPiecesAreReadWhole() async throws {
        StubProvider.answer(with: [
            .init(body: SSE.openAIToolCall(id: "call_1", name: "setLayout", json: [#"{"target":"E5","#, #""spacing":24}"#])),
            .init(body: SSE.openAI(text: ["Done."])),
        ])
        let log = ToolLog()
        let session = LanguageModelSession(model: HostedLanguageModel(provider: .lmStudio, model: "local"), tools: [RecordingLayoutTool(log: log)])
        let response = try await session.respond(to: "space the row out to 24")
        #expect(response.content == "Done.")
        #expect(await log.calls == ["E5 spacing 24"])
        // One call, as the model asked for it, with the spacing as text.
        let messages = try #require(try body(ofRequest: 1)["messages"] as? [[String: Any]])
        let asked = try #require(messages.first { $0["role"] as? String == "assistant" }?["tool_calls"] as? [[String: Any]])
        #expect(asked.count == 1)
        let arguments = try #require(((asked.first?["function"] as? [String: Any])?["arguments"] as? String)?.data(using: .utf8))
        #expect(try JSONSerialization.jsonObject(with: arguments) as? [String: String] == ["target": "E5", "spacing": "24"])
    }
}

// MARK: A hosted voice reply's limit

extension HostedModelTests {
    /// The voice requests among those sent: the ones handed every tool.
    private func voiceRequests() throws -> [[String: Any]] {
        try StubProvider.requests
            .map { try #require(try JSONSerialization.jsonObject(with: $0.body) as? [String: Any]) }
            .filter { ($0["tools"] as? [[String: Any]])?.count == 25 }
    }

    /// A spoken command's reply is capped, so that one that keeps going is stopped: 8,192 tokens for LM Studio and
    /// OpenAI, its reasoning included; Anthropic's 1,024, as it has always been sent.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"),
          arguments: HostedProvider.allCases)
    @MainActor
    func aHostedVoiceRequestCarriesItsLimit(provider: HostedProvider) async throws {
        let (app, _) = VoiceFixture.undoableLogin()
        let done = provider == .anthropic ? SSE.anthropic(text: ["Done."]) : SSE.openAI(text: ["Done."])
        // Choosing a model has the sketch engine try it out. That request is let through first.
        StubProvider.answer(with: .init(body: done))
        app.setModelChoice(.hosted(provider, model: "m"))
        try await Task.sleep(for: .milliseconds(400))
        StubProvider.answer(with: .init(body: done))

        let outcome = await VoiceAgent(model: app).run("make the sign in button green")

        #expect(outcome.problem == nil)
        let voice = try #require(try voiceRequests().first)
        switch provider {
        case .anthropic:
            #expect(voice["max_tokens"] as? Int == 1024)
            #expect(voice["max_completion_tokens"] == nil)
        case .openAI, .lmStudio:
            #expect(voice["max_completion_tokens"] as? Int == 8192)
            #expect(voice["max_tokens"] == nil)
        }
        #expect(VoiceProfile.hostedReplyLimit(for: provider) == (provider == .anthropic ? 1024 : 8192))
    }

    /// Screens aren't capped: a screen's answer is as long as what it writes, and is read as it streams.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func aScreenRequestCarriesNoLimit() async throws {
        StubProvider.answer(with: .init(body: SSE.openAI(text: SSE.screen(title: "Hi", button: "Go"))))
        for try await _ in ScreenGenerator.stream(ScreenGenerator.Request(description: "a tiny screen", choice: .hosted(.lmStudio, model: "m"))) {}
        let body = StubProvider.lastBody
        #expect(body["max_completion_tokens"] == nil)
        #expect(body["max_tokens"] == nil)
        #expect(Set(body.keys) == ["model", "messages", "stream", "stream_options"])
    }

    /// A reply cut off at its limit ends the command, and is said. What the command changed before it stays, as its
    /// one undo step, and the next command starts a conversation afresh.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aVoiceReplyCutOffIsSaidAndKeepsWhatWasDone() async throws {
        let (app, screen) = VoiceFixture.undoableLogin()
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["ok"])))
        app.setModelChoice(.hosted(.lmStudio, model: "local"))
        try await Task.sleep(for: .milliseconds(400))
        let undo = try #require(app.store.undoManager)
        undo.removeAllActions()
        let before = app.store.content
        StubProvider.answer(with: [
            .init(body: SSE.openAIToolCall(id: "call_1", name: "styleElement", json: [#"{"element":"E2","look":"green"}"#])),
            .init(body: SSE.openAI(text: ["Wait, if the user says", " 'move it down'…"], finishing: "length")),
        ])
        let agent = VoiceAgent(model: app)

        let outcome = await agent.run("make the sign in button green")

        #expect(outcome.problem == HostedModelError.replyCutOff(.lmStudio).errorDescription)
        #expect(app.store.screenLeaves(screen).first { $0.kind == .button }?.resolvedTint == ColourWords.parse("green"))
        #expect(!app.store.isHoldingEdit)
        undo.undo()
        #expect(app.store.content == before)
        #expect(!undo.canUndo)

        StubProvider.answer(with: .init(body: SSE.openAI(text: ["Done."])))
        let next = await agent.run("show me the login screen")
        #expect(next.problem == nil)
        // Only the rules and the canvas, and this command: none of the conversation that was cut off.
        let messages = try #require(try voiceRequests().last?["messages"] as? [[String: Any]])
        #expect(messages.map { $0["role"] as? String } == ["system", "user"])
        #expect((messages.last?["content"] as? String)?.contains("show me the login screen") == true)
    }

    /// A tool call cut off part way through its arguments runs nothing. The session reads half-written arguments as far
    /// as they go: until 2026-11-27 this one ran styleElement on E2 with no look, which was refused, and the model was
    /// asked again.
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    @MainActor
    func aCutOffToolCallRunsNothing() async throws {
        let (app, _) = VoiceFixture.undoableLogin()
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["ok"])))
        app.setModelChoice(.hosted(.lmStudio, model: "local"))
        try await Task.sleep(for: .milliseconds(400))
        let before = app.store.content
        StubProvider.answer(with: [
            .init(body: SSE.openAIToolCall(id: "call_1", name: "styleElement", json: [#"{"element":"E2","#], finishing: "length")),
            .init(body: SSE.openAI(text: ["Done."])),
        ])

        let outcome = await VoiceAgent(model: app).run("make the sign in button green")

        #expect(outcome.problem == HostedModelError.replyCutOff(.lmStudio).errorDescription)
        #expect(outcome.lines.isEmpty)
        #expect(app.store.content == before)
        // Nothing ran, so the model wasn't asked again.
        #expect(try voiceRequests().count == 1)
    }
}
