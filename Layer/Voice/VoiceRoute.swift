import Foundation

enum VoiceRouteEvent: Sendable, Equatable {
    case level(Float)
    case hearing(String)
    case command(String)
    case nothingHeard
    case failed(String)
}

@MainActor
protocol VoiceRoute: AnyObject {
    func prepare() async
    func start(vocabulary: [String]) async throws -> AsyncStream<VoiceRouteEvent>
    func stop()
    func finish()
}

extension VoiceRoute {
    func prepare() async {}
    func finish() {}
}

@MainActor
protocol VoiceCommandRunner: AnyObject {
    func run(_ command: String) async -> VoiceOutcome
    func run(_ command: String, about target: VoiceTarget?) async -> VoiceOutcome
    func warmUp() async
}

extension VoiceCommandRunner {
    func warmUp() async {}

    func run(_ command: String, about target: VoiceTarget?) async -> VoiceOutcome {
        await run(command)
    }
}

@MainActor
final class VoiceCommandGate {
    private(set) var isBusy = false
    private var waiting: [(id: UUID, turn: CheckedContinuation<Bool, Never>)] = []

    func enter() async -> Bool {
        guard isBusy else {
            isBusy = true
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { turn in
                if Task.isCancelled {
                    turn.resume(returning: false)
                } else {
                    waiting.append((id, turn))
                }
            }
        } onCancel: {
            Task { @MainActor in self.giveUp(id) }
        }
    }

    func leave() {
        guard !waiting.isEmpty else {
            isBusy = false
            return
        }
        waiting.removeFirst().turn.resume(returning: true)
    }

    private func giveUp(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).turn.resume(returning: false)
    }
}

struct VoiceOutcome: Equatable, Sendable {
    var lines: [String] = []
    var said = ""
    var problem: String?
    var wasCancelled = false
    var endsCall = false
}

struct UtteranceAssembler {
    enum Step: Equatable {
        case wait
        case settle
        case command(String)
        case nothingHeard
    }

    private let pause: Duration
    private let staleness: Duration
    private let patience: Duration
    private let settling: Duration
    private let loudness: Float
    private let endsOnPause: Bool

    private var settledPhrases: [String] = []
    private var unsettled = ""
    private var lastHeard: ContinuousClock.Instant?
    private var lastLoud: ContinuousClock.Instant?
    private var hasSpoken = false
    private var askedToSettle: ContinuousClock.Instant?
    private var settledAt: ContinuousClock.Instant?
    private var endedOnStaleWords = false
    private var takenUnsettled: String?
    private var isFinishing = false

    init(
        endsOnPause: Bool = true,
        pause: Duration = .milliseconds(1800), staleness: Duration = .milliseconds(2500), patience: Duration = .milliseconds(1500),
        settling: Duration = .milliseconds(250), loudness: Float = 0.2
    ) {
        self.endsOnPause = endsOnPause
        self.pause = pause
        self.staleness = staleness
        self.patience = patience
        self.settling = settling
        self.loudness = loudness
    }

    var hearing: String {
        (settledPhrases + (unsettled.isEmpty ? [] : [unsettled])).joined(separator: " ")
    }

    mutating func sound(level: Float, at now: ContinuousClock.Instant) {
        guard level >= loudness else { return }
        if lastLoud.map({ now > $0 }) != false { lastLoud = now }
        hasSpoken = true
        guard !endedOnStaleWords, !isFinishing else { return }
        if let askedToSettle, now < askedToSettle { return }
        askedToSettle = nil
        settledAt = nil
    }

    mutating func heard(_ text: String, isFinal: Bool, at now: ContinuousClock.Instant) {
        let words = String(text.drop { $0.isPunctuation || $0.isWhitespace }).trimmingCharacters(in: .whitespacesAndNewlines)
        if isFinal {
            unsettled = ""
            if let taken = takenUnsettled {
                takenUnsettled = nil
                if Self.areTheSame(taken, words) { return }
            }
            guard !words.isEmpty else { return }
            settledPhrases.append(words)
        } else {
            guard words != unsettled else { return }
            unsettled = words
        }
        lastHeard = now
    }

    mutating func settled(at now: ContinuousClock.Instant) {
        guard askedToSettle != nil else { return }
        settledAt = now
    }

    mutating func finishNow(at now: ContinuousClock.Instant) {
        isFinishing = true
    }

    mutating func next(at now: ContinuousClock.Instant) -> Step {
        let hasWords = !settledPhrases.isEmpty || !unsettled.isEmpty
        guard hasWords || hasSpoken || isFinishing else { return .wait }

        if let askedToSettle {
            if let settledAt {
                let isSettled = now - settledAt >= settling && lastHeard.map({ now - $0 >= settling }) != false
                guard isSettled || now - askedToSettle >= patience else { return .wait }
                if !isSettled, !unsettled.isEmpty { takenUnsettled = unsettled }
                return take()
            }
            guard now - askedToSettle >= patience else { return .wait }
            if !unsettled.isEmpty { takenUnsettled = unsettled }
            return take()
        }

        let isQuiet = endsOnPause && hasSpoken && lastLoud.map { now - $0 >= pause } == true
        let isStale = endsOnPause && hasWords && lastHeard.map { now - $0 >= staleness } == true
        guard isQuiet || isStale || isFinishing else { return .wait }
        askedToSettle = now
        endedOnStaleWords = !isQuiet && !isFinishing
        return .settle
    }

    private mutating func take() -> Step {
        let command = hearing
        let wasFinishing = isFinishing
        settledPhrases = []
        unsettled = ""
        lastHeard = nil
        hasSpoken = false
        askedToSettle = nil
        settledAt = nil
        endedOnStaleWords = false
        isFinishing = false
        if command.isEmpty { return wasFinishing ? .nothingHeard : .wait }
        return .command(command)
    }

    private static func areTheSame(_ one: String, _ other: String) -> Bool {
        func plain(_ text: String) -> String {
            text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
        }
        let (a, b) = (plain(one), plain(other))
        return !a.isEmpty && !b.isEmpty && (a.hasPrefix(b) || b.hasPrefix(a))
    }
}
