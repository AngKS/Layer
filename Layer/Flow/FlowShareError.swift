import Foundation

enum FlowShareError: Error, Equatable, Sendable {
    case unauthorized
    case payloadTooLarge
    case notFound
    case revoked
    case rateLimited
    case serverUnavailable
    case missingUploadToken
    case invalidResponse
    case transport

    var notice: String {
        switch self {
        case .unauthorized:
            "The upload token was rejected. Check LAYER_FLOW_UPLOAD_TOKEN in Config/Secrets.xcconfig."
        case .payloadTooLarge:
            "This prototype is too large to share. Remove pictures or extra screens and try again."
        case .notFound:
            "This prototype link has expired or never existed."
        case .revoked:
            "This prototype link was revoked."
        case .rateLimited:
            "Too many share requests. Wait a moment and try again."
        case .serverUnavailable:
            "The prototype service is unavailable. Try again later."
        case .missingUploadToken:
            "Sharing needs an upload token. Copy Config/Secrets.xcconfig.example to Config/Secrets.xcconfig and set LAYER_FLOW_UPLOAD_TOKEN from ~/.layer-secrets/upload-token."
        case .invalidResponse:
            "The prototype service returned a response Layer could not read."
        case .transport:
            "Layer could not reach the prototype service."
        }
    }
}
