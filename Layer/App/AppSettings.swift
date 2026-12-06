import Foundation

enum AppSettings {
    nonisolated(unsafe) static let defaults: UserDefaults = {
        guard isRunningUnitTests, let defaults = UserDefaults(suiteName: unitTestSuite) else { return .standard }
        defaults.removePersistentDomain(forName: unitTestSuite)
        return defaults
    }()

    static let unitTestSuite = "kahshin.Layer.unit-tests"

    static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestBundlePath"]?.hasSuffix(".xctest") == true
    }
}
