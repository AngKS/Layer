import Foundation
import Observation

enum VoiceTarget: Equatable, Sendable {
    case thing(CanvasSelection)
    case canvas(CGPoint)
    case screenEdit(TreeScreen.ID)
}

@MainActor
final class PhoneLine {
    static let shared = PhoneLine()

    weak var call: VoiceCall?
}

@MainActor
@Observable
final class VoiceCall {
    enum Listening {
        case continuous(any VoiceRoute)
        case onRequest(makeRoute: @MainActor () -> any VoiceRoute)
    }

    enum Phase: Equatable {
        case starting
        case listening
        case working
        case ended
    }

    enum LocalAction: Equatable {
        case stop
        case hangUp
    }

    struct Caption: Equatable {
        enum Kind: Equatable {
            case hearing
            case working
            case done
            case said
            case problem
        }

        var kind: Kind
        var text: String
        var id = UUID()
        var command: Int?

        static func == (lhs: Caption, rhs: Caption) -> Bool {
            lhs.kind == rhs.kind && lhs.text == rhs.text
        }
    }

    enum Progress: Equatable {
        case working(String?)
        case done(String)
        case said(String)
        case problem(String)
        case over
    }

    static let tooSoon = "Didn't catch that. Wait for the tap, then speak."

    static let missedTheEnd = "Didn't catch the end of that."

    static let levelCount = 28

    @ObservationIgnored let line: PhoneLine

    private(set) var phase = Phase.starting
    private(set) var caption: Caption?
    private(set) var startedAt: Date?
    private(set) var levels: [Float] = []
    private(set) var queuedCount = 0
    @ObservationIgnored private(set) var commandsTaken = 0
    private(set) var settling: Set<Int> = []
    private(set) var commandLines: [Int: Caption] = [:]
    private(set) var endReason: String?
    private(set) var isHearing = false
    private(set) var isListeningAsAsked = false
    private(set) var hasOpenListen = false

    @ObservationIgnored var captionTimes: (done: Duration, problem: Duration) = (.seconds(3), .seconds(6))
    @ObservationIgnored var onEnd: (() -> Void)?
    @ObservationIgnored var onCommandStarts: ((VoiceTarget?) -> Void)?
    @ObservationIgnored var finishWait: Duration = .seconds(3)
    @ObservationIgnored var gate: VoiceCommandGate?

    @ObservationIgnored private let listeningStyle: Listening
    @ObservationIgnored private let runner: any VoiceCommandRunner
    @ObservationIgnored private let vocabulary: @MainActor () -> [String]
    @ObservationIgnored private var queue: [(text: String, target: VoiceTarget?, number: Int)] = []
    @ObservationIgnored private var open: Ear?
    @ObservationIgnored private var spare: (any VoiceRoute)?
    @ObservationIgnored private var finishing: [Ear] = []
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var running: Task<VoiceOutcome, Never>?
    @ObservationIgnored private var captionClearing: Task<Void, Never>?

    init(listening: Listening, runner: any VoiceCommandRunner, vocabulary: @escaping @MainActor () -> [String] = { [] }, line: PhoneLine = .shared) {
        listeningStyle = listening
        self.runner = runner
        self.vocabulary = vocabulary
        self.line = line
    }

    convenience init(
        route: any VoiceRoute, runner: any VoiceCommandRunner,
        vocabulary: @escaping @MainActor () -> [String] = { [] }, line: PhoneLine = .shared
    ) {
        self.init(listening: .continuous(route), runner: runner, vocabulary: vocabulary, line: line)
    }

    private var listensOnRequest: Bool {
        if case .onRequest = listeningStyle { true } else { false }
    }

    func start() async {
        guard phase == .starting, listening == nil else { return }
        guard case .continuous(let route) = listeningStyle else {
            if case .onRequest(let makeRoute) = listeningStyle {
                let route = makeRoute()
                spare = route
                Task { await route.prepare() }
            }
            await runner.warmUp()
            guard phase == .starting else { return }
            VoiceLog.log.info("call: listening when asked")
            phase = .listening
            startedAt = .now
            return
        }
        if let other = line.call, other !== self { other.end() }
        line.call = self
        show(.working, "Getting ready to listen…")
        VoiceLog.log.info("call: getting ready")
        let runner = runner
        Task { await runner.warmUp() }
        do {
            let events = try await route.start(vocabulary: vocabulary())
            guard phase == .starting else { return }
            VoiceLog.log.info("call: listening")
            phase = .listening
            startedAt = .now
            caption = nil
            listening = Task { [weak self] in
                for await event in events {
                    self?.handle(event)
                }
            }
        } catch {
            VoiceLog.log.error("call: couldn't start: \(String(reflecting: error), privacy: .public)")
            end(because: (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    func end() {
        end(because: nil)
    }

    private func end(because reason: String?) {
        guard phase != .ended else { return }
        VoiceLog.log.info("call: ended, \(reason ?? "hung up", privacy: .public)")
        phase = .ended
        endReason = reason
        if case .continuous(let route) = listeningStyle { route.stop() }
        for ear in [open].compactMap(\.self) + finishing { ear.close() }
        open = nil
        spare = nil
        finishing.removeAll()
        settling = []
        isHearing = false
        isListeningAsAsked = false
        hasOpenListen = false
        listening?.cancel()
        running?.cancel()
        worker?.cancel()
        captionClearing?.cancel()
        letGoOfFragment()
        queue.removeAll()
        queuedCount = 0
        working = nil
        caption = nil
        commandLines = [:]
        if line.call === self { line.call = nil }
        onEnd?()
    }

    @MainActor
    private final class Ear {
        let route: any VoiceRoute
        let target: VoiceTarget?
        var hasStarted = false
        var heardWords = false
        var number: Int?
        var events: Task<Void, Never>?
        var deadline: Task<Void, Never>?

        init(route: any VoiceRoute, target: VoiceTarget?) {
            self.route = route
            self.target = target
        }

        func close() {
            route.stop()
            events?.cancel()
            deadline?.cancel()
        }

        isolated deinit {
            close()
        }
    }

    func listen(for target: VoiceTarget?) async {
        guard case .onRequest(let makeRoute) = listeningStyle, phase == .listening || phase == .working else { return }
        if let open { close(open) }
        let ear = Ear(route: spare ?? makeRoute(), target: target)
        spare = nil
        open = ear
        levels = []
        isListeningAsAsked = false
        hasOpenListen = true
        do {
            let events = try await ear.route.start(vocabulary: vocabulary())
            guard open === ear, phase != .ended else {
                ear.route.stop()
                return
            }
            VoiceLog.log.info("call: listening, as asked")
            ear.hasStarted = true
            isHearing = true
            isListeningAsAsked = true
            ear.events = Task { [weak self, weak ear] in
                for await event in events {
                    guard let self, let ear else { return }
                    self.handle(event, from: ear)
                }
                guard let self, let ear else { return }
                self.close(ear)
            }
        } catch {
            VoiceLog.log.error("call: couldn't listen: \(String(reflecting: error), privacy: .public)")
            guard open === ear else { return }
            close(ear)
            show(.problem, (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    @discardableResult
    func send() -> Int? {
        guard let ear = open else { return nil }
        commandsTaken += 1
        let number = commandsTaken
        ear.number = number
        guard ear.hasStarted else {
            VoiceLog.log.info("call: sent before the route could hear")
            close(ear)
            show(.problem, Self.tooSoon, about: number)
            return number
        }
        open = nil
        isListeningAsAsked = false
        hasOpenListen = false
        finishing.append(ear)
        settling.insert(number)
        ear.route.finish()
        let wait = finishWait
        ear.deadline = Task { [weak self, weak ear] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self, let ear else { return }
            VoiceLog.log.error("call: a sent route didn't finish in time")
            self.close(ear)
            if ear.heardWords { self.show(.problem, Self.missedTheEnd, about: number) }
        }
        return number
    }

    func isUnderWay(_ number: Int) -> Bool {
        settling.contains(number) || working == number || queue.contains { $0.number == number }
    }

    func progress(of number: Int) -> Progress {
        _ = queuedCount
        if let line = commandLines[number] {
            switch line.kind {
            case .hearing, .working: return .working(line.text)
            case .done: return .done(line.text)
            case .said: return .said(line.text)
            case .problem: return .problem(line.text)
            }
        }
        return isUnderWay(number) ? .working(nil) : .over
    }

    func cancelListening() {
        guard let ear = open else { return }
        close(ear)
        if caption?.kind == .hearing { caption = nil }
    }

    func stopAllListening() {
        for ear in [open].compactMap(\.self) + finishing { close(ear) }
        spare = nil
        if caption?.kind == .hearing { caption = nil }
    }

    private func close(_ ear: Ear) {
        ear.close()
        if open === ear {
            open = nil
            isListeningAsAsked = false
            hasOpenListen = false
        }
        finishing.removeAll { $0 === ear }
        if let number = ear.number, settling.remove(number) != nil, !queue.isEmpty { startWorker() }
        isHearing = open != nil || !finishing.isEmpty
    }

    private func handle(_ event: VoiceRouteEvent, from ear: Ear) {
        guard open === ear || finishing.contains(where: { $0 === ear }) else { return }
        if case .level = event, open !== ear { return }
        if case .hearing(let words) = event {
            if !words.isEmpty { ear.heardWords = true }
            if let open, open !== ear { return }
        }
        if case .nothingHeard = event {
            guard finishing.contains(where: { $0 === ear }) else { return }
            close(ear)
            if open == nil, caption?.kind == .hearing { caption = nil }
        } else if case .failed(let reason) = event {
            close(ear)
            show(.problem, reason, about: ear.number)
        } else if case .command = event, finishing.contains(where: { $0 === ear }) {
            handle(event, target: ear.target, number: ear.number)
            close(ear)
        } else {
            handle(event, target: ear.target, number: ear.number)
        }
    }

    private func handle(_ event: VoiceRouteEvent, target: VoiceTarget? = nil, number: Int? = nil) {
        guard phase != .ended else { return }
        switch event {
        case .level(let level):
            var latest = levels
            latest.append(level)
            if latest.count > Self.levelCount { latest.removeFirst(latest.count - Self.levelCount) }
            levels = latest
        case .hearing(let words):
            if !words.isEmpty { show(.hearing, words) }
        case .command(let command):
            received(command, target: target, number: number)
        case .nothingHeard:
            break
        case .failed(let reason):
            end(because: reason)
        }
    }

    private func received(_ command: String, target: VoiceTarget?, number: Int? = nil) {
        let command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else { return }
        var action = Self.localAction(for: command)
        if action == .hangUp, listensOnRequest { action = .stop }
        VoiceLog.log.info("call: heard a command of \(command.count) characters\(action == nil ? "" : ", acted on here", privacy: .public): \(command, privacy: .private)")
        if action != nil { letGoOfFragment() }
        switch action {
        case .stop:
            let givenBefore = number ?? .max
            let dropped = queue.map(\.number).filter { $0 < givenBefore }
            queue.removeAll { $0.number < givenBefore }
            queuedCount = queue.count
            for number in dropped { keep(Caption(kind: .done, text: Self.stopped, command: number), for: number) }
            if let running { running.cancel() } else { caption = nil }
        case .hangUp:
            end()
        case nil where listensOnRequest:
            take(command, target: target, number: number)
        case nil:
            var command = command
            if let held = heldFragment {
                command = held + " " + command
                letGoOfFragment()
            }
            if Self.endsMidSentence(command), Self.isWorthAsking(command) {
                hold(command)
            } else {
                take(command, target: nil)
            }
        }
    }

    private func take(_ command: String, target: VoiceTarget?, number: Int? = nil) {
        guard Self.isWorthAsking(command) else {
            VoiceLog.log.info("call: let go, it is no command")
            if caption?.kind == .hearing { caption = nil }
            return
        }
        enqueue(command, target: target, number: number)
    }

    func submit(_ text: String, about target: VoiceTarget?) -> Int? {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, phase == .listening || phase == .working else { return nil }
        VoiceLog.log.info("call: typed a command of \(command.count) characters: \(command, privacy: .private)")
        return enqueue(command, target: target, number: nil)
    }

    @discardableResult
    private func enqueue(_ command: String, target: VoiceTarget?, number: Int?) -> Int {
        let numbered: Int
        if let number {
            numbered = number
        } else {
            commandsTaken += 1
            numbered = commandsTaken
        }
        queue.insert((command, target, numbered), at: queue.firstIndex { $0.number > numbered } ?? queue.endIndex)
        queuedCount = queue.count
        startWorker()
        return numbered
    }

    private func hold(_ fragment: String) {
        VoiceLog.log.info("call: waiting for the rest of a sentence")
        heldFragment = fragment
        show(.hearing, fragment)
        let wait = fragmentWait
        fragmentTimer = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self, let held = self.heldFragment, self.phase != .ended else { return }
            self.letGoOfFragment()
            self.take(held, target: nil)
        }
    }

    private func letGoOfFragment() {
        heldFragment = nil
        fragmentTimer?.cancel()
        fragmentTimer = nil
    }

    static func localAction(for command: String) -> LocalAction? {
        let words = command.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !["please", "ok", "okay", "thank", "thanks", "you", "cool"].contains($0) }
            .joined(separator: " ")
        switch words {
        case "stop", "cancel", "stop that", "cancel that", "stop it", "cancel it": return .stop
        case "hang up", "end call", "end the call", "goodbye", "bye", "bye bye": return .hangUp
        default: return nil
        }
    }

    @ObservationIgnored var fragmentWait: Duration = .seconds(4)
    @ObservationIgnored private var heldFragment: String?
    @ObservationIgnored private var fragmentTimer: Task<Void, Never>?

    static func endsMidSentence(_ command: String) -> Bool {
        let words = command.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard let last = words.last else { return false }
        return needsMore.contains(last)
    }

    private static let needsMore: Set<String> = [
        "to", "the", "a", "an", "and", "or", "but", "of", "for", "with", "into", "onto", "at", "by", "from", "my", "your",
        "its", "their", "then", "than", "as", "is", "are", "be", "so", "because", "about", "below", "above", "beside",
        "under", "between", "make", "put", "move", "set", "change", "add", "give", "want", "can", "could", "would",
    ]

    static func isWorthAsking(_ command: String) -> Bool {
        let words = command.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !noises.contains($0) }
        return words.count > 1 || (words.count == 1 && commandsOfOneWord.contains(words[0]))
    }

    private static let noises: Set<String> = [
        "so", "um", "uh", "er", "erm", "hmm", "mm", "ah", "oh", "okay", "ok", "yeah", "yes", "yep", "no", "nope", "well",
        "right", "like", "and", "then", "but", "the", "a", "an", "you", "please", "hey", "hi", "hello",
        "cool", "nice", "great", "awesome", "perfect", "good", "alright", "sure", "wow", "thanks", "thank",
    ]

    private static let commandsOfOneWord: Set<String> = [
        "undo", "redo", "delete", "duplicate", "bigger", "larger", "smaller", "bold", "centre", "center",
    ]

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.phase != .ended, let next = self.queue.first,
                      !self.settling.contains(where: { $0 < next.number }) else { break }
                let (command, target, number) = self.queue.removeFirst()
                self.queuedCount = self.queue.count
                self.phase = .working
                self.working = number
                let gate = self.gate
                let waits = gate?.isBusy == true
                self.show(.working, waits ? Self.waitingItsTurn : "Thinking…", about: number)
                let runner = self.runner
                let run = Task { [weak self] () -> VoiceOutcome in
                    if let gate {
                        guard await gate.enter() else { return VoiceOutcome(wasCancelled: true) }
                    }
                    defer { gate?.leave() }
                    guard let self, self.phase != .ended, !Task.isCancelled else { return VoiceOutcome(wasCancelled: true) }
                    if waits { self.show(.working, "Thinking…", about: number) }
                    self.onCommandStarts?(target)
                    return await runner.run(command, about: target)
                }
                self.running = run
                let outcome = await run.value
                self.running = nil
                guard self.phase != .ended else { break }
                self.show(outcome, about: number)
                self.working = nil
                if outcome.wasCancelled || outcome.problem != nil {
                    Task { await runner.warmUp() }
                }
                if outcome.endsCall, !self.listensOnRequest {
                    self.end()
                    break
                }
            }
            guard let self else { return }
            self.worker = nil
            if self.phase == .working { self.phase = .listening }
        }
    }

    static let waitingItsTurn = "Waiting for the last command…"

    private(set) var working: Int?

    func showStep(_ text: String) {
        guard phase == .working else { return }
        show(.working, text, about: working)
    }

    private func show(_ outcome: VoiceOutcome, about command: Int) {
        VoiceLog.log.info("""
            call: command over. steps \(outcome.lines.count), stopped \(outcome.wasCancelled), \
            problem: \(outcome.problem ?? "none", privacy: .private), said: \(outcome.said, privacy: .private)
            """)
        if outcome.wasCancelled {
            show(.done, Self.stopped, about: command)
        } else if let problem = outcome.problem {
            show(.problem, problem, about: command)
        } else if let line = outcome.lines.last {
            show(.done, line, about: command)
        } else if !outcome.said.isEmpty {
            show(.said, outcome.said, about: command)
        } else {
            caption = nil
            commandLines[command] = nil
        }
    }

    static let stopped = "Stopped"

    private func show(_ kind: Caption.Kind, _ text: String, about command: Int? = nil) {
        captionClearing?.cancel()
        let shown = Caption(kind: kind, text: text, command: command)
        caption = shown
        if let command { keep(shown, for: command) }
        guard let time = lasts(kind) else { return }
        captionClearing = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled, let self, self.caption?.id == shown.id else { return }
            self.caption = nil
        }
    }

    private func keep(_ line: Caption, for command: Int) {
        commandLines[command] = line
        guard let time = lasts(line.kind) else { return }
        Task { [weak self] in
            try? await Task.sleep(for: time)
            guard let self, self.commandLines[command]?.id == line.id else { return }
            self.commandLines[command] = nil
        }
    }

    private func lasts(_ kind: Caption.Kind) -> Duration? {
        switch kind {
        case .done: captionTimes.done
        case .problem, .said: captionTimes.problem
        case .hearing, .working: nil
        }
    }
}
