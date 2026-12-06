import AVFoundation
import Foundation
import Testing
@testable import Layer

@MainActor
final class FakeAudioSource: VoiceAudioSource {
    private var continuation: AsyncStream<AudioChunk>.Continuation?
    private(set) var isStopped = false
    private(set) var wasStarted = false
    private(set) var isRunning = false
    var startError: (any Error)?
    var holdsStart = false
    let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!

    func start() async throws -> AsyncStream<AudioChunk> {
        wasStarted = true
        while holdsStart { try? await Task.sleep(for: .milliseconds(5)) }
        if let startError { throw startError }
        let (sound, continuation) = AsyncStream<AudioChunk>.makeStream()
        self.continuation = continuation
        isRunning = true
        return sound
    }

    func stop() {
        isStopped = true
        isRunning = false
        continuation?.finish()
    }

    func play(amplitude: Float) {
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
        buffer.frameLength = 1600
        let samples = buffer.floatChannelData![0]
        for index in 0..<1600 { samples[index] = amplitude * sin(Float(index) * 2 * .pi * 440 / 16000) }
        continuation?.yield(AudioChunk(buffer: buffer))
    }

    func cutOut() {
        continuation?.finish()
    }
}

final class FakeRecogniser: PhraseRecogniser, @unchecked Sendable {
    private let state = NSLock()
    private var continuation: AsyncThrowingStream<HeardPhrase, any Error>.Continuation?
    private var settles = 0
    private var stopped = false
    private var told: [String] = []
    private var chunks = 0
    private var heldBack: [HeardPhrase] = []
    var startError: (any Error)?
    var prepareError: (any Error)?
    private var holding = false
    private var holdingStart = false
    private var holdingSettle = false
    private var started = false
    private var startWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var abandonedWaits: Set<UUID> = []

    var holdsPrepare: Bool {
        get { state.withLock { holding } }
        set { state.withLock { holding = newValue } }
    }

    var holdsStart: Bool {
        get { state.withLock { holdingStart } }
        set { state.withLock { holdingStart = newValue } }
    }

    var holdsSettle: Bool {
        get { state.withLock { holdingSettle } }
        set { state.withLock { holdingSettle = newValue } }
    }

    var wasStarted: Bool { state.withLock { started } }

    func untilStarted() async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiter in
                let resumesNow = state.withLock {
                    let now = started || abandonedWaits.contains(id)
                    if !now { startWaiters[id] = waiter }
                    return now
                }
                if resumesNow { waiter.resume() }
            }
        } onCancel: {
            let waiter = state.withLock {
                abandonedWaits.insert(id)
                return startWaiters.removeValue(forKey: id)
            }
            waiter?.resume()
        }
    }

    func prepare() async throws {
        while holdsPrepare { try? await Task.sleep(for: .milliseconds(5)) }
        if let prepareError { throw prepareError }
    }

    func holdBack(_ text: String) {
        state.withLock { heldBack.append(HeardPhrase(text: text, isFinal: true)) }
    }

    var settleCount: Int { state.withLock { settles } }
    var isStopped: Bool { state.withLock { stopped } }
    var vocabulary: [String] { state.withLock { told } }
    var chunksHeard: Int { state.withLock { chunks } }

    func start(sound: AsyncStream<AudioChunk>, format: AVAudioFormat, vocabulary: [String]) async throws -> AsyncThrowingStream<HeardPhrase, any Error> {
        while holdsStart { try? await Task.sleep(for: .milliseconds(5)) }
        if let startError { throw startError }
        let (phrases, continuation) = AsyncThrowingStream<HeardPhrase, any Error>.makeStream()
        let waiters = state.withLock {
            self.continuation = continuation
            told = vocabulary
            started = true
            defer { startWaiters = [:] }
            return startWaiters
        }
        for waiter in waiters.values { waiter.resume() }
        Task {
            for await _ in sound { self.state.withLock { self.chunks += 1 } }
        }
        return phrases
    }

    func settle() async -> Bool {
        let (continuation, phrases, started) = state.withLock {
            settles += 1
            defer { heldBack = [] }
            return (self.continuation, heldBack, self.started)
        }
        guard started else { return false }
        for phrase in phrases { continuation?.yield(phrase) }
        while holdsSettle { try? await Task.sleep(for: .milliseconds(5)) }
        return true
    }

    func stop() async {
        let continuation = state.withLock {
            stopped = true
            return self.continuation
        }
        continuation?.finish()
    }

    func hear(_ text: String, isFinal: Bool) {
        state.withLock { continuation }?.yield(HeardPhrase(text: text, isFinal: isFinal))
    }

    func fail(with error: any Error) {
        state.withLock { continuation }?.finish(throwing: error)
    }
}

@MainActor
private final class Received {
    var events: [VoiceRouteEvent] = []
}

private struct Handed<Value>: @unchecked Sendable {
    let value: Value
}

@Suite("The microphone")
struct MicrophoneTapTests {
    @Test func soundIsTakenOnWhateverThreadTheEngineBringsItOn() async {
        let (sound, continuation) = AsyncStream<AudioChunk>.makeStream()
        let block = Handed(value: AudioEngineHardware.tapBlock(handingTo: { continuation.yield($0) }))
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160)!
        buffer.frameLength = 160
        let handed = Handed(value: buffer)

        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue(label: "a thread of the engine's").async {
                block.value(handed.value, AVAudioTime(hostTime: 0))
                done.resume()
            }
        }
        continuation.finish()

        var chunks = 0
        for await _ in sound { chunks += 1 }
        #expect(chunks == 1)
    }

    private func chunk() -> AudioChunk {
        let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160)!
        buffer.frameLength = 160
        return AudioChunk(buffer: buffer)
    }

    private func count(_ sound: AsyncStream<AudioChunk>) -> Task<Int, Never> {
        Task {
            var chunks = 0
            for await _ in sound { chunks += 1 }
            return chunks
        }
    }

    @Test func overlappingListenersShareOneMicrophone() async throws {
        let hardware = FakeHardware()
        let microphone = Microphone(hardware: hardware)
        let first = try await microphone.listen()
        let second = try await microphone.listen()
        #expect(hardware.starts == 1)
        let firstHeard = count(first.sound), secondHeard = count(second.sound)
        hardware.play(chunk())
        microphone.stopListening(first.listener)
        #expect(await firstHeard.value == 1)
        try await Task.sleep(for: .milliseconds(50))
        #expect(hardware.stops == 0)
        hardware.play(chunk())
        microphone.stopListening(second.listener)
        #expect(await secondHeard.value == 2)
        #expect(await eventuallyOff { hardware.stops == 1 })
        #expect(hardware.starts == 1)
    }

    @Test func theMicrophoneComesBackOnForTheNextListener() async throws {
        let hardware = FakeHardware()
        let microphone = Microphone(hardware: hardware)
        let first = try await microphone.listen()
        microphone.stopListening(first.listener)
        let second = try await microphone.listen()
        #expect(await eventuallyOff { hardware.starts + hardware.stops >= 1 })
        #expect(hardware.starts - hardware.stops == 1)
        microphone.stopListening(second.listener)
        #expect(await eventuallyOff { hardware.starts == hardware.stops })
    }

    @Test func aMicrophoneThatCannotStartCountsNoListener() async throws {
        let hardware = FakeHardware()
        hardware.startError = DictationRoute.Failure.microphoneUnavailable
        let microphone = Microphone(hardware: hardware)
        await #expect(throws: DictationRoute.Failure.microphoneUnavailable) { _ = try await microphone.listen() }
        #expect(microphone.listenerCount == 0)
        hardware.startError = nil
        let listening = try await microphone.listen()
        #expect(hardware.starts == 1)
        microphone.stopListening(listening.listener)
    }

    @Test func losingTheMicrophoneEndsEveryonesSound() async throws {
        let hardware = FakeHardware()
        let microphone = Microphone(hardware: hardware)
        let first = try await microphone.listen(), second = try await microphone.listen()
        let firstHeard = count(first.sound), secondHeard = count(second.sound)
        hardware.loseIt()
        #expect(await firstHeard.value == 0)
        #expect(await secondHeard.value == 0)
        #expect(await eventuallyOff { hardware.stops == 1 })
        #expect(microphone.listenerCount == 0)
    }

    @Test func aLateLossOfAnEarlierMicrophoneIsIgnored() async throws {
        let hardware = FakeHardware()
        let microphone = Microphone(hardware: hardware)
        let first = try await microphone.listen()
        microphone.stopListening(first.listener)
        #expect(await eventuallyOff { hardware.stops == 1 })
        let second = try await microphone.listen()
        #expect(hardware.starts == 2)
        hardware.loseIt(fromStart: 0)
        try await Task.sleep(for: .milliseconds(50))
        #expect(hardware.stops == 1 && microphone.listenerCount == 1)
        microphone.stopListening(second.listener)
    }

    @Test @MainActor func aTapLetGoOfWithoutStoppingLetsGoOfTheMicrophone() async throws {
        let hardware = FakeHardware()
        let microphone = Microphone(hardware: hardware)
        var tap: MicrophoneTap? = MicrophoneTap(microphone: microphone, askForAccess: { true })
        _ = try await tap?.start()
        #expect(microphone.listenerCount == 1)
        tap = nil
        #expect(microphone.listenerCount == 0)
        #expect(await eventuallyOff { hardware.stops == 1 })
    }

    @Test @MainActor func aTapStoppedWhileAskingNeverTurnsTheMicrophoneOn() async throws {
        let hardware = FakeHardware()
        let microphone = Microphone(hardware: hardware)
        let answer = AsyncStream<Bool>.makeStream()
        let tap = MicrophoneTap(microphone: microphone, askForAccess: {
            for await allowed in answer.stream { return allowed }
            return false
        })
        let starting = Task { try await tap.start() }
        try await Task.sleep(for: .milliseconds(30))
        tap.stop()
        answer.continuation.yield(true)
        await #expect(throws: CancellationError.self) { _ = try await starting.value }
        #expect(hardware.starts == 0 && microphone.listenerCount == 0)
    }

    private func eventuallyOff(_ condition: @Sendable () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition() {
            if ContinuousClock.now > deadline { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }
}

final class FakeHardware: MicrophoneHardware, @unchecked Sendable {
    private let state = NSLock()
    private var started = 0
    private var stopped = 0
    private var failure: (any Error)?
    private var hearing: (@Sendable (AudioChunk) -> Void)?
    private var lost: (@Sendable () -> Void)?
    private var losts: [@Sendable () -> Void] = []

    var starts: Int { state.withLock { started } }
    var stops: Int { state.withLock { stopped } }
    var startError: (any Error)? {
        get { state.withLock { failure } }
        set { state.withLock { failure = newValue } }
    }

    func start(hearing: @escaping @Sendable (AudioChunk) -> Void, lost: @escaping @Sendable () -> Void) throws -> AVAudioFormat {
        try state.withLock {
            if let failure { throw failure }
            started += 1
            self.hearing = hearing
            self.lost = lost
            losts.append(lost)
        }
        return AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
    }

    func stop() {
        state.withLock {
            stopped += 1
            hearing = nil
            lost = nil
        }
    }

    func play(_ chunk: AudioChunk) {
        state.withLock { hearing }?(chunk)
    }

    func loseIt() {
        state.withLock { lost }?()
    }

    func loseIt(fromStart index: Int) {
        state.withLock { losts[index] }()
    }
}

@Suite("Getting speech ready")
struct PreparedOnceTests {
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int { lock.withLock { value += 1; return value } }
        var count: Int { lock.withLock { value } }
    }

    @Test func itIsWorkedOutOnceForEveryone() async throws {
        let ready = PreparedOnce<String, Int>()
        let made = Counter()
        async let one = ready.value(for: "en") { try await Task.sleep(for: .milliseconds(50)); return made.next() }
        async let two = ready.value(for: "en") { made.next() }
        #expect(try await [one, two] == [1, 1])
        #expect(try await ready.value(for: "en") { made.next() } == 1)
        #expect(made.count == 1)
    }

    @Test func aFailureIsTriedAgain() async throws {
        let ready = PreparedOnce<String, Int>()
        await #expect(throws: DictationRoute.Failure.speechUnavailable) {
            _ = try await ready.value(for: "en") { throw DictationRoute.Failure.speechUnavailable }
        }
        #expect(try await ready.value(for: "en") { 7 } == 7)
    }
}

@Suite("Hearing commands through the microphone", .serialized)
@MainActor
struct DictationRouteTests {
    private struct Bench {
        let route: DictationRoute
        let audio: FakeAudioSource
        let recogniser: FakeRecogniser
    }

    private func bench(patience: Duration = .milliseconds(400)) -> Bench {
        let audio = FakeAudioSource()
        let recogniser = FakeRecogniser()
        let assembler = UtteranceAssembler(
            pause: .milliseconds(200), staleness: .milliseconds(300), patience: patience, settling: .milliseconds(50)
        )
        return Bench(route: DictationRoute(source: audio, recogniser: recogniser, assembler: assembler), audio: audio, recogniser: recogniser)
    }

    private func events(from stream: AsyncStream<VoiceRouteEvent>, until stop: @escaping @Sendable ([VoiceRouteEvent]) -> Bool) async -> [VoiceRouteEvent] {
        let gathering = Task {
            var seen: [VoiceRouteEvent] = []
            for await event in stream {
                seen.append(event)
                if stop(seen) { break }
            }
            return seen
        }
        let giveUp = Task {
            try? await Task.sleep(for: .seconds(2))
            gathering.cancel()
        }
        let seen = await gathering.value
        giveUp.cancel()
        return seen
    }

    private func everyEvent(from stream: AsyncStream<VoiceRouteEvent>, until stop: ([VoiceRouteEvent]) -> Bool) async -> [VoiceRouteEvent] {
        var seen: [VoiceRouteEvent] = []
        for await event in stream {
            seen.append(event)
            if stop(seen) { break }
        }
        return seen
    }

    private nonisolated func commands(in events: [VoiceRouteEvent]) -> [String] {
        events.compactMap { if case .command(let text) = $0 { text } else { nil } }
    }

    @Test(.timeLimit(.minutes(1)))
    func wordsBecomeACommandAfterAPause() async throws {
        let bench = bench(patience: .seconds(3600))
        let stream = try await bench.route.start(vocabulary: [])
        await bench.recogniser.untilStarted()
        #expect(bench.recogniser.wasStarted)
        bench.recogniser.hear("make the button", isFinal: false)
        bench.recogniser.hear("Make the button blue", isFinal: true)
        let seen = await everyEvent(from: stream) { [self] in !commands(in: $0).isEmpty }
        #expect(seen.contains(.hearing("make the button")))
        #expect(seen.contains(.hearing("Make the button blue")))
        #expect(commands(in: seen) == ["Make the button blue"])
        #expect(bench.recogniser.settleCount == 1)
        bench.route.stop()
    }

    @Test func quietAfterSpeechEndsACommandWithWhatTheRecogniserStillHeld() async throws {
        let bench = bench()
        let stream = try await bench.route.start(vocabulary: [])
        bench.recogniser.holdBack("Show me the first screen.")
        for _ in 0..<3 {
            bench.audio.play(amplitude: 0.3)
            try await Task.sleep(for: .milliseconds(40))
        }
        let seen = await events(from: stream) { [self] in !commands(in: $0).isEmpty }
        #expect(commands(in: seen) == ["Show me the first screen."])
        #expect(bench.recogniser.settleCount == 1)
        bench.route.stop()
    }

    @Test func aNoiseWithNoWordsInItIsNotACommand() async throws {
        let bench = bench()
        let stream = try await bench.route.start(vocabulary: [])
        bench.audio.play(amplitude: 1)
        #expect(await eventually { bench.recogniser.settleCount == 1 })
        try await Task.sleep(for: .milliseconds(300))
        bench.route.stop()
        let seen = await events(from: stream) { _ in false }
        #expect(commands(in: seen).isEmpty)
    }

    @Test func twoCommandsWithAPauseBetweenAreTwo() async throws {
        let bench = bench()
        let stream = try await bench.route.start(vocabulary: [])
        #expect(await eventually { bench.recogniser.wasStarted })
        bench.recogniser.hear("zoom out", isFinal: true)
        try await Task.sleep(for: .milliseconds(700))
        bench.recogniser.hear("show me the first screen", isFinal: true)
        let seen = await events(from: stream) { [self] in commands(in: $0).count == 2 }
        #expect(commands(in: seen) == ["zoom out", "show me the first screen"])
        bench.route.stop()
    }

    @Test func theLevelOfTheSoundIsReported() async throws {
        let bench = bench()
        let stream = try await bench.route.start(vocabulary: [])
        bench.audio.play(amplitude: 1)
        bench.audio.play(amplitude: 0)
        let seen = await events(from: stream) { $0.count >= 4 }
        #expect(Array(seen.prefix(4)) == [.level(1), .level(1), .level(0), .level(0)])
        #expect(await eventually { bench.recogniser.chunksHeard == 2 })
        bench.route.stop()
    }

    @Test func theRecogniserIsToldTheWordsOnTheCanvas() async throws {
        let bench = bench()
        _ = try await bench.route.start(vocabulary: ["Login", "Sign in"])
        #expect(await eventually { bench.recogniser.vocabulary == ["Login", "Sign in"] })
        bench.route.stop()
    }

    @Test func aRefusedMicrophoneIsSaidInWords() async throws {
        let bench = bench()
        bench.audio.startError = DictationRoute.Failure.microphoneRefused
        await #expect(throws: DictationRoute.Failure.microphoneRefused) {
            _ = try await bench.route.start(vocabulary: [])
        }
        #expect(DictationRoute.Failure.microphoneRefused.errorDescription?.contains("microphone") == true)
    }

    @Test func theMicrophoneStaysOffWhereSpeechCannotBeRecognised() async throws {
        let bench = bench()
        bench.recogniser.prepareError = DictationRoute.Failure.speechUnavailable
        await #expect(throws: DictationRoute.Failure.speechUnavailable) {
            _ = try await bench.route.start(vocabulary: [])
        }
        #expect(!bench.audio.wasStarted)
    }

    @Test func aRecogniserThatCannotStartLetsGoOfTheMicrophone() async throws {
        let bench = bench()
        bench.recogniser.startError = DictationRoute.Failure.speechUnavailable
        let stream = try await bench.route.start(vocabulary: [])
        let seen = await events(from: stream) { $0.contains { if case .failed = $0 { true } else { false } } }
        #expect(seen.last == .failed(DictationRoute.Failure.speechUnavailable.errorDescription ?? ""))
        #expect(bench.audio.isStopped)
    }

    @Test func aRecogniserThatFailsEndsTheRouteWithItsReason() async throws {
        let bench = bench()
        let stream = try await bench.route.start(vocabulary: [])
        #expect(await eventually { bench.recogniser.wasStarted })
        bench.recogniser.fail(with: DictationRoute.Failure.speechUnavailable)
        let seen = await events(from: stream) { $0.contains { if case .failed = $0 { true } else { false } } }
        #expect(seen.last == .failed(DictationRoute.Failure.speechUnavailable.errorDescription ?? ""))
    }

    @Test func aMicrophoneThatGoesAwayEndsTheRoute() async throws {
        let bench = bench()
        let stream = try await bench.route.start(vocabulary: [])
        bench.audio.cutOut()
        let seen = await events(from: stream) { $0.contains { if case .failed = $0 { true } else { false } } }
        #expect(seen.last == .failed("The microphone stopped. Start voice mode again."))
    }

    @Test func aMicrophoneThatGoesAwayDuringASqueezeSaysToSqueezeAgain() async throws {
        let audio = FakeAudioSource()
        let route = DictationRoute(endsOnPause: false, serving: .pencil, source: audio, recogniser: FakeRecogniser())
        let stream = try await route.start(vocabulary: [])
        audio.cutOut()
        let seen = await events(from: stream) { $0.contains { if case .failed = $0 { true } else { false } } }
        #expect(seen.last == .failed("The microphone stopped. Squeeze to try again."))
    }

    @Test func stoppingLetsGoOfEverything() async throws {
        let bench = bench()
        let stream = try await bench.route.start(vocabulary: [])
        #expect(await eventually { bench.recogniser.wasStarted })
        bench.recogniser.hear("make the", isFinal: false)
        bench.route.stop()
        #expect(bench.audio.isStopped)
        #expect(await eventually { bench.recogniser.isStopped })
        let seen = await events(from: stream) { _ in false }
        #expect(commands(in: seen).isEmpty)
        #expect(!seen.contains { if case .failed = $0 { true } else { false } })
    }

    @Test func hangingUpWhileSpeechIsMadeReadyLeavesTheMicrophoneOff() async throws {
        let bench = bench()
        bench.recogniser.holdsPrepare = true
        let starting = Task { try await bench.route.start(vocabulary: []) }
        try await Task.sleep(for: .milliseconds(40))
        bench.route.stop()
        bench.recogniser.holdsPrepare = false
        await #expect(throws: CancellationError.self) { _ = try await starting.value }
        #expect(!bench.audio.wasStarted)
        #expect(!bench.recogniser.wasStarted)
    }

    @Test func hangingUpWhileTheMicrophoneIsAskedForTurnsItOffAgain() async throws {
        let bench = bench()
        bench.audio.holdsStart = true
        let starting = Task { try await bench.route.start(vocabulary: []) }
        #expect(await eventually { bench.audio.wasStarted })
        bench.route.stop()
        bench.audio.holdsStart = false
        await #expect(throws: CancellationError.self) { _ = try await starting.value }
        #expect(!bench.audio.isRunning)
        #expect(!bench.recogniser.wasStarted)
    }

    @Test func aCallHungUpWhileGettingReadyNeverListens() async throws {
        let bench = bench()
        bench.recogniser.holdsPrepare = true
        let call = VoiceCall(route: bench.route, runner: FakeRunner(), line: PhoneLine())
        let starting = Task { await call.start() }
        #expect(await eventually { call.caption?.text == "Getting ready to listen…" })
        call.end()
        bench.recogniser.holdsPrepare = false
        await starting.value
        #expect(call.phase == .ended)
        #expect(!bench.audio.wasStarted)
        #expect(!bench.audio.isRunning)
    }

    @Test func aPauseDoesNotEndACommandWhenOnlyFinishDoes() {
        var assembler = UtteranceAssembler(endsOnPause: false)
        let t0 = ContinuousClock.now
        assembler.sound(level: 0.5, at: t0)
        assembler.heard("make the header", isFinal: true, at: t0)
        #expect(assembler.next(at: t0 + .seconds(10)) == .wait)
        assembler.finishNow(at: t0 + .seconds(10))
        #expect(assembler.next(at: t0 + .seconds(10)) == .settle)
        assembler.settled(at: t0 + .seconds(10))
        #expect(assembler.next(at: t0 + .milliseconds(10_300)) == .command("make the header"))
    }

    @Test func finishWithNothingHeardSaysSo() {
        var assembler = UtteranceAssembler(endsOnPause: false)
        let t0 = ContinuousClock.now
        assembler.finishNow(at: t0)
        #expect(assembler.next(at: t0) == .settle)
        assembler.settled(at: t0 + .milliseconds(100))
        #expect(assembler.next(at: t0 + .milliseconds(400)) == .nothingHeard)
        #expect(assembler.next(at: t0 + .seconds(3)) == .wait)
        assembler.sound(level: 0.5, at: t0 + .seconds(4))
        assembler.heard("hello", isFinal: false, at: t0 + .seconds(4))
        #expect(assembler.next(at: t0 + .seconds(5)) == .wait)
    }

    @Test func finishTakesWhatWasHeardEvenIfTheRecogniserNeverSettles() {
        var assembler = UtteranceAssembler(endsOnPause: false)
        let t0 = ContinuousClock.now
        assembler.sound(level: 0.5, at: t0)
        assembler.heard("make the header", isFinal: false, at: t0)
        assembler.finishNow(at: t0 + .seconds(1))
        #expect(assembler.next(at: t0 + .seconds(1)) == .settle)
        #expect(assembler.next(at: t0 + .milliseconds(2000)) == .wait)
        #expect(assembler.next(at: t0 + .milliseconds(2500)) == .command("make the header"))
    }

    @Test func finishWhileAlreadySettlingGivesOneCommand() {
        var assembler = UtteranceAssembler()
        let t0 = ContinuousClock.now
        assembler.sound(level: 0.5, at: t0)
        assembler.heard("make the header", isFinal: true, at: t0)
        #expect(assembler.next(at: t0 + .seconds(3)) == .settle)
        assembler.finishNow(at: t0 + .seconds(3))
        #expect(assembler.next(at: t0 + .seconds(3)) == .wait)
        assembler.settled(at: t0 + .seconds(3))
        #expect(assembler.next(at: t0 + .milliseconds(3300)) == .command("make the header"))
        #expect(assembler.next(at: t0 + .seconds(5)) == .wait)
    }

    @Test func soundAfterFinishDoesNotCallItBack() {
        var assembler = UtteranceAssembler(endsOnPause: false)
        let t0 = ContinuousClock.now
        assembler.sound(level: 0.5, at: t0)
        assembler.heard("make the header", isFinal: true, at: t0)
        assembler.finishNow(at: t0 + .seconds(1))
        #expect(assembler.next(at: t0 + .seconds(1)) == .settle)
        assembler.sound(level: 0.5, at: t0 + .milliseconds(1100))
        assembler.settled(at: t0 + .milliseconds(1200))
        #expect(assembler.next(at: t0 + .milliseconds(1500)) == .command("make the header"))
    }

    @Test func aRouteThatEndsOnlyWhenToldSendsOnFinish() async throws {
        let audio = FakeAudioSource()
        let recogniser = FakeRecogniser()
        let route = DictationRoute(endsOnPause: false, source: audio, recogniser: recogniser)
        let events = try await route.start(vocabulary: [])
        #expect(await eventually { recogniser.wasStarted })
        let received = Received()
        let collecting = Task { @MainActor in
            for await event in events {
                if case .level = event { continue }
                received.events.append(event)
            }
        }
        audio.play(amplitude: 0.5)
        recogniser.hear("make the header", isFinal: true)
        try await Task.sleep(for: .milliseconds(2500))
        #expect(!received.events.contains { if case .command = $0 { true } else { false } })
        route.finish()
        #expect(await eventually { received.events.contains(.command("make the header")) })
        route.stop()
        route.finish()
        collecting.cancel()
    }

    private func holdBench() -> Bench {
        let audio = FakeAudioSource()
        let recogniser = FakeRecogniser()
        let assembler = UtteranceAssembler(endsOnPause: false, patience: .milliseconds(100), settling: .milliseconds(50))
        return Bench(route: DictationRoute(source: audio, recogniser: recogniser, assembler: assembler), audio: audio, recogniser: recogniser)
    }

    @Test func aFinishWithNothingHeardSaysSoAtOnce() async throws {
        let bench = holdBench()
        let stream = try await bench.route.start(vocabulary: [])
        let asked = ContinuousClock.now
        bench.route.finish()
        let seen = await events(from: stream) { $0.contains(.nothingHeard) }
        #expect(seen.contains(.nothingHeard))
        #expect(ContinuousClock.now - asked < .seconds(1))
        bench.route.stop()
    }

    @Test func aMicrophoneThatFailsToStartIsLetGoOf() async throws {
        let bench = bench()
        bench.audio.startError = DictationRoute.Failure.microphoneUnavailable
        await #expect(throws: DictationRoute.Failure.microphoneUnavailable) {
            _ = try await bench.route.start(vocabulary: [])
        }
        #expect(bench.audio.isStopped)
    }

    @Test func aRecogniserThatNeverSettlesStillGivesTheCommand() async throws {
        let bench = holdBench()
        bench.recogniser.holdsSettle = true
        let stream = try await bench.route.start(vocabulary: [])
        #expect(await eventually { bench.recogniser.wasStarted })
        bench.audio.play(amplitude: 0.5)
        bench.recogniser.hear("make the header", isFinal: false)
        #expect(await eventually { bench.recogniser.chunksHeard == 1 })
        bench.route.finish()
        let seen = await events(from: stream) { [self] in !commands(in: $0).isEmpty }
        #expect(commands(in: seen) == ["make the header"])
        bench.recogniser.holdsSettle = false
        bench.route.stop()
    }

    @Test func aFinishBeforeTheFirstWordsArriveStillSendsThem() async throws {
        let bench = holdBench()
        let stream = try await bench.route.start(vocabulary: [])
        bench.recogniser.holdBack("make it red")
        bench.route.finish()
        let seen = await events(from: stream) { [self] in !commands(in: $0).isEmpty }
        #expect(commands(in: seen) == ["make it red"])
        bench.route.stop()
    }

    @Test func theRouteHearsOnceTheMicrophoneIsOn() async throws {
        let bench = bench()
        bench.recogniser.holdsStart = true
        let returned = Received()
        let starting = Task {
            let stream = try await bench.route.start(vocabulary: ["Login"])
            returned.events.append(.hearing(""))
            return stream
        }
        #expect(await eventually(within: .seconds(1)) { bench.audio.isRunning })
        bench.audio.play(amplitude: 0.5)
        let hearsAtOnce = await eventually(within: .milliseconds(500)) { !returned.events.isEmpty }
        let recogniserHadStarted = bench.recogniser.wasStarted
        bench.recogniser.holdsStart = false
        _ = try await starting.value
        #expect(hearsAtOnce)
        #expect(!recogniserHadStarted)
        #expect(await eventually { bench.recogniser.chunksHeard == 1 })
        #expect(bench.recogniser.vocabulary == ["Login"])
        bench.route.stop()
    }

    private func slowRecogniserBench() -> Bench {
        let audio = FakeAudioSource()
        let recogniser = FakeRecogniser()
        recogniser.holdsStart = true
        let assembler = UtteranceAssembler(endsOnPause: false, patience: .milliseconds(500), settling: .milliseconds(50))
        return Bench(route: DictationRoute(source: audio, recogniser: recogniser, assembler: assembler), audio: audio, recogniser: recogniser)
    }

    @Test func aFinishBeforeTheRecogniserListensWaitsForIt() async throws {
        let bench = slowRecogniserBench()
        let stream = try await bench.route.start(vocabulary: [])
        bench.audio.play(amplitude: 0.5)
        bench.recogniser.holdBack("make it red")
        bench.route.finish()
        try await Task.sleep(for: .milliseconds(150))
        bench.recogniser.holdsStart = false
        let seen = await events(from: stream) { [self] in !commands(in: $0).isEmpty || $0.contains(.nothingHeard) }
        #expect(commands(in: seen) == ["make it red"])
        bench.route.stop()
    }

    @Test func aFinishTheRecogniserNeverListenedForIsSaid() async throws {
        let bench = slowRecogniserBench()
        let stream = try await bench.route.start(vocabulary: [])
        bench.audio.play(amplitude: 0.5)
        bench.route.finish()
        let seen = await events(from: stream) { $0.contains { if case .failed = $0 { true } else { $0 == .nothingHeard } } }
        #expect(!seen.contains(.nothingHeard))
        #expect(seen.contains(.failed(VoiceCall.tooSoon)))
        #expect(bench.audio.isStopped)
        bench.recogniser.holdsStart = false
    }

    @Test func wordsAfterSettlingDoNotKeepTheCommandOpen() {
        var assembler = UtteranceAssembler(endsOnPause: false)
        let t0 = ContinuousClock.now
        assembler.sound(level: 0.5, at: t0)
        assembler.heard("make it", isFinal: true, at: t0)
        assembler.finishNow(at: t0)
        #expect(assembler.next(at: t0) == .settle)
        assembler.settled(at: t0 + .milliseconds(100))
        var step = UtteranceAssembler.Step.wait
        var moment = 200
        while moment <= 1500, step == .wait {
            assembler.heard("and then some more \(moment)", isFinal: false, at: t0 + .milliseconds(moment))
            step = assembler.next(at: t0 + .milliseconds(moment))
            moment += 100
        }
        #expect(step == .command("make it and then some more 1500"))
    }

    @Test func finishDuringAPauseSettleStillSaysNothingWasHeard() {
        var assembler = UtteranceAssembler(pause: .milliseconds(200), settling: .milliseconds(50))
        let t0 = ContinuousClock.now
        assembler.sound(level: 0.5, at: t0)
        #expect(assembler.next(at: t0 + .milliseconds(300)) == .settle)
        assembler.finishNow(at: t0 + .milliseconds(310))
        #expect(assembler.next(at: t0 + .milliseconds(320)) == .wait)
        assembler.settled(at: t0 + .milliseconds(330))
        #expect(assembler.next(at: t0 + .milliseconds(400)) == .nothingHeard)
    }
}
