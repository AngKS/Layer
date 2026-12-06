#if DEBUG
import Foundation
@_weakLinked import FoundationModels
import os

struct ScriptedLanguageModel: LanguageModel {
    typealias Executor = ScriptedModelExecutor

    struct Step: Hashable, Sendable {
        var tool: String
        var arguments: String
        var delay: Duration?
        var withNext = false
        var id: String?

        static func together(_ steps: [Step]) -> [Step] {
            steps.enumerated().map { index, step in
                var step = step
                step.withNext = index < steps.count - 1
                return step
            }
        }
    }

    var script: [String: [Step]]
    var closing = "Done."
    var recorder: ScriptRecorder?

    var capabilities: LanguageModelCapabilities {
        LanguageModelCapabilities([.toolCalling])
    }

    var executorConfiguration: ScriptedModelExecutor.Configuration {
        ScriptedModelExecutor.Configuration(script: script, closing: closing, recorder: recorder)
    }
}

final class ScriptRecorder: Hashable, Sendable {
    struct Request: Sendable {
        var instructions: String
        var prompts: [String]
        var tools: [String]
    }

    private let state = OSAllocatedUnfairLock(initialState: [Request]())

    var requests: [Request] { state.withLock { $0 } }

    func record(_ request: Request) {
        state.withLock { $0.append(request) }
    }

    static func == (lhs: ScriptRecorder, rhs: ScriptRecorder) -> Bool { lhs === rhs }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}

struct ScriptedModelExecutor: LanguageModelExecutor {
    typealias Model = ScriptedLanguageModel

    struct Configuration: Hashable, Sendable {
        var script: [String: [ScriptedLanguageModel.Step]]
        var closing: String
        var recorder: ScriptRecorder?
    }

    let configuration: Configuration

    private static let callsAskedFor = OSAllocatedUnfairLock(initialState: 0)

    init(configuration: Configuration) throws {
        self.configuration = configuration
    }

    nonisolated(nonsending) func respond(
        to request: LanguageModelExecutorGenerationRequest, model: ScriptedLanguageModel,
        streamingInto channel: LanguageModelExecutorGenerationChannel
    ) async throws {
        var instructions: [String] = []
        var prompts: [String] = []
        var stepsTaken = 0
        for entry in request.transcript {
            switch entry {
            case .instructions(let entry):
                instructions.append(HostedModelExecutor.text(of: entry.segments))
            case .prompt(let prompt):
                prompts.append(HostedModelExecutor.text(of: prompt.segments))
                stepsTaken = 0
            case .toolCalls(let calls):
                stepsTaken += calls.count
            default:
                continue
            }
        }
        configuration.recorder?.record(ScriptRecorder.Request(
            instructions: instructions.joined(separator: "\n\n"), prompts: prompts,
            tools: request.enabledToolDefinitions.map(\.name)
        ))

        let command = (prompts.last ?? "").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let steps = configuration.script[command] ?? configuration.script[Self.withoutHints(command)] ?? []
        guard stepsTaken < steps.count else {
            await channel.send(.response(action: .appendText(configuration.closing, tokenCount: 1)))
            return
        }
        var answer = stepsTaken
        while steps[answer].withNext, answer + 1 < steps.count { answer += 1 }
        for index in stepsTaken...answer {
            let step = steps[index]
            if let delay = step.delay { try await Task.sleep(for: delay) }
            let number = Self.callsAskedFor.withLock { count in
                count += 1
                return count
            }
            await channel.send(.toolCalls(action: .toolCall(
                id: step.id ?? "call-\(number)", name: step.tool,
                action: .appendArguments(step.arguments, tokenCount: 1)
            )))
        }
    }

    static func withoutHints(_ prompt: String) -> String {
        var rest = Substring(prompt)
        while rest.first == "(" {
            var depth = 0
            guard let close = rest.indices.first(where: { index in
                if rest[index] == "(" { depth += 1 } else if rest[index] == ")" { depth -= 1 }
                return depth == 0
            }) else { break }
            rest = rest[rest.index(after: close)...].drop { $0 == " " }
        }
        return String(rest)
    }
}
#endif
