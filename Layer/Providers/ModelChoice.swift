import Foundation

struct ModelChoice: Codable, Hashable, Sendable {
    var provider: String
    var model: String?

    static let appleIntelligence = ModelChoice(provider: SketchProvider.appleIntelligence.id, model: nil)

    static func hosted(_ provider: HostedProvider, model: String) -> ModelChoice {
        ModelChoice(provider: provider.rawValue, model: model)
    }

    var hostedProvider: HostedProvider? { HostedProvider(rawValue: provider) }

    var displayName: String {
        guard let hosted = hostedProvider else { return SketchProvider.appleIntelligence.name }
        guard let model else { return hosted.name }
        let name = ModelPreferences.knownModels(for: hosted).first { $0.id == model }?.name ?? model
        return "\(hosted.name) · \(name)"
    }

    var symbol: String { hostedProvider?.symbol ?? SketchProvider.appleIntelligence.symbol }

    var sketchProvider: SketchProvider {
        guard let hosted = hostedProvider, let model, HostedLanguageModel.isSupported else { return .appleIntelligence }
        return .hosted(hosted, model: model)
    }
}

enum ModelPreferences {
    static let changed = Notification.Name("kahshin.Layer.modelPreferencesChanged")
    private static let defaultChoiceKey = "defaultModelChoice"
    private static func modelsKey(_ provider: HostedProvider) -> String { "knownModels.\(provider.rawValue)" }

    static var defaultChoice: ModelChoice {
        get { defaultChoice(in: AppSettings.defaults) }
        set {
            setDefaultChoice(newValue, in: AppSettings.defaults)
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static func defaultChoice(in defaults: UserDefaults) -> ModelChoice {
        guard let data = defaults.data(forKey: defaultChoiceKey),
              let choice = try? JSONDecoder().decode(ModelChoice.self, from: data)
        else { return .appleIntelligence }
        return choice
    }

    static func setDefaultChoice(_ choice: ModelChoice, in defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(choice), forKey: defaultChoiceKey)
    }

    private static func serverKey(_ provider: HostedProvider) -> String { "server.\(provider.rawValue)" }

    static func server(for provider: HostedProvider) -> String {
        AppSettings.defaults.string(forKey: serverKey(provider)) ?? provider.defaultServer ?? ""
    }

    static func setServer(_ address: String, for provider: HostedProvider) {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        AppSettings.defaults.set(trimmed.isEmpty ? nil : trimmed, forKey: serverKey(provider))
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func serverURL(for provider: HostedProvider) -> URL {
        var address = server(for: provider)
        if !address.contains("://") { address = "http://" + address }
        while address.hasSuffix("/") { address.removeLast() }
        if !address.hasSuffix("/v1") { address += "/v1" }
        return URL(string: address) ?? URL(string: "http://localhost:1234/v1")!
    }

    static func isConfigured(_ provider: HostedProvider) -> Bool {
        !provider.requiresKey || APIKeyStore.hasKey(for: provider)
    }

    static func knownModels(for provider: HostedProvider) -> [HostedModelInfo] {
        guard let data = AppSettings.defaults.data(forKey: modelsKey(provider)) else { return [] }
        return (try? JSONDecoder().decode([HostedModelInfo].self, from: data)) ?? []
    }

    static func remember(_ models: [HostedModelInfo], for provider: HostedProvider) {
        AppSettings.defaults.set(try? JSONEncoder().encode(models), forKey: modelsKey(provider))
    }
}

extension SketchProvider {
    static func hosted(_ provider: HostedProvider, model: String) -> SketchProvider {
        SketchProvider(
            id: "\(provider.rawValue):\(model)",
            name: ModelChoice.hosted(provider, model: model).displayName,
            symbol: provider.symbol,
            needsAPIKey: true,
            readiness: {
                ModelPreferences.isConfigured(provider) ? .ready : .unavailable(HostedModelError.missingKey(provider).errorDescription ?? "")
            },
            makeInterpreter: { _ in HostedSketchInterpreter(model: HostedLanguageModel(provider: provider, model: model)) }
        )
    }
}
