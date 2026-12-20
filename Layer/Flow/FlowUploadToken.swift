import Foundation

enum FlowUploadToken {
    static var value: String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "LAYER_FLOW_UPLOAD_TOKEN") as? String ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var isConfigured: Bool { !value.isEmpty }

    static func client() -> FlowShareClient {
        FlowShareClient(uploadToken: value)
    }
}
