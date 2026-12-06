import Foundation

#if DEBUG
enum ListWork {
    nonisolated(unsafe) private(set) static var elementsWritten = 0

    static func wrote(_ count: Int = 1) {
        guard count > 0, Thread.isMainThread else { return }
        elementsWritten += count
    }
}
#endif
