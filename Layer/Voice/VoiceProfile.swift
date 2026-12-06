import Foundation
@_weakLinked import FoundationModels

extension SessionPropertyValues {
    @SessionPropertyEntry var canvasPicture: CanvasPicture = .empty
    @SessionPropertyEntry var voiceModel: ModelChoice = .appleIntelligence
}

struct CanvasBrief: DynamicInstructions {
    @SessionProperty(\.canvasPicture) private var picture
    let detail: CanvasPicture.Detail

    var body: some DynamicInstructions {
        Instructions("The canvas now:\n\(picture.text(detail))")
    }
}

struct VoiceHooks: Sendable {
    var willRun: @Sendable (String) async -> Void
    var didRun: @Sendable () async -> Void
    var mayRun: @Sendable () async -> Bool
}

struct VoiceProfile: LanguageModelSession.DynamicProfile {
    @SessionProperty(\.voiceModel) private var choice
    @SessionProperty(\.canvasPicture) private var picture

    private let actor: any VoiceActing
    private let hooks: VoiceHooks
    private let turns: VoiceToolTurns
    private let testModel: (any LanguageModel)?
    private let canEndCall: Bool

    init(actor: any VoiceActing, hooks: VoiceHooks, turns: VoiceToolTurns, testModel: (any LanguageModel)? = nil, canEndCall: Bool = true) {
        self.actor = actor
        self.hooks = hooks
        self.turns = turns
        self.testModel = testModel
        self.canEndCall = canEndCall
    }

    var body: some LanguageModelSession.DynamicProfile {
        if let testModel {
            Profile {
                Instructions(VoiceRules.full)
                CanvasBrief(detail: .full)
                offered(VoiceTools.all(actor, canEndCall: canEndCall, blocks: Self.hostedBlocks))
            }
            .model(testModel)
            .historyTransform { Self.trimmed($0, keepingCommands: 6) }
            .reporting(to: hooks, turns: turns)
        } else if let provider = choice.hostedProvider, let model = choice.model, HostedLanguageModel.isSupported {
            Profile {
                Instructions(VoiceRules.full)
                CanvasBrief(detail: .full)
                offered(VoiceTools.all(actor, canEndCall: canEndCall, blocks: Self.hostedBlocks))
            }
            .model(HostedLanguageModel(provider: provider, model: model))
            .historyTransform { Self.trimmed($0, keepingCommands: 6) }
            .maximumResponseTokens(Self.hostedReplyLimit(for: provider))
            .reporting(to: hooks, turns: turns)
        } else {
            Profile {
                Instructions(VoiceRules.compact(hasScreens: picture.hasScreens))
                CanvasBrief(detail: .compact)
                offered(Self.onDeviceTools(actor, canEndCall: canEndCall, hasScreens: picture.hasScreens))
            }
            .historyTransform { Self.trimmed($0, keepingCommands: 2) }
            .maximumResponseTokens(200)
            .samplingMode(.greedy)
            .reporting(to: hooks, turns: turns)
        }
    }

    static var hostedBlocks: [String] {
        Catalogue.writtenBlockNames(exposedTo: .hostedVoice)
    }

    static func hostedReplyLimit(for provider: HostedProvider) -> Int {
        switch provider {
        case .anthropic: 1024
        case .openAI, .lmStudio: 8192
        }
    }

    static func handsAllTools(_ choice: ModelChoice, hasTestModel: Bool) -> Bool {
        hasTestModel || (choice.hostedProvider != nil && choice.model != nil && HostedLanguageModel.isSupported)
    }

    static func onDeviceTools(_ actor: any VoiceActing, canEndCall: Bool, hasScreens: Bool) -> [any Tool] {
        hasScreens ? VoiceTools.compact(actor, canEndCall: canEndCall) : VoiceTools.forEmptyCanvas(actor, canEndCall: canEndCall)
    }

    private func offered(_ tools: [any Tool]) -> [any Tool] {
        VoiceTools.taking(turns, picture.scope == nil ? tools : tools.filter { !($0 is CreateScreenTool) })
    }

    static func trimmed(_ entries: [Transcript.Entry], keepingCommands count: Int) -> [Transcript.Entry] {
        let prompts = entries.indices.filter { if case .prompt = entries[$0] { true } else { false } }
        guard count > 0, prompts.count > count else { return entries }
        let start = prompts[prompts.count - count]
        let instructions = entries[..<start].filter { if case .instructions = $0 { true } else { false } }
        return instructions + entries[start...]
    }
}

private extension LanguageModelSession.DynamicProfile {
    func reporting(to hooks: VoiceHooks, turns: VoiceToolTurns) -> some LanguageModelSession.DynamicProfile {
        onToolCall { call in
            guard await turns.waitForTurn(of: call.id) else { throw CancellationError() }
            guard await hooks.mayRun() else {
                await turns.failed()
                throw CancellationError()
            }
            await hooks.willRun(call.toolName)
        }
        .onToolOutput { _, _ in
            await hooks.didRun()
        }
    }
}

@MainActor
final class VoiceToolTurns {
    weak var session: LanguageModelSession?
    var patience: Duration = .seconds(10)

    private var answer: String?
    private var order: [String] = []
    private var arrived: Set<Int> = []
    private var taken = 0
    private var hasFailed = false

    private struct Waiter {
        let id: UUID
        let position: Int
        let turn: CheckedContinuation<Bool, Never>
        var timeout: Task<Void, Never>?
    }

    private var waiting: [Waiter] = []

    func waitForTurn(of call: String) async -> Bool {
        let position = position(of: call)
        guard !hasFailed else { return false }
        guard position > taken else { return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { turn in
                if Task.isCancelled {
                    turn.resume(returning: false)
                    return
                }
                waiting.append(Waiter(id: id, position: position, turn: turn, timeout: timeout(for: id)))
            }
        } onCancel: {
            Task { @MainActor in self.giveUp(id) }
        }
    }

    func finished() {
        taken += 1
        let due = waiting.filter { $0.position <= taken }
        waiting.removeAll { $0.position <= taken }
        for waiter in due { resume(waiter, goes: true) }
    }

    func failed() {
        hasFailed = true
        giveUpEveryone()
    }

    private func position(of call: String) -> Int {
        guard let asked = calls(alongside: call) else {
            order.append(call)
            arrived.insert(order.count - 1)
            return order.count - 1
        }
        if asked.entry != answer {
            giveUpEveryone()
            answer = asked.entry
            order = asked.ids
            arrived = []
            taken = 0
            hasFailed = false
        }
        let places = order.indices.filter { order[$0] == call }
        let position = places.first { !arrived.contains($0) } ?? places.first ?? order.count
        arrived.insert(position)
        return position
    }

    private func calls(alongside call: String) -> (entry: String, ids: [String])? {
        guard let transcript = session?.transcript else { return nil }
        for case .toolCalls(let calls) in transcript.reversed() where calls.contains(where: { $0.id == call }) {
            return (calls.id, calls.map(\.id))
        }
        return nil
    }

    private func timeout(for id: UUID) -> Task<Void, Never> {
        let patience = patience
        return Task { @MainActor [weak self] in
            guard (try? await Task.sleep(for: patience)) != nil else { return }
            self?.runAnyway(id)
        }
    }

    private func runAnyway(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        if (0..<waiting[index].position).allSatisfy(arrived.contains) {
            waiting[index].timeout = timeout(for: id)
            return
        }
        VoiceLog.log.error("turns: a tool waited \(self.patience, privacy: .public) for one ahead of it that never came, and runs anyway")
        resume(waiting.remove(at: index), goes: true)
    }

    private func giveUp(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        resume(waiting.remove(at: index), goes: false)
    }

    private func giveUpEveryone() {
        let given = waiting
        waiting = []
        for waiter in given { resume(waiter, goes: false) }
    }

    private func resume(_ waiter: Waiter, goes: Bool) {
        waiter.timeout?.cancel()
        waiter.turn.resume(returning: goes)
    }
}

struct TakingTurns<Arguments: ConvertibleFromGeneratedContent, Output: PromptRepresentable>: Tool {
    let name: String
    let description: String
    let parameters: GenerationSchema
    let includesSchemaInInstructions: Bool
    let turns: VoiceToolTurns
    let run: @Sendable (Arguments) async throws -> Output

    init<Inner: Tool>(_ tool: Inner, turns: VoiceToolTurns) where Inner.Arguments == Arguments, Inner.Output == Output {
        name = tool.name
        description = tool.description
        parameters = tool.parameters
        includesSchemaInInstructions = tool.includesSchemaInInstructions
        self.turns = turns
        run = Self.caller(of: tool)
    }

    private static func caller<Inner: Tool>(of tool: Inner) -> @Sendable (Inner.Arguments) async throws -> Inner.Output {
        { try await tool.call(arguments: $0) }
    }

    func call(arguments: Arguments) async throws -> Output {
        do {
            let output = try await run(arguments)
            await turns.finished()
            return output
        } catch {
            await turns.failed()
            throw error
        }
    }
}

extension VoiceTools {
    static func taking(_ turns: VoiceToolTurns, _ tools: [any Tool]) -> [any Tool] {
        tools.map { taking(turns, $0) }
    }

    private static func taking(_ turns: VoiceToolTurns, _ tool: some Tool) -> any Tool {
        TakingTurns(tool, turns: turns)
    }
}
