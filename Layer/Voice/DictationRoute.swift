import AVFAudio
import Foundation

@MainActor
final class DictationRoute: VoiceRoute {
    enum Failure: LocalizedError, Equatable {
        case microphoneRefused
        case microphoneUnavailable
        case speechUnavailable

        var errorDescription: String? {
            switch self {
            case .microphoneRefused:
                "Layer isn't allowed to use the microphone. Allow it in Settings, under Privacy & Security."
            case .microphoneUnavailable:
                "The microphone isn't available right now."
            case .speechUnavailable:
                "Speech recognition isn't available on this device in this language."
            }
        }
    }

    private let source: any VoiceAudioSource
    private let recogniser: any PhraseRecogniser
    private var assembler: UtteranceAssembler
    private var continuation: AsyncStream<VoiceRouteEvent>.Continuation?
    private var tasks: [Task<Void, Never>] = []
    private var lastHearing = ""
    private var isStopped = false
    private var settling: Task<Void, Never>?
    private var settleRound = 0
    private var recogniserStarting: Task<AsyncThrowingStream<HeardPhrase, any Error>?, Never>?
    private var recogniserIsListening = false

    init(
        endsOnPause: Bool = true,
        serving: Serving = .phoneCall,
        source: any VoiceAudioSource = MicrophoneTap(), recogniser: any PhraseRecogniser = AppleSpeechRecogniser(),
        assembler: UtteranceAssembler? = nil
    ) {
        self.serving = serving
        self.source = source
        self.recogniser = recogniser
        self.assembler = assembler ?? UtteranceAssembler(endsOnPause: endsOnPause)
    }

    func prepare() async {
        try? await recogniser.prepare()
    }

    func start(vocabulary: [String]) async throws -> AsyncStream<VoiceRouteEvent> {
        let asked = ContinuousClock.now
        try await recogniser.prepare()
        VoiceLog.log.info("route: speech is ready")
        guard !isStopped else { throw CancellationError() }
        let sound: AsyncStream<AudioChunk>
        do {
            sound = try await source.start()
        } catch {
            source.stop()
            throw error
        }
        guard !isStopped else {
            source.stop()
            throw CancellationError()
        }
        VoiceLog.log.info("""
            route: microphone on after \(Self.milliseconds(since: asked), privacy: .public) ms, \
            \(self.source.format.sampleRate, privacy: .public) Hz, \(self.source.format.channelCount, privacy: .public) channel(s)
            """)
        let (forRecogniser, recogniserInput) = AsyncStream<AudioChunk>.makeStream(bufferingPolicy: .bufferingNewest(128))
        let (events, continuation) = AsyncStream<VoiceRouteEvent>.makeStream(bufferingPolicy: .bufferingNewest(512))
        self.continuation = continuation

        tasks.append(Task.detached { [weak self] in
            for await chunk in sound {
                let levels = AudioLevel.levels(of: chunk.buffer, count: 2)
                for level in levels {
                    continuation.yield(.level(level))
                }
                recogniserInput.yield(chunk)
                let loudest = levels.max() ?? 0, time = chunk.time
                Task { @MainActor [weak self] in self?.sounded(loudest, at: time) }
            }
            recogniserInput.finish()
            await self?.soundEnded()
        })
        let recogniser = recogniser, format = source.format
        let starting = Task { [weak self] () -> AsyncThrowingStream<HeardPhrase, any Error>? in
            let phrases: AsyncThrowingStream<HeardPhrase, any Error>
            do {
                phrases = try await recogniser.start(sound: forRecogniser, format: format, vocabulary: vocabulary)
            } catch {
                recogniserInput.finish()
                await recogniser.stop()
                VoiceLog.log.error("route: the recogniser couldn't start: \(String(reflecting: error), privacy: .public)")
                self?.fail(saying: (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription)
                return nil
            }
            guard let route = self, !route.isStopped else {
                recogniserInput.finish()
                await recogniser.stop()
                return nil
            }
            route.recogniserIsListening = true
            VoiceLog.log.info("route: recogniser listening after \(Self.milliseconds(since: asked), privacy: .public) ms")
            return phrases
        }
        recogniserStarting = starting
        tasks.append(Task { [weak self] in
            guard let phrases = await starting.value else { return }
            do {
                for try await phrase in phrases {
                    self?.heard(phrase)
                }
            } catch {
                VoiceLog.log.error("route: the recogniser stopped: \(String(reflecting: error), privacy: .public)")
                self?.fail(saying: (error as? any LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                self.tick()
            }
        })
        return events
    }

    func stop() {
        guard !isStopped else { return }
        isStopped = true
        source.stop()
        for task in tasks { task.cancel() }
        tasks = []
        recogniserStarting?.cancel()
        recogniserStarting = nil
        settling?.cancel()
        settling = nil
        let recogniser = recogniser
        Task { await recogniser.stop() }
        continuation?.finish()
        continuation = nil
    }

    func finish() {
        guard !isStopped else { return }
        assembler.finishNow(at: .now)
    }

    private func heard(_ phrase: HeardPhrase) {
        guard !isStopped else { return }
        assembler.heard(phrase.text, isFinal: phrase.isFinal, at: .now)
        let hearing = assembler.hearing
        guard hearing != lastHearing else { return }
        lastHearing = hearing
        continuation?.yield(.hearing(hearing))
    }

    private func sounded(_ level: Float, at time: ContinuousClock.Instant) {
        guard !isStopped else { return }
        assembler.sound(level: level, at: time)
    }

    private func tick() {
        guard !isStopped else { return }
        switch assembler.next(at: .now) {
        case .wait:
            break
        case .settle:
            settleRound += 1
            let round = settleRound, recogniser = recogniser, starting = recogniserStarting
            settling?.cancel()
            settling = Task { [weak self] in
                if let starting, await starting.value == nil { return }
                guard await recogniser.settle() else { return }
                self?.recogniserSettled(round)
            }
        case .command(let command):
            lastHearing = ""
            VoiceLog.log.info("route: a command of \(command.count) characters ended")
            continuation?.yield(.command(command))
        case .nothingHeard where !recogniserIsListening:
            VoiceLog.log.info("route: finished before the recogniser was listening")
            fail(saying: VoiceCall.tooSoon)
        case .nothingHeard:
            lastHearing = ""
            VoiceLog.log.info("route: finished with nothing heard")
            continuation?.yield(.nothingHeard)
        }
    }

    private func recogniserSettled(_ round: Int) {
        guard !isStopped, round == settleRound else { return }
        assembler.settled(at: .now)
    }

    private static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let elapsed = (ContinuousClock.now - start).components
        return Int(elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000)
    }

    enum Serving {
        case phoneCall
        case pencil

        var soundStopped: String {
            switch self {
            case .phoneCall: "The microphone stopped. Start voice mode again."
            case .pencil: "The microphone stopped. Squeeze to try again."
            }
        }
    }

    private let serving: Serving

    private func soundEnded() {
        fail(saying: serving.soundStopped)
    }

    private func fail(saying reason: String) {
        guard !isStopped else { return }
        VoiceLog.log.error("route: failed, \(reason, privacy: .public)")
        continuation?.yield(.failed(reason))
        stop()
    }
}

