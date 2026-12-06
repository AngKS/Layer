import AVFoundation
import os

@MainActor
final class MicrophoneTap: VoiceAudioSource {
    private let microphone: Microphone
    private let askForAccess: @Sendable () async -> Bool
    nonisolated(unsafe) private var listener: Microphone.Listener?
    private var stoppedWhileStarting = false
    private(set) var format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    init(microphone: Microphone = .shared, askForAccess: @escaping @Sendable () async -> Bool = MicrophoneTap.requestAccess) {
        self.microphone = microphone
        self.askForAccess = askForAccess
    }

    deinit {
        if let listener { microphone.stopListening(listener) }
    }

    @Sendable static func requestAccess() async -> Bool {
        if AVAudioApplication.shared.recordPermission == .granted { return true }
        return await AVAudioApplication.requestRecordPermission()
    }

    func start() async throws -> AsyncStream<AudioChunk> {
        stoppedWhileStarting = false
        guard await askForAccess() else { throw DictationRoute.Failure.microphoneRefused }
        guard !stoppedWhileStarting else { throw CancellationError() }
        let (listener, sound, format) = try await microphone.listen()
        guard !stoppedWhileStarting else {
            microphone.stopListening(listener)
            throw CancellationError()
        }
        self.listener = listener
        self.format = format
        return sound
    }

    func stop() {
        stoppedWhileStarting = true
        guard let listener else { return }
        self.listener = nil
        microphone.stopListening(listener)
    }
}

protocol MicrophoneHardware: AnyObject, Sendable {
    func start(hearing: @escaping @Sendable (AudioChunk) -> Void, lost: @escaping @Sendable () -> Void) throws -> AVAudioFormat
    func stop()
}

final class Microphone: @unchecked Sendable {
    typealias Listener = UUID

    static let shared = Microphone(hardware: AudioEngineHardware())

    private let hardware: any MicrophoneHardware
    private let queue = DispatchQueue(label: "Layer.Microphone", qos: .userInitiated)
    private let listeners = OSAllocatedUnfairLock<[Listener: AsyncStream<AudioChunk>.Continuation]>(initialState: [:])
    private var format: AVAudioFormat?
    private var generation = 0

    init(hardware: any MicrophoneHardware) {
        self.hardware = hardware
    }

    func listen() async throws -> (listener: Listener, sound: AsyncStream<AudioChunk>, format: AVAudioFormat) {
        let listener = Listener()
        let (sound, continuation) = AsyncStream<AudioChunk>.makeStream(bufferingPolicy: .bufferingNewest(64))
        listeners.withLock { $0[listener] = continuation }
        do {
            let format: AVAudioFormat = try await withCheckedThrowingContinuation { done in
                queue.async { done.resume(with: Result { try self.turnOn() }) }
            }
            return (listener, sound, format)
        } catch {
            stopListening(listener)
            throw error
        }
    }

    func stopListening(_ listener: Listener) {
        let continuation = listeners.withLock { $0.removeValue(forKey: listener) }
        continuation?.finish()
        queue.async { self.turnOffIfUnheard() }
    }

    var listenerCount: Int { listeners.withLock { $0.count } }

    private func turnOn() throws -> AVAudioFormat {
        if let format { return format }
        guard listenerCount > 0 else { throw CancellationError() }
        generation += 1
        let generation = generation
        let format = try hardware.start(hearing: Self.handOut(to: listeners), lost: { [weak self] in
            guard let self else { return }
            self.queue.async { self.lost(in: generation) }
        })
        VoiceLog.log.info("microphone: on")
        self.format = format
        return format
    }

    private func turnOffIfUnheard() {
        guard format != nil, listenerCount == 0 else { return }
        hardware.stop()
        format = nil
        VoiceLog.log.info("microphone: off")
    }

    private func lost(in generation: Int) {
        guard format != nil, generation == self.generation else { return }
        hardware.stop()
        format = nil
        let all = listeners.withLock { listeners in
            defer { listeners = [:] }
            return listeners
        }
        for continuation in all.values { continuation.finish() }
    }

    nonisolated private static func handOut(
        to listeners: OSAllocatedUnfairLock<[Listener: AsyncStream<AudioChunk>.Continuation]>
    ) -> @Sendable (AudioChunk) -> Void {
        { @Sendable chunk in
            for continuation in listeners.withLock({ Array($0.values) }) {
                continuation.yield(chunk)
            }
        }
    }
}

final class AudioEngineHardware: MicrophoneHardware, @unchecked Sendable {
    private var engine: AVAudioEngine?
    private var watching: [any NSObjectProtocol] = []

    func start(hearing: @escaping @Sendable (AudioChunk) -> Void, lost: @escaping @Sendable () -> Void) throws -> AVAudioFormat {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        do {
            guard session.isInputAvailable, session.availableInputs?.isEmpty == false else {
                throw DictationRoute.Failure.microphoneUnavailable
            }
            let engine = AVAudioEngine()
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw DictationRoute.Failure.microphoneUnavailable }
            try input.__installTap(
                onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format, error: (), block: Self.tapBlock(handingTo: hearing)
            )
            do {
                engine.prepare()
                try engine.start()
            } catch {
                input.removeTap(onBus: 0)
                throw error
            }
            self.engine = engine
            watch(engine, lost: lost)
            return format
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }
    }

    func stop() {
        for watch in watching { NotificationCenter.default.removeObserver(watch) }
        watching = []
        guard let engine else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.engine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated static func tapBlock(handingTo hearing: @escaping @Sendable (AudioChunk) -> Void) -> AVAudioNodeTapBlock {
        { @Sendable buffer, _ in hearing(AudioChunk(buffer: buffer, time: .now)) }
    }

    private static let interruptionBegan: UInt = 1

    private func watch(_ engine: AVAudioEngine, lost: @escaping @Sendable () -> Void) {
        let center = NotificationCenter.default
        watching = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { note in
                let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == Self.interruptionBegan
                guard began else { return }
                VoiceLog.log.info("microphone: interrupted")
                lost()
            },
            center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { _ in
                VoiceLog.log.info("microphone: the audio route changed")
                lost()
            },
        ]
    }
}
