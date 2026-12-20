import Foundation

enum FlowLink {
    static let host = "layer-flow-backend.angkahshin.workers.dev"
    static let baseURL = URL(string: "https://layer-flow-backend.angkahshin.workers.dev")!

    static func shareURL(id: String) -> URL {
        baseURL.appending(path: "p").appending(path: id)
    }

    static func prototypeID(from url: URL) -> String? {
        guard let host = url.host, host.caseInsensitiveCompare(Self.host) == .orderedSame else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0] == "p" { return sanitized(parts[1]) }
        if parts.count >= 3, parts[0] == "v1", parts[1] == "prototypes" { return sanitized(parts[2]) }
        return nil
    }

    static func prototypeID(fromLaunchEnvironment environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        guard let raw = environment["_XCAppClipURL"], let url = URL(string: raw) else { return nil }
        return prototypeID(from: url)
    }

    private static func sanitized(_ id: String) -> String? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 128 else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }
}
