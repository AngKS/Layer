import Foundation

struct FlowPublishedPrototype: Equatable, Sendable, Codable {
    var id: String
    var url: URL
    var expiresAt: Date
    var deleteToken: String
}

final class FlowShareClient: @unchecked Sendable {
    static let shared = FlowShareClient()

    private let session: URLSession
    private let baseURL: URL
    private let uploadToken: String
    private let clientVersion: String
    private let lock = NSLock()
    private var cache: [String: Cached] = [:]

    private struct Cached {
        var etag: String?
        var bundle: FlowPrototypeBundle
    }

    private struct FailureBody: Decodable {
        var error: String?
        var message: String?
    }

    private struct PublishBody: Decodable {
        var id: String
        var url: URL
        var expiresAt: Date
        var deleteToken: String
    }

    init(session: URLSession = .shared, baseURL: URL = FlowLink.baseURL, uploadToken: String = "",
         clientVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0") {
        self.session = session
        self.baseURL = baseURL
        self.uploadToken = uploadToken
        self.clientVersion = clientVersion
    }

    func publish(_ bundle: FlowPrototypeBundle) async throws -> FlowPublishedPrototype {
        let token = uploadToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw FlowShareError.missingUploadToken }
        let payload = try bundle.compressed()
        guard payload.count <= FlowPrototypeBundle.compressedLimit else { throw FlowShareError.payloadTooLarge }
        var request = URLRequest(url: baseURL.appending(path: "v1/prototypes"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("gzip", forHTTPHeaderField: "Content-Encoding")
        request.setValue(clientVersion, forHTTPHeaderField: "X-Layer-Client-Version")
        request.httpBody = payload
        let (data, response) = try await send(request)
        switch response.statusCode {
        case 201:
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom(Self.decodeDate)
            guard let body = try? decoder.decode(PublishBody.self, from: data) else { throw FlowShareError.invalidResponse }
            return FlowPublishedPrototype(id: body.id, url: body.url, expiresAt: body.expiresAt, deleteToken: body.deleteToken)
        default:
            throw mapped(status: response.statusCode, data: data)
        }
    }

    func fetch(id: String) async throws -> FlowPrototypeBundle {
        var request = URLRequest(url: baseURL.appending(path: "v1/prototypes").appending(path: id))
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let etag = cached(id)?.etag {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await send(request)
        switch response.statusCode {
        case 200:
            let json = decodedBody(data)
            let bundle = try FlowPrototypeBundle.decode(json)
            store(id, etag: response.value(forHTTPHeaderField: "ETag"), bundle: bundle)
            return bundle
        case 304:
            guard let cached = cached(id) else { throw FlowShareError.invalidResponse }
            return cached.bundle
        default:
            throw mapped(status: response.statusCode, data: data)
        }
    }

    func revoke(id: String, deleteToken: String) async throws {
        var request = URLRequest(url: baseURL.appending(path: "v1/prototypes").appending(path: id))
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(deleteToken)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await send(request)
        switch response.statusCode {
        case 204:
            forget(id)
        default:
            throw mapped(status: response.statusCode, data: data)
        }
    }

    private static func decodeDate(_ decoder: any Decoder) throws -> Date {
        let raw = try decoder.singleValueContainer().decode(String.self)
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: raw) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: raw))
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw FlowShareError.invalidResponse }
            return (data, http)
        } catch let error as FlowShareError {
            throw error
        } catch {
            throw FlowShareError.transport
        }
    }

    private func mapped(status: Int, data: Data) -> FlowShareError {
        switch status {
        case 401: .unauthorized
        case 404: .notFound
        case 410: .revoked
        case 413: .payloadTooLarge
        case 429: .rateLimited
        case 503: .serverUnavailable
        default:
            if let body = try? JSONDecoder().decode(FailureBody.self, from: data), body.error == "revoked" {
                .revoked
            } else {
                .invalidResponse
            }
        }
    }

    private func decodedBody(_ data: Data) -> Data {
        if (try? JSONSerialization.jsonObject(with: data)) != nil { return data }
        return (try? FlowGzip.decompress(data)) ?? data
    }

    private func cached(_ id: String) -> Cached? {
        lock.lock()
        defer { lock.unlock() }
        return cache[id]
    }

    private func store(_ id: String, etag: String?, bundle: FlowPrototypeBundle) {
        lock.lock()
        cache[id] = Cached(etag: etag, bundle: bundle)
        lock.unlock()
    }

    private func forget(_ id: String) {
        lock.lock()
        cache[id] = nil
        lock.unlock()
    }
}
