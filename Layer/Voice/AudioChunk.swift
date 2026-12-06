import AVFAudio
import Foundation

struct AudioChunk: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
    var time: ContinuousClock.Instant = .now
}

@MainActor
protocol VoiceAudioSource: AnyObject {
    func start() async throws -> AsyncStream<AudioChunk>
    func stop()
    var format: AVAudioFormat { get }
}

struct HeardPhrase: Sendable, Equatable {
    var text: String
    var isFinal: Bool
}

protocol PhraseRecogniser: Sendable {
    func prepare() async throws
    func start(sound: AsyncStream<AudioChunk>, format: AVAudioFormat, vocabulary: [String]) async throws -> AsyncThrowingStream<HeardPhrase, any Error>
    func settle() async -> Bool
    func stop() async
}

enum AudioLevel {
    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        level(of: buffer, frames: 0..<Int(buffer.frameLength))
    }

    static func levels(of buffer: AVAudioPCMBuffer, count: Int) -> [Float] {
        let length = Int(buffer.frameLength)
        guard count > 1, length >= count else { return [level(of: buffer)] }
        return (0..<count).map { level(of: buffer, frames: length * $0 / count..<length * ($0 + 1) / count) }
    }

    private static func level(of buffer: AVAudioPCMBuffer, frames: Range<Int>) -> Float {
        guard let channels = buffer.floatChannelData, !frames.isEmpty else { return 0 }
        let samples = UnsafeBufferPointer(start: channels[0] + frames.lowerBound, count: frames.count)
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        let rms = (sum / Float(samples.count)).squareRoot()
        guard rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        return min(max((decibels + 50) / 40, 0), 1)
    }
}
