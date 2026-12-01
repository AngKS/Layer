/// Who is told about a kind (spec §1, §10, §12): which prompts, voices and Siri name it. Siri's enum and the intents'
/// descriptions, and the on-device voice's `@Guide`, stay literals; `CatalogueLiteralTests` holds them to this.
struct Exposure: OptionSet, Sendable {
    let rawValue: Int

    /// The full (hosted) screen prompt, and the A2UI prompt (`A2UIPrompt.catalogueComponents`).
    static let screenPrompt = Exposure(rawValue: 1 << 0)
    /// The on-device screen prompt.
    static let compactScreenPrompt = Exposure(rawValue: 1 << 1)
    static let hostedVoice = Exposure(rawValue: 1 << 2)
    static let onDeviceVoice = Exposure(rawValue: 1 << 3)
    /// `ElementKindChoice` and the intents' descriptions.
    static let siri = Exposure(rawValue: 1 << 4)
    /// All five.
    static let everywhere: Exposure = [.screenPrompt, .compactScreenPrompt, .hostedVoice, .onDeviceVoice, .siri]
}
