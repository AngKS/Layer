import Foundation
@testable import Layer
import Testing
import UIKit

@Suite(.serialized) struct FlowShareTests {
    @Test func gzipRoundTripsJSON() throws {
        let original = Data(#"{"schemaVersion":1,"screens":[]}"#.utf8)
        let compressed = try FlowGzip.compress(original)
        #expect(compressed.starts(with: [0x1f, 0x8b]))
        #expect(try FlowGzip.decompress(compressed) == original)
        #expect(compressed.count < original.count + 32)
    }

    @Test func packingStripsInkDrawingsAndUndoAndKeepsPlayableScreens() throws {
        var drawing = LayerNode(kind: .drawing)
        drawing.content.ink = Data([0x01, 0x02])
        var button = LayerNode(kind: .button)
        button.content.text = "Go"
        button.interaction = .push(screenID: UUID())
        var home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        home.root.children = [button, drawing]
        home.root.content.ink = Data([0x09])
        var content = TreeContent()
        content.title = "Checkout"
        content.screens = [home]
        content.startScreenID = home.id
        content.canvas = [drawing]
        let packed = try FlowPrototypeBundle.pack(from: content, pictures: [:])
        #expect(packed.schemaVersion == 1)
        #expect(packed.title == "Checkout")
        #expect(packed.startScreenID == home.id)
        #expect(packed.screens[0].root.children.map(\.kind) == [.button])
        #expect(packed.screens[0].root.content.ink == nil)
        #expect(packed.tree.canvas.isEmpty)
        let encoded = try packed.encoded()
        let json = try #require(String(data: encoded, encoding: .utf8))
        #expect(!json.contains("undo"))
        let decoded = try FlowPrototypeBundle.decode(encoded)
        #expect(decoded.screens[0].root.children[0].interaction?.screenID == button.interaction?.screenID)
    }

    @Test func packingDownscalesReferencedPictures() throws {
        let imageID = UUID()
        var picture = LayerNode(kind: .image)
        picture.content.imageID = imageID
        var home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        home.root.children = [picture]
        var content = TreeContent()
        content.screens = [home]
        let source = UIGraphicsImageRenderer(size: CGSize(width: 2400, height: 1800)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2400, height: 1800))
        }
        let data = try #require(source.jpegData(compressionQuality: 1))
        let packed = try FlowPrototypeBundle.pack(from: content, pictures: [imageID: data])
        let stored = try #require(packed.images[imageID.uuidString])
        #expect(stored.count < data.count)
        let compressed = try packed.compressed()
        #expect(compressed.count < FlowPrototypeBundle.compressedLimit)
    }

    @Test func linksReadPrototypeIDsFromShareAndAPIURLs() {
        let share = URL(string: "https://layer-flow-backend.angkahshin.workers.dev/p/abc_12")!
        #expect(FlowLink.prototypeID(from: share) == "abc_12")
        let api = URL(string: "https://layer-flow-backend.angkahshin.workers.dev/v1/prototypes/abc_12")!
        #expect(FlowLink.prototypeID(from: api) == "abc_12")
        #expect(FlowLink.prototypeID(from: URL(string: "https://example.com/p/abc")!) == nil)
        #expect(FlowLink.prototypeID(fromLaunchEnvironment: ["_XCAppClipURL": share.absoluteString]) == "abc_12")
        #expect(FlowLink.shareURL(id: "abc_12").absoluteString == "https://layer-flow-backend.angkahshin.workers.dev/p/abc_12")
    }

    @Test func qrCodeRendersANativeImage() {
        #expect(FlowQRCode.image(for: "https://layer-flow-backend.angkahshin.workers.dev/p/abc") != nil)
    }

    @Test func clientPublishesFetchesCachesAndRevokes() async throws {
        let bundle = try sampleBundle()
        let publishedJSON = """
        {"id":"proto1","url":"https://layer-flow-backend.angkahshin.workers.dev/p/proto1","expiresAt":"2026-12-27T00:00:00Z","deleteToken":"dt_secret"}
        """
        let encoded = try bundle.encoded()
        FlowStubProtocol.handler = { request in
            let path = request.url?.path ?? ""
            switch (request.httpMethod, path) {
            case ("POST", "/v1/prototypes"):
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer upload-token")
                #expect(request.value(forHTTPHeaderField: "Content-Encoding") == "gzip")
                #expect(request.value(forHTTPHeaderField: "X-Layer-Client-Version") == "0.3.0")
                let body = try #require(Self.body(of: request))
                #expect(body.starts(with: [0x1f, 0x8b]))
                return (Self.response(201, url: request.url!), Data(publishedJSON.utf8))
            case ("GET", "/v1/prototypes/proto1"):
                if request.value(forHTTPHeaderField: "If-None-Match") == "\"v1\"" {
                    return (Self.response(304, url: request.url!, headers: ["ETag": "\"v1\""]), Data())
                }
                return (Self.response(200, url: request.url!, headers: ["ETag": "\"v1\""]), encoded)
            case ("DELETE", "/v1/prototypes/proto1"):
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer dt_secret")
                return (Self.response(204, url: request.url!), Data())
            default:
                return (Self.response(404, url: request.url!), Data(#"{"error":"not_found","message":"missing"}"#.utf8))
            }
        }
        let client = Self.client(token: "upload-token")
        let published = try await client.publish(bundle)
        #expect(published.id == "proto1")
        #expect(published.deleteToken == "dt_secret")
        let fetched = try await client.fetch(id: "proto1")
        #expect(fetched.title == bundle.title)
        let cached = try await client.fetch(id: "proto1")
        #expect(cached == fetched)
        try await client.revoke(id: "proto1", deleteToken: "dt_secret")
    }

    @Test func clientMapsBackendFailures() async throws {
        let cases: [(Int, FlowShareError)] = [
            (401, .unauthorized),
            (404, .notFound),
            (410, .revoked),
            (413, .payloadTooLarge),
            (429, .rateLimited),
            (503, .serverUnavailable),
        ]
        for (status, expected) in cases {
            FlowStubProtocol.handler = { request in
                (Self.response(status, url: request.url!), Data(#"{"error":"x","message":"y"}"#.utf8))
            }
            let client = Self.client(token: "upload-token")
            if status == 401 || status == 413 {
                await #expect(throws: expected) { try await client.publish(try sampleBundle()) }
            } else {
                await #expect(throws: expected) { try await client.fetch(id: "missing") }
            }
        }
        let bare = Self.client(token: "")
        await #expect(throws: FlowShareError.missingUploadToken) { try await bare.publish(try sampleBundle()) }
    }

    @Test @MainActor func aPrototypeClosedWhileItLoadsStaysClosed() async throws {
        let encoded = try sampleBundle().encoded()
        FlowStubProtocol.handler = { request in
            Thread.sleep(forTimeInterval: 0.2)
            return (Self.response(200, url: request.url!), encoded)
        }
        let incoming = FlowIncoming(client: Self.client(token: ""))
        incoming.open(id: "slow")
        try await Task.sleep(for: .milliseconds(50))
        incoming.close()
        try await Task.sleep(for: .milliseconds(600))
        #expect(incoming.phase == .idle)
        #expect(incoming.bundle == nil)
    }

    private func sampleBundle() throws -> FlowPrototypeBundle {
        let home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        var content = TreeContent()
        content.title = "Sample"
        content.screens = [home]
        return try FlowPrototypeBundle.pack(from: content, pictures: [:])
    }

    private static func client(token: String) -> FlowShareClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FlowStubProtocol.self]
        return FlowShareClient(session: URLSession(configuration: configuration), uploadToken: token, clientVersion: "0.3.0")
    }

    private static func response(_ status: Int, url: URL, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    private static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: 1024)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

private class FlowStubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        do {
            guard let handler = Self.handler else { throw FlowShareError.transport }
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
