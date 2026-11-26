import Foundation
@_weakLinked import FoundationModels

/// Carries spoken commands out with the design's model. There is one for a call: it keeps
/// the call's session, so that a command can lean on the ones before it ("now make it
/// green"), and the call's handles, so that E2 goes on meaning the same element.
///
/// Each command is put to the model with the canvas as it is. The model answers by
/// calling tools, which change the design; the canvas is looked at again after each, and
/// the whole command is one undo step however many tools it took.
///
/// Where the canvas is told again between steps, as for a hosted model, the toolbox makes
/// a change to one property of one thing only as often as the command asks in words
/// (`VoiceToolbox.guardsRepeats`): seeing its own change on the canvas, a model made it
/// again and again, "space the row out more" up to nine times. And a command stops after
/// five calls in a row that changed nothing, refused or left alone by that guard, so that a
/// model asking for the same refused call over and over can't hold it for good: a take-out
/// was asked for 21 times. What it changed before then stays, as its one undo step. A stop
/// after calls the app refused, or in a command that changed nothing, is told to the person
/// (`stoppedLine`); one after calls only left alone, once the change was made, ends the
/// command as if the model had said it was done.
@MainActor
final class VoiceAgent: VoiceCommandRunner {
    private weak var model: AppModel?
    private let handles = VoiceHandles()
    private let toolbox: VoiceToolbox
    private let testModel: (any LanguageModel)?
    private var session: LanguageModelSession?
    /// Set by a test, to say how the canvas is told between steps whatever the model.
    private let looksAgain: Bool?

    /// Whether a model is told about the canvas again after each step of a command.
    ///
    /// A hosted model is: it may go on to act on what a step made. The on-device model is
    /// told once for the command. It asks for all its tools in one answer and then only
    /// says it is done, and to say so it has to read again whatever it was told had
    /// changed: measured on an iPad, three seconds after every command, against well
    /// under one where the canvas was the same. A step that makes something still hands
    /// back its handle, which is what a further step needs.
    static func looksAgainBetweenSteps(with choice: ModelChoice) -> Bool {
        // Hosted only where the profile runs a hosted model: one is named, and this system
        // can run it. Otherwise the on-device model carries the command out.
        choice.hostedProvider != nil && choice.model != nil && HostedLanguageModel.isSupported
    }

    /// Gets the model ready to be asked: the conversation is made, told the rules, the
    /// tools and the canvas, and the model is given them to read ahead of the first
    /// command. On an iPad that reading was fourteen seconds of the first command's wait.
    enum Correction: Equatable {
        case undoOnly
        case undoThenAsk
    }

    /// Whether a command says the last one was wrong: "No, …", "Not the …", "That's
    /// wrong". `undoOnly` when it says nothing more; `undoThenAsk` when it goes on to say
    /// what was meant.
    ///
    /// "No" and "not" also begin commands of their own: "No border on the button", "Not
    /// bold". Taken for corrections, those undid the command before. So "no" corrects
    /// with a pause after it ("No, the title", "No."), or when the word after it couldn't
    /// follow the "no" of a look ("no make it red", "no the other one"): the fallback
    /// recogniser writes no commas, so "No, make it red" can arrive without one. A full
    /// stop may be a recogniser splitting "No border" into sentences, so after one the
    /// next word decides. "Not" corrects with a pause after it, when it points at what was
    /// done ("Not the check marks", "not that one"), or when it goes on after a comma or a
    /// dash to say what was meant ("not red, blue"). "No thanks" turns something down.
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

    /// What comes between the first word and the next.
    private enum Pause {
        case none
        /// A comma, a dash or an ellipsis.
        case clause
        /// A full stop, or "!" or "?".
        case sentence
    }

    private static func pause(afterFirstWordOf said: String) -> Pause {
        let isInWord: (Character) -> Bool = { $0.isLetter || $0.isNumber }
        guard let start = said.firstIndex(where: isInWord), let end = said[start...].firstIndex(where: { !isInWord($0) }) else { return .none }
        let between = String(said[end...].prefix(while: { !isInWord($0) }).filter { !$0.isWhitespace })
        if between.isEmpty { return .none }
        return between.contains(where: { ",;:-—–…".contains($0) }) || between.contains("..") ? .clause : .sentence
    }

    /// Whether what was said goes on after a comma or a dash: "not red, blue".
    private static func goesOnToSayInstead(_ said: String) -> Bool {
        let marked = said.replacingOccurrences(of: " - ", with: ",").replacingOccurrences(of: "...", with: ",")
        return marked.components(separatedBy: CharacterSet(charactersIn: ",;—–…")).dropFirst().contains { $0.contains(where: \.isLetter) }
    }

    /// Words that, after "no" with no pause, make it a correction: none of them can follow
    /// the "no" of "no border".
    private static let correctsAfterNo: Set<String> = [
        "no", "not", "nope", "i", "you", "the", "a", "an", "that", "this", "it", "other", "wrong", "undo", "revert", "sorry",
        "wait", "oops", "go", "make", "change", "put", "move", "use", "set", "turn", "try", "do", "keep", "leave", "just",
        "only", "actually", "instead", "rather", "bigger", "smaller", "larger", "wider", "narrower", "taller", "shorter",
        "darker", "lighter", "higher", "lower",
    ]

    /// Words that, after "not", point at what was done rather than say a look.
    private static let correctsAfterNot: Set<String> = [
        "the", "that", "this", "it", "one", "those", "these", "there", "here", "what", "like",
    ]

    /// The history mark the last command left, when its step was the last in the history:
    /// it stays on top for as long as the mark hasn't moved, and only then does a
    /// correction undo it. A drag by hand since, or another call's command, moves it.
    private var lastCommandStep: Int?
    /// The screen the last command was for, or else the one screen it changed, with
    /// `lastCommandStep`: a correction for one screen undoes only a change to that screen.
    private var lastCommandScope: TreeScreen.ID?

    /// The screen the command under way is for, when it can change nothing else: a change
    /// asked of one screen. Every look at the canvas while it runs says so. Nil for any
    /// other command, and between commands, a warm-up's look included.
    private var scopedScreen: TreeScreen.ID?

    /// How many commands a session takes before the next starts a fresh one. The model is
    /// sent only the last two anyway (`VoiceProfile`), but the session keeps every word,
    /// tool call and answer, and the pencil's lives as long as the design is open.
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

    /// Called with what the command under way is doing now, such as "Restyling…".
    var onStep: ((String) -> Void)?

    /// Called with each call once its reply is in: the tool, its arguments as the model wrote them, and the reply. For
    /// the live measurements, which print the calls the repeat guard left alone with what they asked.
    var onToolReply: ((_ tool: String, _ arguments: String, _ reply: String) -> Void)?

    /// Whether the model may end the call. The pencil's call has no voice mode to end, so
    /// it isn't handed the tool: given it, a model said "Hanging up." and nothing hung up.
    let canEndCall: Bool

    /// `testModel` stands in for the design's own model, for tests and the simulator.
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

    /// What the person is told of a command stopped after `callsChangingNothingBeforeStopping` calls in a row that
    /// changed nothing, when one of them was refused or the command changed nothing at all.
    static let stoppedLine = "I couldn't get that to work, so I stopped. Try saying it another way."

    /// How many calls in a row may change nothing, refused or left alone, before a command stops. A call that changes
    /// something starts the count again, so a call retried after one refusal still goes.
    static let callsChangingNothingBeforeStopping = 5

    /// What the model is told with a correction whose command's step can't be undone,
    /// because the person has changed the design since. Its undo tool refuses anyway.
    static let notUndoneHint = "(The last change was not undone: something has been changed by hand since, and that must not be undone.)"

    /// What the model is told with a command the pencil pointed at empty canvas for.
    static let canvasHint = "(The person pointed at empty canvas: a description of a screen means a new screen there.)"

    /// What the model is told with a command the pencil pointed at a thing for.
    static func thingHint(_ pointed: String) -> String {
        "(The person is pointing at \(pointed). \"This\", \"it\", \"that\" and a change that names nothing mean what is pointed at, and nothing else.)"
    }

    /// What the model is told with a change asked of one screen, typed or held to speak.
    static func screenEditHint(_ screen: String) -> String {
        "(The person is changing \(screen) and what is on it, and nothing else. \"This\", \"it\" and a change that names nothing mean that screen or what is on it.)"
    }

    /// What the model is told with a correction for one screen when the last command's step
    /// is on top but wasn't a change to that screen. Its undo tool refuses anyway.
    static let notThisScreensHint = "(The last change was not undone: it wasn't made for this screen, and that must not be undone.)"

    func run(_ command: String, about target: VoiceTarget?) async -> VoiceOutcome {
        guard let model, !model.isClosed else { return VoiceOutcome(problem: AppModel.closedProblem) }
        // A change for a screen that has gone since it was asked has nothing it may change.
        if case .screenEdit(let id) = target, model.store.treeScreen(id) == nil {
            return VoiceOutcome(problem: VoiceToolbox.screenGone)
        }
        toolbox.reset()
        // A model told the canvas again sees its own change there, and may make it again.
        toolbox.guardsRepeats = looksAgainNow
        callsChangingNothing = 0
        linesBeforeCall = nil
        stretchHasRefusal = false
        stopped = nil
        // Where the pencil pointed goes with this command and no other: a new screen goes
        // there, and the model is told so.
        var hint: String?
        if case .canvas(let point) = target {
            hint = Self.canvasHint
            toolbox.newScreenAnchor = point
        }
        // A change for one screen can touch nothing else, and is told that screen in full.
        if case .screenEdit(let id) = target {
            toolbox.scope = id
            scopedScreen = id
        }
        if session == nil { commandsInSession = 0 }
        commandsInSession += 1
        let session = session ?? makeSession()
        self.session = session
        session.properties.voiceModel = model.modelChoice
        // The profile follows the design's model from this command on, and so do the toolbox's refusals.
        toolbox.offersStructureTools = VoiceProfile.handsAllTools(model.modelChoice, hasTestModel: testModel != nil)
        lookAtTheCanvas()
        // Pointed at a thing: said outright, as a model left to find "[selected]" in the
        // canvas restyled the avatar for "the phone" and deleted what "it" was before (iPad).
        if case .thing = target, let pointed = session.properties.canvasPicture.selectionInWords {
            hint = Self.thingHint(pointed)
        }
        let picture = session.properties.canvasPicture
        if let handle = picture.scope, let screen = picture.screenInWords(handle) {
            hint = Self.screenEditHint(screen)
        }

        // Everything the command changes is one step to undo, whatever becomes of it. A
        // change for one screen's step is named for what it is.
        let edit = model.store.beginHeldEdit(named: scopedScreen == nil ? nil : DesignStore.screenEditStepName)
        let outcome = await carryOut(command, hint: hint, in: session, on: model)
        model.store.endHeldEdit()
        // A correction may undo the command's step only while that is the last step. What
        // was done by hand meanwhile is a step of its own; if one is the last, "No, …"
        // would undo the person's work in the command's place (V1). That the design
        // changed says nothing either: ink drawn while a command that changed nothing
        // ran was undone as if it were the command's. A correction's own undo isn't a
        // change of the command's to correct again: it is no step of the command's.
        lastCommandStep = model.store.isLastStep(edit) ? model.store.historyMark : nil
        // Squeezed over Login, "make it dark" changed Login alone: "No, lighter" typed in
        // Login's field may correct it.
        lastCommandScope = scopedScreen ?? model.store.onlyScreen(changedBy: edit)
        // Over before anything else looks at the canvas, the warm-up below included.
        scopedScreen = nil
        if commandsInSession >= commandsPerSession {
            // Made ready now, so that the next command doesn't wait on a cold session.
            VoiceLog.log.info("agent: a fresh session after \(self.commandsInSession) commands")
            self.session = nil
            Task { [weak self] in await self?.warmUp() }
        }
        return outcome
    }

    private func carryOut(_ command: String, hint: String?, in session: LanguageModelSession, on model: AppModel) async -> VoiceOutcome {
        toolbox.spokenCommand = command
        var outcome = VoiceOutcome()
        // "Not the check marks": the last change is undone before what was meant is done.
        // Left to the model, it did what was meant and left the mistake.
        var prompt = command
        if let correction = Self.correction(in: command) {
            let isOnTop = lastCommandStep == model.store.historyMark
            // A correction for one screen corrects only a change to that screen: "No, …"
            // typed for Login never takes back a change just spoken to Profile.
            let isThisScreens = scopedScreen == nil || lastCommandScope == scopedScreen
            // Another screen is the reason only while the change is there to be undone.
            let isAnotherScreens = isOnTop && !isThisScreens
            if isOnTop, isThisScreens {
                VoiceLog.log.info("agent: a correction, so the last change is undone first")
                _ = toolbox.undo()
                lastCommandStep = nil
                // For one screen, that is all a correction undoes.
                if scopedScreen != nil { toolbox.correctionUndo = .alreadyDone }
                if correction == .undoOnly {
                    outcome.lines = toolbox.lines
                    return outcome
                }
                prompt = "(The last change has been undone.) " + command
                lookAtTheCanvas()
            } else if correction == .undoOnly {
                // Nothing of the command's to undo. Asked, the model undid the person's own
                // change in its place (review I-2), so it isn't asked.
                VoiceLog.log.info("agent: a correction with nothing of the last command's to undo")
                _ = toolbox.refuseCorrection(notThisScreens: isAnotherScreens)
                outcome.lines = toolbox.lines
                outcome.problem = toolbox.failures.last
                return outcome
            } else {
                prompt = (isAnotherScreens ? Self.notThisScreensHint : Self.notUndoneHint) + " " + command
                // The model's own undo would take back whatever is on top, which may be
                // another screen's change.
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
            // Handles are between the app and the model; the person is told in words.
            outcome.said = toolbox.inWords(response.content.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            // A conversation cut off part way, with a tool asked for and never answered,
            // isn't one to build the next command on. The next starts afresh.
            self.session = nil
            // The pill gets plain words; the log gets what the error really was.
            VoiceLog.log.error("agent: \(String(reflecting: error), privacy: .public)")
            if let stopped {
                // Left alone after its change, the command is done, as if the model had said so.
                if stopped == .goingNowhere { outcome.problem = Self.stoppedLine }
            } else if Task.isCancelled || Self.isCancellation(error) {
                outcome.wasCancelled = true
            } else {
                outcome.problem = Self.problem(from: error)
            }
        }
        outcome.lines = toolbox.lines
        outcome.endsCall = toolbox.endsCall
        // The last thing tried couldn't be done: that is what the person needs to know,
        // whatever the model went on to say.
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
            // Nothing more is done to a design once it has closed.
            mayRun: { @MainActor [weak model] in !Task.isCancelled && model?.isClosed == false }
        )
        let turns = VoiceToolTurns()
        let profile = VoiceProfile(actor: toolbox, hooks: hooks, turns: turns, testModel: testModel, canEndCall: canEndCall)
            // After a step's output and before the model is asked again: a command going nowhere stops here.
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
        // A call's turn comes once the one before it has run, so that one is counted now.
        countLastCall()
        linesBeforeCall = toolbox.lines.count
        failuresBeforeCall = toolbox.failures.count
    }

    private func stepFinished() {
        countLastCall()
        if looksAgainNow { lookAtTheCanvas() }
    }

    /// Whether the model of the command under way is told about the canvas again after each step: a hosted model, or
    /// a test's stand-in, as a hosted model is, unless the test says not.
    private var looksAgainNow: Bool {
        guard let model else { return false }
        return looksAgain ?? (testModel != nil || Self.looksAgainBetweenSteps(with: model.modelChoice))
    }

    // MARK: A command that goes nowhere

    /// Why the last command was stopped before the model said it was done, if it was.
    enum Stop: Equatable {
        /// Calls the app refused, or a command that changed nothing: the person is told `stoppedLine`.
        case goingNowhere
        /// Calls only left alone, as repeats or as there already, after the command made its change: it is done.
        case doneAlready
    }

    /// Why the last command was stopped, or nil if the model finished it. For tests and the live measurements.
    private(set) var stopped: Stop?

    /// How many calls in a row of the command under way changed nothing.
    private var callsChangingNothing = 0
    /// Whether one of those was refused, rather than left alone.
    private var stretchHasRefusal = false
    /// How many lines, and how many refusals, the command had when the call under way began; nil once it is counted.
    private var linesBeforeCall: Int?
    private var failuresBeforeCall = 0

    private struct GoingNowhere: Error {}

    /// Counts the call under way, once it has run: a call that made a line changed something, and starts the count
    /// again; one refused, or left alone as a repeat, changed nothing. Counted when the next call's turn comes, or when
    /// the answer's output is in, whichever is first, so each call of an answer that asks for several is counted once.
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

    /// Stops the command once `callsChangingNothingBeforeStopping` calls in a row have changed nothing, before the model
    /// is asked again: the session's answer ends with an error, which `carryOut` reads as `stopped`.
    private func stopIfGoingNowhere() throws {
        countLastCall()
        guard callsChangingNothing >= Self.callsChangingNothingBeforeStopping else { return }
        let stop: Stop = stretchHasRefusal || toolbox.lines.isEmpty ? .goingNowhere : .doneAlready
        VoiceLog.log.info("agent: stopped after \(self.callsChangingNothing) calls in a row that changed nothing, \(String(describing: stop), privacy: .public)")
        stopped = stop
        throw GoingNowhere()
    }

    /// Takes the canvas as it is now for the model's next look at it.
    private func lookAtTheCanvas() {
        guard let model, let session else { return }
        var picture = CanvasPicture.capture(from: model, handles: handles)
        picture.scope = scopedScreen.map(handles.handle(forScreen:))
        session.properties.canvasPicture = picture
    }

    /// A tool's reply in words.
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

    /// Why a command couldn't be carried out, in words for the pill.
    private static func problem(from error: any Error) -> String {
        if let toolError = error as? LanguageModelSession.ToolCallError { return problem(from: toolError.underlyingError) }
        if let said = (error as? any LocalizedError)?.errorDescription, !said.isEmpty { return said }
        return "That couldn't be carried out. Try saying it another way."
    }
}
