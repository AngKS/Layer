@_weakLinked import FoundationModels
import os

struct AppleIntelligenceInterpreter: SketchInterpreter {
    private static let log = Logger(subsystem: "kahshin.Layer", category: "sketch-agent")

    static var readiness: ProviderReadiness {
        switch SystemLanguageModel.default.availability {
        case .available:
            .ready
        case .unavailable(.deviceNotEligible):
            .unavailable("This device doesn't support Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            .unavailable("Apple Intelligence is turned off in Settings.")
        case .unavailable(.modelNotReady):
            .unavailable("The Apple Intelligence model is still downloading.")
        case .unavailable:
            .unavailable("Apple Intelligence isn't available right now.")
        }
    }

    static var isTurnedOff: Bool {
        SystemLanguageModel.default.availability == .unavailable(.appleIntelligenceNotEnabled)
    }

    static func warmUp() {
        Task { await WarmSessions.shared.fill() }
    }

    func read(_ request: SketchRequest) async throws -> SketchReading {
        try await decide(request).chosen
    }

    func decide(_ request: SketchRequest) async throws -> SketchDecision {
        let candidates = request.options
        let names = candidates.map(SketchPrompt.name(for:))
        guard names.count > 1 else { return SketchDecision(chosen: candidates.first ?? .unknown) }

        let scored = request.scoredReadings
        let rankedLine = scored.isEmpty ? nil : "The rules' own ranked guesses, most likely first: "
            + scored.map { "\(SketchPrompt.name(for: $0.reading)) (score \(String(format: "%.2f", $0.score)))" }.joined(separator: ", ") + "."
        let prompt = [SketchPrompt.describe(request), rankedLine].compactMap(\.self).joined(separator: " ")

        let session = LanguageModelSession(instructions: SketchPrompt.instructions)

        let schema = try Self.agentSchema(for: names)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 20)
        let response = try await session.respond(to: prompt, schema: schema, options: options)
        let chosenName = try response.content.value(String.self, forProperty: "chosen")
        let runnerUpName = try? response.content.value(String.self, forProperty: "runnerUp")
        Self.log.info("agent chose \(chosenName, privacy: .public), runner-up \(runnerUpName ?? "none", privacy: .public)")
        return SketchDecision(named: chosenName, runnerUp: runnerUpName, names: names, candidates: candidates)
    }

    static func agentSchema(for names: [String]) throws -> GenerationSchema {
        let chosen = DynamicGenerationSchema.Property(
            name: "chosen", description: "Which of the candidates this sketch actually is.",
            schema: DynamicGenerationSchema(name: "Chosen", anyOf: names)
        )
        let runnerUp = DynamicGenerationSchema.Property(
            name: "runnerUp", description: "The second most likely candidate, only if one is genuinely plausible.",
            schema: DynamicGenerationSchema(name: "RunnerUp", anyOf: names), isOptional: true
        )
        let root = DynamicGenerationSchema(
            name: "SketchAgentDecision", description: "A decision between a sketch's own ranked candidates",
            properties: [chosen, runnerUp]
        )
        return try GenerationSchema(root: root, dependencies: [])
    }

    func suggestTitle(for board: String) async throws -> String {
        let session = await WarmSessions.shared.take(.title)
        let response = try await session.respond(to: board, options: GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 16))
        return response.content
    }
}

actor WarmSessions {
    enum Kind { case sketch, title }

    static let shared = WarmSessions()
    private var sessions: [Kind: LanguageModelSession] = [:]

    func fill() {
        for kind in [Kind.sketch, .title] where sessions[kind] == nil {
            let session = Self.makeSession(kind)
            session.prewarm()
            sessions[kind] = session
        }
    }

    func take(_ kind: Kind) -> LanguageModelSession {
        sessions.removeValue(forKey: kind) ?? Self.makeSession(kind)
    }

    private static func makeSession(_ kind: Kind) -> LanguageModelSession {
        LanguageModelSession(instructions: kind == .sketch ? SketchPrompt.instructions : SketchPrompt.titleInstructions)
    }
}
