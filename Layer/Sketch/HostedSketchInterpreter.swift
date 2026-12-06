@_weakLinked import FoundationModels
import os

struct HostedSketchInterpreter: SketchInterpreter {
    private static let log = Logger(subsystem: "kahshin.Layer", category: "sketch-agent")

    let model: HostedLanguageModel

    private var options: GenerationOptions {
        GenerationOptions(temperature: model.provider == .lmStudio ? nil : 0)
    }

    static func decisionSchema(for names: [String]) throws -> GenerationSchema {
        try AppleIntelligenceInterpreter.agentSchema(for: names)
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

        let session = LanguageModelSession(model: model, instructions: SketchPrompt.instructions)
        let response = try await session.respond(to: prompt, schema: try Self.decisionSchema(for: names), options: options)
        let chosenName = try response.content.value(String.self, forProperty: "chosen")
        let runnerUpName = try? response.content.value(String.self, forProperty: "runnerUp")
        Self.log.info("\(model.provider.rawValue, privacy: .public) \(model.model, privacy: .public) chose \(chosenName, privacy: .public)")
        return SketchDecision(named: chosenName, runnerUp: runnerUpName, names: names, candidates: candidates)
    }

    func suggestTitle(for board: String) async throws -> String {
        let session = LanguageModelSession(model: model, instructions: SketchPrompt.titleInstructions)
        var title = ""
        for try await partial in session.streamResponse(to: board, options: options) {
            title = partial.content
        }
        return title
    }
}
