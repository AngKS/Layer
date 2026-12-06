import Foundation

extension ModelPreferences {
    static func serverURL(for provider: HostedProvider) -> URL {
        URL(string: "http://localhost:1234/v1")!
    }
}
