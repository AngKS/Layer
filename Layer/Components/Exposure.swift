struct Exposure: OptionSet, Sendable {
    let rawValue: Int

    static let screenPrompt = Exposure(rawValue: 1 << 0)
    static let compactScreenPrompt = Exposure(rawValue: 1 << 1)
    static let hostedVoice = Exposure(rawValue: 1 << 2)
    static let onDeviceVoice = Exposure(rawValue: 1 << 3)
    static let siri = Exposure(rawValue: 1 << 4)
    static let everywhere: Exposure = [.screenPrompt, .compactScreenPrompt, .hostedVoice, .onDeviceVoice, .siri]
}
