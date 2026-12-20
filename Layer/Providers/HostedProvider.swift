import Foundation

enum HostedProvider: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case anthropic
    case openAI = "openai"
    case lmStudio = "lmstudio"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .anthropic: "Anthropic"
        case .openAI: "OpenAI"
        case .lmStudio: "LM Studio"
        }
    }

    var requiresKey: Bool { self != .lmStudio }

    var usesOpenAIFormat: Bool { self != .anthropic }

    var isLocal: Bool { self == .lmStudio }

    var baseURL: URL {
        switch self {
        case .anthropic: URL(string: "https://api.anthropic.com/v1")!
        case .openAI: URL(string: "https://api.openai.com/v1")!
        case .lmStudio: ModelPreferences.serverURL(for: self)
        }
    }

    var defaultServer: String? {
        self == .lmStudio ? "http://localhost:1234" : nil
    }

    var symbol: String {
        switch self {
        case .anthropic: "sparkle"
        case .openAI: "circle.hexagongrid"
        case .lmStudio: "desktopcomputer"
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .anthropic: "sk-ant-…"
        case .openAI: "sk-…"
        case .lmStudio: "Key, if the server asks for one"
        }
    }

    var keyPage: URL {
        switch self {
        case .anthropic: URL(string: "https://console.anthropic.com/settings/keys")!
        case .openAI: URL(string: "https://platform.openai.com/api-keys")!
        case .lmStudio: URL(string: "https://lmstudio.ai/docs/app/api")!
        }
    }
}

struct HostedModelInfo: Codable, Hashable, Sendable, Identifiable {
    var id: String
    var name: String
}

enum HostedModelError: LocalizedError, Equatable, Sendable {
    case missingKey(HostedProvider)
    case keyRejected(HostedProvider)
    case offline
    case serverUnreachable(HostedProvider)
    case rateLimited(HostedProvider)
    case server(HostedProvider, status: Int, message: String?)
    case unreadableResponse(HostedProvider)
    case refused(HostedProvider, String)
    case toolsUnsupported(HostedProvider)
    case replyCutOff(HostedProvider)
    case malformedToolArguments

    var errorDescription: String? {
        switch self {
        case .missingKey(let provider): "Add an \(provider.name) API key in Settings."
        case .keyRejected(let provider): "\(provider.name) didn't accept this API key. Check it and try again."
        case .offline: "Can't reach the internet. Check the connection and try again."
        case .serverUnreachable(let provider): "Can't reach \(provider.name) at \(provider.baseURL.host() ?? "its address"). Check that its server is running."
        case .rateLimited(let provider): "\(provider.name) is limiting requests right now. Try again in a moment."
        case .server(let provider, let status, let message):
            message.map { "\(provider.name) said: \($0)" } ?? "\(provider.name) couldn't answer (error \(status))."
        case .unreadableResponse(let provider): "\(provider.name) sent an answer Layer couldn't read."
        case .refused(let provider, let reason): "\(provider.name) declined: \(reason)"
        case .toolsUnsupported: "This model can't take voice commands. Choose another in Settings."
        case .replyCutOff: "The model went on too long without finishing, so it was stopped. Try again, or put it another way."
        case .malformedToolArguments: "The model sent a tool call Layer couldn't read."
        }
    }
}
