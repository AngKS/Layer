import Foundation
import os

#if DEBUG
enum GenerationWork {
    static func commits(on screen: TreeScreen.ID) -> Int { work.withLock { $0.commits[screen] ?? 0 } }

    static func layoutsAhead(of rootID: UUID) -> (total: Int, onMainThread: Int) {
        work.withLock { $0.ahead[rootID] ?? (0, 0) }
    }

    static func committed(on screen: TreeScreen.ID) {
        work.withLock { $0.commits[screen, default: 0] += 1 }
    }

    static func laidOutAhead(_ rootID: UUID, onMainThread: Bool) {
        work.withLock { work in
            var counts = work.ahead[rootID] ?? (0, 0)
            counts.total += 1
            if onMainThread { counts.onMainThread += 1 }
            work.ahead[rootID] = counts
        }
    }

    private struct Work: Sendable {
        var commits: [TreeScreen.ID: Int] = [:]
        var ahead: [UUID: (total: Int, onMainThread: Int)] = [:]
    }

    private static let work = OSAllocatedUnfairLock(initialState: Work())
}
#endif
