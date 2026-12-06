import Foundation
@_weakLinked import FoundationModels

enum ScreenGenerator {
    enum GenerationError: LocalizedError, Equatable {
        case nothingWritten

        var errorDescription: String? {
            switch self {
            case .nothingWritten: "The model didn't describe any elements. Try saying more about the screen."
            }
        }
    }

    typealias Format = ScreenFormat

    static let hostedFormat = Format.outline

    static func format(for choice: ModelChoice) -> Format {
        room(for: choice) == .compact ? .outline : hostedFormat
    }

    static func instructions(for description: String, using choice: ModelChoice) -> String {
        instructions(for: description, room: room(for: choice), format: format(for: choice))
    }

    private static func instructions(for description: String, room: ScreenPrompt.Room, format: Format) -> String {
        switch format {
        case .outline: ScreenPrompt.instructions(room, for: description)
        case .a2ui: A2UIPrompt.instructions(for: description)
        }
    }

    static func room(for choice: ModelChoice) -> ScreenPrompt.Room {
        choice.hostedProvider != nil && choice.model != nil && HostedLanguageModel.isSupported ? .full : .compact
    }

    static func name(for description: String) -> String {
        let words = description.split(whereSeparator: \.isWhitespace).prefix(4).joined(separator: " ")
        let trimmed = words.trimmingCharacters(in: .punctuationCharacters)
        guard let first = trimmed.first else { return "Generated Screen" }
        return first.uppercased() + trimmed.dropFirst()
    }

    struct Request: Equatable, Sendable {
        var description: String
        var board: String? = nil
        var choice: ModelChoice
        var tokens = DesignTokens.standard
    }

    enum Update: Equatable, Sendable {
        case startedWriting
        case screen(LayerNode)
        case leftOut([A2UIDiagnostic])
    }

    static func stream(_ request: Request) -> AsyncThrowingStream<Update, any Error> {
        stream(request, format: format(for: request.choice))
    }

    static func stream(_ request: Request, format: Format) -> AsyncThrowingStream<Update, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let room = Self.room(for: request.choice)
                    let session = makeSession(for: request.choice, instructions: instructions(for: request.description, room: room, format: format))
                    let prompt = ScreenPrompt.request(request.description, board: request.board, room: room)
                    let options = format == .a2ui ? GenerationOptions(temperature: A2UIPrompt.temperature) : GenerationOptions()
                    var reader = ScreenReader(format, tokens: request.tokens)
                    var text = ""
                    var hasHandedOn = false
                    var hasStarted = false
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        text = snapshot.content
                        if !hasStarted, !text.isEmpty {
                            hasStarted = true
                            continuation.yield(.startedWriting)
                        }
                        if let root = reader.take(text, isComplete: false) {
                            hasHandedOn = true
                            continuation.yield(.screen(root))
                        }
                    }
                    if let root = reader.take(text, isComplete: true) {
                        hasHandedOn = true
                        continuation.yield(.screen(root))
                    }
                    if !hasHandedOn { throw GenerationError.nothingWritten }
                    let leftOut = reader.leftOut
                    if !leftOut.isEmpty { continuation.yield(.leftOut(leftOut)) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func makeSession(for choice: ModelChoice, instructions: String) -> LanguageModelSession {
        if let provider = choice.hostedProvider, let model = choice.model, HostedLanguageModel.isSupported {
            return LanguageModelSession(model: HostedLanguageModel(provider: provider, model: model), instructions: instructions)
        }
        return LanguageModelSession(instructions: instructions)
    }
}

