import Foundation
@_weakLinked import FoundationModels

@MainActor
final class VoiceAgent: VoiceCommandRunner {
    private weak var model: AppModel?
    private let handles = VoiceHandles()
    private let toolbox: VoiceToolbox
    private let testModel: (any LanguageModel)?
    private var session: LanguageModelSession?
    private let looksAgain: Bool?

    static func looksAgainBetweenSteps(with choice: ModelChoice) -> Bool {
        choice.hostedProvider != nil && choice.model != nil && HostedLanguageModel.isSupported
    }

    enum Correction: Equatable {
        case undoOnly
        case undoThenAsk
    }

    static func correction(in command: String) -> Correction? {
        let said = command.lowercased()
        let words = said.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard let first = words.first else { return nil }
        let rest = Array(words.dropFirst())
        if ["no", "nope", "nah"].contains(first), rest == ["thanks"] || rest == ["thank", "you"] { return nil }
        let next = rest.first
        let pause = pause(afterFirstWordOf: said)
        let opens = switch first {
        case "nope", "nah", "wrong", "oops": true
        case "no": pause == .clause || next.map(correctsAfterNo.contains) ?? true
        case "not": pause == .clause || next.map(correctsAfterNot.contains) ?? true || goesOnToSayInstead(said)
        default: words.count > 2 && words[0] == "that" && ["s", "is", "was"].contains(words[1]) && words[2] == "wrong"
        }
        guard opens else { return nil }
        let saysNoMore: Set<String> = [
            "no", "nope", "nah", "not", "wrong", "oops", "undo", "revert", "that", "s", "is", "was", "it", "one", "go", "back",
            "sorry", "wait", "the", "please", "change",
        ]
        return words.allSatisfy(saysNoMore.contains) ? .undoOnly : .undoThenAsk
    }

    private enum Pause {
        case none
        case clause
        case sentence
    }

    private static func pause(afterFirstWordOf said: String) -> Pause {
        let isInWord: (Character) -> Bool = { $0.isLetter || $0.isNumber }
        guard let start = said.firstIndex(where: isInWord), let end = said[start...].firstIndex(where: { !isInWord($0) }) else { return .none }
        let between = String(said[end...].prefix(while: { !isInWord($0) }).filter { !$0.isWhitespace })
        if between.isEmpty { return .none }
        return between.contains(where: { ",;:-—–…".contains($0) }) || between.contains("..") ? .clause : .sentence
    }

    private static func goesOnToSayInstead(_ said: String) -> Bool {
        let marked = said.replacingOccurrences(of: " - ", with: ",").replacingOccurrences(of: "...", with: ",")
        return marked.components(separatedBy: CharacterSet(charactersIn: ",;—–…")).dropFirst().contains { $0.contains(where: \.isLetter) }
    }

    private static let correctsAfterNo: Set<String> = [
        "no", "not", "nope", "i", "you", "the", "a", "an", "that", "this", "it", "other", "wrong", "undo", "revert", "sorry",
        "wait", "oops", "go", "make", "change", "put", "move", "use", "set", "turn", "try", "do", "keep", "leave", "just",
        "only", "actually", "instead", "rather", "bigger", "smaller", "larger", "wider", "narrower", "taller", "shorter",
        "darker", "lighter", "higher", "lower",
    ]

    private static let correctsAfterNot: Set<String> = [
        "the", "that", "this", "it", "one", "those", "these", "there", "here", "what", "like",
    ]

    private var lastCommandEdit: DesignStore.Edit?
    private var lastCommandScope: TreeScreen.ID?

    private var scopedScreen: TreeScreen.ID?

    var commandsPerSession = 40
    private var commandsInSession = 0

    func warmUp() async {
        guard session == nil, let model, !model.isClosed else { return }
        let session = makeSession()
        self.session = session
        commandsInSession = 0
        session.properties.voiceModel = model.modelChoice
        lookAtTheCanvas()
        VoiceLog.log.info("agent: warming \(String(describing: model.modelChoice), privacy: .public)")
        session.prewarm()
    }

    var onStep: ((String) -> Void)?

    var onToolReply: ((_ tool: String, _ arguments: String, _ reply: String) -> Void)?

    let canEndCall: Bool

    init(model: AppModel, testModel: (any LanguageModel)? = nil, looksAgainBetweenSteps: Bool? = nil, canEndCall: Bool = true) {
        self.model = model
        self.testModel = testModel
        self.looksAgain = looksAgainBetweenSteps
        self.canEndCall = canEndCall
        toolbox = VoiceToolbox(model: model, handles: handles)
    }

    func run(_ command: String) async -> VoiceOutcome {
        await run(command, about: nil)
    }

    static let stoppedLine = "I couldn't get that to work, so I stopped. Try saying it another way."

    static let callsChangingNothingBeforeStopping = 5

    static let notUndoneHint = "(The last change was not undone: something has been changed by hand since, and that must not be undone.)"

    static let canvasHint = "(The person pointed at empty canvas: a description of a screen means a new screen there.)"

    static func thingHint(_ pointed: String) -> String {
        "(The person is pointing at \(pointed). \"This\", \"it\", \"that\" and a change that names nothing mean what is pointed at, and nothing else.)"
    }

    static func screenEditHint(_ screen: String) -> String {
        "(The person is changing \(screen) and what is on it, and nothing else. \"This\", \"it\" and a change that names nothing mean that screen or what is on it.)"
    }

    static let notThisScreensHint = "(The last change was not undone: it wasn't made for this screen, and that must not be undone.)"

    func run(_ command: String, about target: VoiceTarget?) async -> VoiceOutcome {
        guard let model, !model.isClosed else { return VoiceOutcome(problem: AppModel.closedProblem) }
        if case .screenEdit(let id) = target, model.store.treeScreen(id) == nil {
            return VoiceOutcome(problem: VoiceToolbox.screenGone)
        }
        toolbox.reset()
        toolbox.guardsRepeats = looksAgainNow
        callsChangingNothing = 0
        linesBeforeCall = nil
        stretchHasRefusal = false
        stopped = nil
        var hint: String?
        if case .canvas(let point) = target {
            hint = Self.canvasHint
            toolbox.newScreenAnchor = point
        }
        if case .screenEdit(let id) = target {
            toolbox.scope = id
            scopedScreen = id
        }
        if session == nil { commandsInSession = 0 }
        commandsInSession += 1
        let session = session ?? makeSession()
        self.session = session
        session.properties.voiceModel = model.modelChoice
        toolbox.offersStructureTools = VoiceProfile.handsAllTools(model.modelChoice, hasTestModel: testModel != nil)
        lookAtTheCanvas()
        if case .thing = target, let pointed = session.properties.canvasPicture.selectionInWords {
            hint = Self.thingHint(pointed)
        }
        let picture = session.properties.canvasPicture
        if let handle = picture.scope, let screen = picture.screenInWords(handle) {
            hint = Self.screenEditHint(screen)
        }

        let edit = model.store.beginHeldEdit(named: scopedScreen == nil ? nil : DesignStore.screenEditStepName)
        let outcome = await carryOut(command, hint: hint, in: session, on: model)
        model.store.endHeldEdit()
        // A correction may undo the command's step only while that is the last step. What
        // was done by hand meanwhile is a step of its own; if one is the last, "No, …"
        // would undo the person's work in the command's place (V1). That the design
        // changed says nothing either: ink drawn while a command that changed nothing
        // ran was undone as if it were the command's. A correction's own undo isn't a
        // change of the command's to correct again: it is no step of the command's.
        lastCommandEdit = model.store.isLastStep(edit) ? edit : nil
        // Squeezed over Login, "make it dark" changed Login alone: "No, lighter" typed in
        // Login's field may correct it.
        lastCommandScope = scopedScreen ?? model.store.onlyScreen(changedBy: edit)
        scopedScreen = nil
        if commandsInSession >= commandsPerSession {
            VoiceLog.log.info("agent: a fresh session after \(self.commandsInSession) commands")
            self.session = nil
            Task { [weak self] in await self?.warmUp() }
        }
        return outcome
    }

    private func carryOut(_ command: String, hint: String?, in session: LanguageModelSession, on model: AppModel) async -> VoiceOutcome {
        toolbox.spokenCommand = command
        var outcome = VoiceOutcome()
        var prompt = command
        if let correction = Self.correction(in: command) {
            let isOnTop = lastCommandEdit.map(model.store.isLastStep) ?? false
            // A correction for one screen corrects only a change to that screen: "No, …"
            // typed for Login never takes back a change just spoken to Profile.
            let isThisScreens = scopedScreen == nil || lastCommandScope == scopedScreen
            let isAnotherScreens = isOnTop && !isThisScreens
            if isOnTop, isThisScreens {
                VoiceLog.log.info("agent: a correction, so the last change is undone first")
                _ = toolbox.undo()
                lastCommandEdit = nil
                // For one screen, that is all a correction undoes.
                if scopedScreen != nil { toolbox.correctionUndo = .alreadyDone }
                if correction == .undoOnly {
                    outcome.lines = toolbox.lines
                    return outcome
                }
                prompt = "(The last change has been undone.) " + command
                lookAtTheCanvas()
            } else if correction == .undoOnly {
                VoiceLog.log.info("agent: a correction with nothing of the last command's to undo")
                _ = toolbox.refuseCorrection(notThisScreens: isAnotherScreens)
                outcome.lines = toolbox.lines
                outcome.problem = toolbox.failures.last
                return outcome
            } else {
                prompt = (isAnotherScreens ? Self.notThisScreensHint : Self.notUndoneHint) + " " + command
                if scopedScreen != nil { toolbox.correctionUndo = .refused }
            }
        }
        if let hint {
            prompt = hint + " " + prompt
            VoiceLog.log.info("agent: told \(hint, privacy: .public)")
        }
        VoiceLog.log.info("agent: asking \(String(describing: model.modelChoice), privacy: .public)")
        let began = ContinuousClock.now
        do {
            let response = try await session.respond(to: prompt)
            outcome.said = toolbox.inWords(response.content.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            self.session = nil
            VoiceLog.log.error("agent: \(String(reflecting: error), privacy: .public)")
            if let stopped {
                if stopped == .goingNowhere { outcome.problem = Self.stoppedLine }
            } else if Task.isCancelled || Self.isCancellation(error) {
                outcome.wasCancelled = true
            } else {
                outcome.problem = Self.problem(from: error)
            }
        }
        outcome.lines = toolbox.lines
        outcome.endsCall = toolbox.endsCall
        if outcome.problem == nil, !outcome.wasCancelled, toolbox.lastFailed, let failure = toolbox.failures.last {
            outcome.problem = failure
        }
        VoiceLog.log.info("agent: answered in \((ContinuousClock.now - began).formatted(.units(allowed: [.seconds], fractionalPart: .show(length: 1))), privacy: .public)")
        return outcome
    }

    private func makeSession() -> LanguageModelSession {
        let hooks = VoiceHooks(
            willRun: { [weak self] tool in await self?.stepStarted(with: tool) },
            didRun: { [weak self] in await self?.stepFinished() },
            mayRun: { @MainActor [weak model] in !Task.isCancelled && model?.isClosed == false }
        )
        let turns = VoiceToolTurns()
        let profile = VoiceProfile(actor: toolbox, hooks: hooks, turns: turns, testModel: testModel, canEndCall: canEndCall)
            .onToolOutput { [weak self] call, output in
                self?.onToolReply?(call.toolName, call.arguments.jsonString, Self.text(of: output.segments))
                try self?.stopIfGoingNowhere()
            }
        let session = LanguageModelSession(profile: profile)
        turns.session = session
        return session
    }

    private func stepStarted(with tool: String) {
        VoiceLog.log.info("agent: tool \(tool, privacy: .public)")
        onStep?(VoiceTools.step(for: tool))
        countLastCall()
        linesBeforeCall = toolbox.lines.count
        failuresBeforeCall = toolbox.failures.count
    }

    private func stepFinished() {
        countLastCall()
        if looksAgainNow { lookAtTheCanvas() }
    }

    private var looksAgainNow: Bool {
        guard let model else { return false }
        return looksAgain ?? (testModel != nil || Self.looksAgainBetweenSteps(with: model.modelChoice))
    }

    enum Stop: Equatable {
        case goingNowhere
        case doneAlready
    }

    private(set) var stopped: Stop?

    private var callsChangingNothing = 0
    private var stretchHasRefusal = false
    private var linesBeforeCall: Int?
    private var failuresBeforeCall = 0

    private struct GoingNowhere: Error {}

    private func countLastCall() {
        guard let before = linesBeforeCall else { return }
        linesBeforeCall = nil
        if toolbox.lines.count > before {
            callsChangingNothing = 0
            stretchHasRefusal = false
        } else {
            callsChangingNothing += 1
            if toolbox.failures.count > failuresBeforeCall { stretchHasRefusal = true }
        }
    }

    private func stopIfGoingNowhere() throws {
        countLastCall()
        guard callsChangingNothing >= Self.callsChangingNothingBeforeStopping else { return }
        let stop: Stop = stretchHasRefusal || toolbox.lines.isEmpty ? .goingNowhere : .doneAlready
        VoiceLog.log.info("agent: stopped after \(self.callsChangingNothing) calls in a row that changed nothing, \(String(describing: stop), privacy: .public)")
        stopped = stop
        throw GoingNowhere()
    }

    private func lookAtTheCanvas() {
        guard let model, let session else { return }
        var picture = CanvasPicture.capture(from: model, handles: handles)
        picture.scope = scopedScreen.map(handles.handle(forScreen:))
        session.properties.canvasPicture = picture
    }

    private static func text(of segments: [Transcript.Segment]) -> String {
        segments.compactMap { segment in
            if case .text(let text) = segment { return text.content }
            return nil
        }.joined(separator: "\n")
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError { return true }
        if let toolError = error as? LanguageModelSession.ToolCallError { return isCancellation(toolError.underlyingError) }
        return false
    }

    private static func problem(from error: any Error) -> String {
        if let toolError = error as? LanguageModelSession.ToolCallError { return problem(from: toolError.underlyingError) }
        if let said = (error as? any LocalizedError)?.errorDescription, !said.isEmpty { return said }
        return "That couldn't be carried out. Try saying it another way."
    }
}
