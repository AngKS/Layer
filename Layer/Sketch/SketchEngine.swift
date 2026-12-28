import Foundation
import Observation
import os

@MainActor @Observable
final class SketchEngine {
    static let readLimit: Duration = .seconds(4)
    static let failuresBeforeResting = 2
    static let rest: Duration = .seconds(120)

    private(set) var provider: SketchProvider
    private(set) var readiness: ProviderReadiness
    private(set) var lastAttemptFailed = false
    private(set) var isResting = false
    @ObservationIgnored private let rules = RuleInterpreter()
    @ObservationIgnored private var hasWarmedUp = false
    @ObservationIgnored private var failuresInARow = 0
    @ObservationIgnored private var restingUntil: ContinuousClock.Instant?
    @ObservationIgnored private var check: Task<Void, Never>?
    @ObservationIgnored private var checkNumber = 0
    @ObservationIgnored private static var lastAnswered: [String: ContinuousClock.Instant] = [:]
    @ObservationIgnored private let log = Logger(subsystem: "kahshin.Layer", category: "sketch")

    @ObservationIgnored var readHandwriting: @Sendable ([[CGPoint]]) async -> String? = { await HandwritingRecognizer.recognize($0) }

    init(provider: SketchProvider = .appleIntelligence) {
        self.provider = provider
        readiness = provider.readiness()
    }

    func use(_ newProvider: SketchProvider) {
        guard newProvider.id != provider.id else { return }
        check?.cancel()
        check = nil
        provider = newProvider
        failuresInARow = 0
        restingUntil = nil
        isResting = false
        lastAttemptFailed = false
        hasWarmedUp = false
        prepare()
    }

    var statusLine: String {
        switch readiness {
        case .unavailable(let reason): "\(reason) Using built-in shape rules."
        case .ready where isResting: "\(provider.name) isn't answering. Using built-in shape rules for now."
        case .ready where lastAttemptFailed: "\(provider.name) didn't answer. Using built-in shape rules."
        case .ready: "\(provider.name) decides the close calls"
        }
    }

    private(set) var canBeTurnedOnInSettings = false

    func prepare() {
        readiness = provider.readiness()
        canBeTurnedOnInSettings = provider.id == SketchProvider.appleIntelligence.id && readiness != .ready
            && AppleIntelligenceInterpreter.isTurnedOff
        guard readiness == .ready else { return }
        if provider.id == SketchProvider.appleIntelligence.id, !hasWarmedUp, !Self.isConserving {
            hasWarmedUp = true
            AppleIntelligenceInterpreter.warmUp()
        }
        checkThatProviderAnswers()
    }

    private func checkThatProviderAnswers() {
        if let last = Self.lastAnswered[provider.id], ContinuousClock.now - last < .seconds(300) { return }
        guard check == nil, !isStillResting() else { return }
        checkNumber += 1
        let number = checkNumber
        let checked = provider
        check = Task { [weak self] in
            let interpreter = checked.makeInterpreter(nil)
            let board = "The board has one screen. Screen 1, an iPhone screen, has from top to bottom: a title saying “Welcome”."
            let answer = try? await withTimeout(.seconds(6)) { try await interpreter.suggestTitle(for: board) }
            guard let self else { return }
            if checkNumber == number { check = nil }
            guard !Task.isCancelled else { return }
            if answer == nil { log.error("\(checked.id, privacy: .public) is available but did not answer its check") }
            record(answered: answer != nil, by: checked.id, restsAtOnce: true)
        }
    }

    func read(_ request: SketchRequest) async -> SketchReading {
        await outcome(for: request).reading
    }

    func outcome(for requested: SketchRequest) async -> SketchOutcome {
        if requested.isAsked { return SketchOutcome(reading: await readAsked(requested), confidence: 1, decidedBy: .asked) }
        var withText = requested
        if Self.mightBeHandwriting(requested.observation.form), !SketchAnalyzer.isPlainSquiggle(requested.strokes) {
            withText.recognizedText = await readHandwriting(requested.strokes)
        }
        let request = withText
        let fallback = rules.reading(for: request)
        let escalated = rules.isCloseCall(request)

        func settled(_ reading: SketchReading, by decider: String, runnerUp: SketchReading? = nil) async -> SketchOutcome {
            SketchOutcome(
                reading: reading,
                alternative: escalated ? Self.alternative(to: reading, in: request, runnerUp: runnerUp) : nil,
                logID: await log(request, chosen: reading, escalated: escalated, decidedBy: decider),
                recognizedText: request.recognizedText,
                confidence: request.scoredReadings.first { $0.reading == reading }?.score ?? 0,
                decidedBy: Self.decidedBy(decider, reading: reading, recognizedText: request.recognizedText)
            )
        }

        guard escalated, readiness == .ready, !isStillResting(), !Self.isConserving else {
            return await settled(fallback, by: "rules")
        }

        let asked = provider.id
        let interpreter = provider.makeInterpreter(nil)
        let started = ContinuousClock.now
        do {
            let decision = try await withTimeout(Self.readLimit) { try await interpreter.decide(request) }
            let elapsed = ContinuousClock.now - started
            log.info("\(asked, privacy: .public) read \(SketchPrompt.name(for: decision.chosen), privacy: .public) in \(String(describing: elapsed), privacy: .public)")
            let isPossible = request.candidates.contains(decision.chosen)
            record(answered: isPossible, by: asked)
            guard isPossible else { return await settled(fallback, by: "rules") }
            return await settled(decision.chosen, by: asked, runnerUp: decision.runnerUp)
        } catch {
            log.error("\(asked, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            record(answered: false, by: asked)
            return await settled(fallback, by: "rules")
        }
    }

    nonisolated static func decidedBy(_ decider: String, reading: SketchReading, recognizedText: String?) -> LayerNode.DecidedBy {
        guard decider == "rules" else { return .model }
        if recognizedText != nil, case .element(let kind) = reading, [.title, .body, .text].contains(kind) { return .handwriting }
        return .rules
    }

    nonisolated static func alternative(to reading: SketchReading, in request: SketchRequest, runnerUp: SketchReading?) -> SketchReading? {
        let others = request.candidates.filter { $0 != reading }
        if let runnerUp, others.contains(runnerUp) { return runnerUp }
        return others.first
    }

    nonisolated static func mightBeHandwriting(_ form: SketchObservation.Form) -> Bool {
        switch form {
        case .wave, .scribble: true
        case .enclosure(_, .other): true
        default: false
        }
    }

    private func log(_ request: SketchRequest, chosen: SketchReading, escalated: Bool, decidedBy: String) async -> UUID? {
        guard case .onScreen(_, let existing, let size) = request.placement else { return nil }
        let scored = request.scoredReadings
        let existingKinds: [String] = existing.map(\.kind.rawValue)
        let existingFrames: [[Double]] = existing.map { element -> [Double] in
            let frame = element.frame
            return [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)]
        }
        let strokePoints: [[[Double]]] = request.strokes.map { stroke -> [[Double]] in
            stroke.map { point -> [Double] in [Double(point.x), Double(point.y)] }
        }
        let candidateNames: [String] = scored.map { SketchPrompt.name(for: $0.reading) }
        let scoreValues: [Double] = scored.map(\.score)
        let chosenName = SketchPrompt.name(for: chosen)
        let screenSize = [Double(size.width), Double(size.height)]
        return await SketchReadingLog.shared.record(
            placementKind: "onScreen",
            existingKinds: existingKinds,
            existingFrames: existingFrames,
            screenSize: screenSize,
            strokes: strokePoints,
            candidates: candidateNames,
            scores: scoreValues,
            chosen: chosenName,
            escalated: escalated,
            decidedBy: decidedBy
        )
    }

    private func readAsked(_ request: SketchRequest) async -> SketchReading {
        let options = request.options
        if let prompt = request.prompt, let named = SketchPrompt.reading(namedIn: prompt, among: options) {
            return named
        }
        let shaped = rules.reading(for: request)
        let fallback = options.contains(shaped) ? shaped : options.first ?? .unknown
        guard readiness == .ready, !isStillResting(), !Self.isConserving else { return fallback }

        let asked = provider.id
        let interpreter = provider.makeInterpreter(nil)
        do {
            let reading = try await withTimeout(Self.readLimit) { try await interpreter.read(request) }
            let isPossible = options.contains(reading)
            record(answered: isPossible, by: asked)
            return isPossible ? reading : fallback
        } catch {
            log.error("\(asked, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            record(answered: false, by: asked)
            return fallback
        }
    }

    func fallbackTitle(for content: TreeContent) -> String {
        rules.title(for: content)
    }

    func suggestTitle(for content: TreeContent) async -> String {
        let fallback = rules.title(for: content)
        guard readiness == .ready, !isStillResting(), !Self.isConserving else { return fallback }
        let asked = provider.id
        let interpreter = provider.makeInterpreter(nil)
        let board = SketchPrompt.describe(board: content)
        guard let suggestion = try? await withTimeout(.seconds(5), { try await interpreter.suggestTitle(for: board) }) else {
            record(answered: false, by: asked)
            return fallback
        }
        record(answered: true, by: asked)
        let line = suggestion.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let cleaned = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”'.*#"))
        return Self.isUsableTitle(cleaned) ? cleaned : fallback
    }

    static func isUsableTitle(_ title: String) -> Bool {
        guard !title.isEmpty, title.count <= 48, title.split(separator: " ").count <= 6 else { return false }
        let lowered = title.lowercased()
        let refusals = [
            "sorry", "i can't", "i cannot", "i can’t", "i'm unable", "i’m unable",
            "unable to", "as an ai", "i apologize", "can't help", "can’t help", "not able to"
        ]
        return !refusals.contains { lowered.contains($0) } && !title.hasSuffix("?")
    }

    static var isConserving: Bool {
        let info = ProcessInfo.processInfo
        return info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
    }

    private func record(answered: Bool, by asked: String, restsAtOnce: Bool = false) {
        guard asked == provider.id, !Task.isCancelled else { return }
        lastAttemptFailed = !answered
        if answered {
            failuresInARow = 0
            restingUntil = nil
            isResting = false
            Self.lastAnswered[provider.id] = .now
        } else {
            failuresInARow += 1
            Self.lastAnswered[provider.id] = nil
            if restsAtOnce || failuresInARow >= Self.failuresBeforeResting {
                restingUntil = .now + Self.rest
                isResting = true
            }
        }
    }

    private func isStillResting() -> Bool {
        guard let until = restingUntil else { return false }
        if ContinuousClock.now < until { return true }
        restingUntil = nil
        isResting = false
        failuresInARow = 0
        return false
    }
}

struct SketchOutcome: Sendable, Equatable {
    var reading: SketchReading
    var alternative: SketchReading?
    var logID: UUID?
    var recognizedText: String?
    var confidence: Double = 1
    var decidedBy: LayerNode.DecidedBy = .rules
}

func withTimeout<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await work() }
        group.addTask {
            try await Task.sleep(for: limit)
            throw CancellationError()
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw CancellationError() }
        return first
    }
}
