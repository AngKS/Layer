import Observation
import SwiftUI
import UIKit

@Observable
@MainActor
final class PencilVoice {
    struct Bubble: Equatable {
        var anchor: CGPoint
        var azimuth: Angle?
        var state: State
    }

    enum State: Equatable {
        case gettingReady
        case listening
        case working
        case done
        case problem(String)
    }

    static let holdThreshold: Duration = .milliseconds(350)
    static let silenceTimeout: Duration = .seconds(20)
    static let maximumHold: Duration = .seconds(60)
    static let heldTooLong = "Stopped listening after a minute. Nothing was sent."
    static let tooSoonForAHold = "Didn't catch that. Keep holding until it listens, then speak."
    static let holdLost = "Stopped listening as the field closed. Nothing was sent."

    static let readinessRetry: Duration = .seconds(2)

    private(set) var bubble: Bubble?
    private(set) var call: VoiceCall?
    struct Retarget: Equatable {
        var point: CGPoint
        var id = UUID()
    }

    private(set) var retarget: Retarget?

    var ownsSqueeze: Bool {
        if endIsIgnored { return true }
        if case .listening(_, toggled: true, _) = mode { return true }
        return false
    }

    var isListening: Bool {
        if case .listening = mode { return true }
        return false
    }

    var wordsHeard: String? {
        guard case .listening(_, _, let stale) = mode, let caption = call?.caption,
              caption.id != stale, caption.kind == .hearing else { return nil }
        return caption.text
    }

    var levels: [Float] {
        guard let call, call.isListeningAsAsked else { return [] }
        return call.levels
    }

    @ObservationIgnored var squeezeIsOff: @MainActor () -> Bool = { PencilVoice.systemKeepsSqueeze(UIPencilInteraction.preferredSqueezeAction) }
    @ObservationIgnored var phoneCallIsUp: @MainActor () -> Bool
    @ObservationIgnored var otherWindows: @MainActor () -> [AppModel]
    @ObservationIgnored var readiness: @MainActor () -> ProviderReadiness
    @ObservationIgnored var silenceCheck: Duration = .milliseconds(250)
    @ObservationIgnored var problemTime: Duration = .seconds(6)

    private enum Mode {
        case listening(began: ContinuousClock.Instant, toggled: Bool, stale: UUID?)
        case sent(command: Int)
        case failed(caption: UUID)
        case saying
    }

    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private(set) var makeRoute: @MainActor () -> any VoiceRoute
    @ObservationIgnored private(set) var makeRunner: @MainActor (AppModel) -> any VoiceCommandRunner
    @ObservationIgnored private let clock: () -> ContinuousClock.Instant
    @ObservationIgnored private var mode: Mode?
    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private var pendingListen: Task<Void, Never>?
    @ObservationIgnored private var askedToListen = false
    @ObservationIgnored private var designHasClosed = false
    @ObservationIgnored private var squeezeWentOff = false
    @ObservationIgnored private var fieldStartedTheCall = false
    @ObservationIgnored private var endIsIgnored = false
    @ObservationIgnored private var listenIsAHold = false
    @ObservationIgnored private var fieldCommands: Set<Int> = []
    @ObservationIgnored private var submitsWaiting = 0
    @ObservationIgnored private var silenceTimer: Task<Void, Never>?
    @ObservationIgnored private var holdTimer: Task<Void, Never>?
    @ObservationIgnored private var lastHeard: (at: ContinuousClock.Instant, caption: UUID?)?
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var lastReadinessCheck: ContinuousClock.Instant?
    @ObservationIgnored nonisolated(unsafe) private var preferencesObserver: (any NSObjectProtocol)?

    init(
        model: AppModel,
        makeRoute: @escaping @MainActor () -> any VoiceRoute = PencilVoice.standardRoute,
        makeRunner: @escaping @MainActor (AppModel) -> any VoiceCommandRunner = PencilVoice.standardRunner(for:),
        clock: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.model = model
        self.makeRoute = makeRoute
        self.makeRunner = makeRunner
        self.clock = clock
        readiness = { [weak model] in model?.modelChoice.sketchProvider.readiness() ?? .ready }
        otherWindows = { [weak model] in OpenDesigns.shared.all.filter { $0 !== model } }
        phoneCallIsUp = { [weak model] in (model?.phoneLine ?? .shared).call != nil }
        preferencesObserver = NotificationCenter.default.addObserver(forName: ModelPreferences.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lastReadinessCheck = nil }
        }
    }

    static func standardRoute() -> any VoiceRoute {
        DictationRoute(endsOnPause: false, serving: .pencil)
    }

    static func standardRunner(for model: AppModel) -> any VoiceCommandRunner {
        VoiceAgent(model: model, canEndCall: false)
    }

    static func systemKeepsSqueeze(_ action: UIPencilPreferredAction) -> Bool {
        action == .ignore || action == .runSystemShortcut
    }

    #if DEBUG
    func script(route makeRoute: @escaping @MainActor () -> any VoiceRoute, runner makeRunner: @escaping @MainActor (AppModel) -> any VoiceCommandRunner) {
        self.makeRoute = makeRoute
        self.makeRunner = makeRunner
    }
    #endif

    deinit {
        if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver) }
    }

    func hovered() {
        guard let model, model.tool != .draw, model.squeezesToTalk else { return }
        if call != nil {
            fieldStartedTheCall = false
            return
        }
        guard !squeezeIsOff() else { return }
        startCallIfReady(throttled: true)
    }

    func prepare() {
        startCallIfReady(throttled: false, byField: true)
    }

    func selectionChanged() {
        endIfIdle()
    }

    private func startCallIfReady(throttled: Bool, byField: Bool = false) {
        guard call == nil, let model, model.voice == nil, !phoneCallIsUp() else { return }
        if throttled, let lastReadinessCheck, clock() - lastReadinessCheck < Self.readinessRetry { return }
        guard case .ready = readiness() else {
            lastReadinessCheck = clock()
            return
        }
        lastReadinessCheck = nil
        startCall(byField: byField)
    }

    func squeezeBegan(at viewPoint: CGPoint?, azimuth: Angle?) {
        guard model?.squeezesToTalk != false else {
            VoiceLog.log.info("pencil: squeeze ignored (squeeze to talk off)")
            return
        }
        if case .listening(_, toggled: true, _) = mode {
            endIsIgnored = true
            send()
            return
        }
        if case .listening(_, toggled: false, _) = mode { return }
        guard let model, let viewPoint, !squeezeIsOff(), model.tool != .draw, !isOverChrome(viewPoint, in: model) else {
            VoiceLog.log.info("pencil: squeeze ignored (in range \(viewPoint != nil, privacy: .public), squeeze off \(self.squeezeIsOff(), privacy: .public), draw \(self.model?.tool == .draw, privacy: .public), over chrome \(viewPoint.flatMap { p in self.model.map { self.isOverChrome(p, in: $0) } } ?? false, privacy: .public))")
            return
        }
        if model.voice == nil, phoneCallIsUp() { return }
        beginListening(about: target(at: viewPoint, in: model), at: viewPoint, azimuth: azimuth, byHold: false)
    }

    func holdBegan(about screen: TreeScreen.ID, at anchor: CGPoint) {
        if case .listening = mode { return }
        guard let model else { return }
        if model.voice == nil, phoneCallIsUp() { return }
        beginListening(about: .screenEdit(screen), at: anchor, azimuth: nil, byHold: true)
    }

    func holdEnded() {
        guard listenIsAHold, case .listening(_, toggled: false, _) = mode else { return }
        send()
    }

    func holdLost() {
        guard holdIsListening else { return }
        VoiceLog.log.info("pencil: the field went away mid-hold, so nothing is sent")
        stopHearing()
        holdTimer?.cancel()
        bubble?.state = .problem(Self.holdLost)
        say()
    }

    func submit(_ text: String, about target: VoiceTarget) async -> Int? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !designHasClosed,
              let call = startCall(byField: true) else { return nil }
        submitsWaiting += 1
        defer { submitsWaiting -= 1 }
        await starting?.value
        guard self.call === call, !designHasClosed, let number = call.submit(text, about: target) else { return nil }
        fieldCommands.insert(number)
        return number
    }

    private func beginListening(about target: VoiceTarget, at anchor: CGPoint, azimuth: Angle?, byHold: Bool) {
        guard let model else { return }
        endIsIgnored = false
        if !byHold { fieldStartedTheCall = false }
        select(target, in: model)
        guard model.voice == nil else {
            retarget = Retarget(point: anchor)
            return
        }
        if case .unavailable(let reason) = readiness() {
            open(at: anchor, azimuth: azimuth, .problem(reason))
            say()
            return
        }
        for other in otherWindows() { other.stopPencilListening() }
        guard let call = startCall(byField: byHold) else { return }
        open(at: anchor, azimuth: azimuth, .gettingReady)
        mode = .listening(began: clock(), toggled: false, stale: call.caption?.id)
        listenIsAHold = byHold
        listen(for: target, on: call)
        startHoldTimer()
    }

    private var screenIsSelected: Bool {
        if case .screen = model?.selection { return true }
        return false
    }

    private var holdIsListening: Bool {
        guard listenIsAHold, case .listening = mode else { return false }
        return true
    }

    func squeezeEnded() {
        if endIsIgnored {
            endIsIgnored = false
            return
        }
        if holdIsListening { return }
        guard case .listening(let began, toggled: false, let stale) = mode else { return }
        if clock() - began < Self.holdThreshold {
            mode = .listening(began: began, toggled: true, stale: stale)
            startSilenceTimer()
        } else {
            send()
        }
    }

    func drawTurnedOn() {
        letGoOfSqueeze()
    }

    func squeezeToTalkTurnedOff() {
        if holdIsListening { return }
        letGoOfSqueeze()
        squeezeWentOff = true
        endIfIdle()
    }

    private func letGoOfSqueeze() {
        endIsIgnored = false
        if case .listening = mode {
            stopHearing()
            close()
        }
    }

    func squeezeFailed() {
        if endIsIgnored {
            endIsIgnored = false
            return
        }
        if holdIsListening { return }
        guard case .listening(_, toggled: false, _) = mode else { return }
        stopHearing()
        close()
    }

    func tapBubble() {
        stopHearing()
        close()
    }

    func stopListening() {
        stopHearing()
        close()
    }

    func designClosed() {
        designHasClosed = true
        stopListening()
        call?.stopAllListening()
        endIfIdle()
    }

    private func endIfIdle() {
        let fieldIsDone = fieldStartedTheCall && !screenIsSelected
        guard designHasClosed || squeezeWentOff || fieldIsDone, let call, !call.isHearing, call.queuedCount == 0, call.phase != .working else { return }
        if !designHasClosed, isUsedByTheField(call) { return }
        call.end()
    }

    private func isUsedByTheField(_ call: VoiceCall) -> Bool {
        fieldCommands = fieldCommands.filter { call.progress(of: $0) != .over }
        return submitsWaiting > 0 || !fieldCommands.isEmpty
    }

    @discardableResult
    private func startCall(byField: Bool = false) -> VoiceCall? {
        squeezeWentOff = false
        if let call { return call }
        guard let model else { return nil }
        fieldStartedTheCall = byField
        let runner = makeRunner(model)
        let call = VoiceCall(listening: .onRequest(makeRoute: makeRoute), runner: runner, vocabulary: { [weak model] in model?.voiceVocabulary ?? [] })
        call.gate = model.voiceCommands
        (runner as? VoiceAgent)?.onStep = { [weak call] step in call?.showStep(step) }
        call.onCommandStarts = { [weak self] target in self?.commandStarts(target) }
        call.onEnd = { [weak self, weak call] in
            guard let self, self.call === call else { return }
            self.call = nil
            self.starting = nil
            self.fieldCommands = []
            self.fieldStartedTheCall = false
            if case .saying = self.mode {} else { self.close() }
        }
        self.call = call
        watch(call)
        starting = Task { await call.start() }
        return call
    }

    private func listen(for target: VoiceTarget, on call: VoiceCall) {
        pendingListen?.cancel()
        askedToListen = false
        let starting = starting
        pendingListen = Task { [weak self] in
            await starting?.value
            guard let self, !Task.isCancelled, self.call === call else { return }
            self.pendingListen = nil
            self.askedToListen = true
            await call.listen(for: target)
        }
    }

    private func send() {
        silenceTimer?.cancel()
        holdTimer?.cancel()
        guard let call else { return }
        if let pendingListen {
            pendingListen.cancel()
            self.pendingListen = nil
            bubble?.state = .problem(said(VoiceCall.tooSoon))
            say()
            return
        }
        if askedToListen, !call.hasOpenListen, case .listening = mode {
            refresh()
            return
        }
        guard let number = call.send() else {
            close()
            return
        }
        if listenIsAHold { fieldCommands.insert(number) }
        mode = .sent(command: number)
        bubble?.state = .working
        refresh()
    }

    private func stopHearing() {
        pendingListen?.cancel()
        pendingListen = nil
        call?.cancelListening()
    }

    private func startHoldTimer() {
        holdTimer?.cancel()
        let interval = silenceCheck
        holdTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled, case .listening(let began, _, _) = self.mode else { return }
                if self.clock() - began >= Self.maximumHold {
                    VoiceLog.log.info("pencil: a listen went on too long, so it stops")
                    self.stopHearing()
                    self.bubble?.state = .problem(Self.heldTooLong)
                    self.say()
                    return
                }
            }
        }
    }

    private func startSilenceTimer() {
        lastHeard = (clock(), call?.caption?.id)
        silenceTimer?.cancel()
        let interval = silenceCheck
        silenceTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled, let lastHeard = self.lastHeard else { return }
                if self.clock() - lastHeard.at >= Self.silenceTimeout {
                    VoiceLog.log.info("pencil: nothing said, so the toggle closes")
                    self.stopHearing()
                    self.close()
                    return
                }
            }
        }
    }

    private func isOverChrome(_ viewPoint: CGPoint, in model: AppModel) -> Bool {
        model.isOverChrome(viewPoint)
    }

    private func target(at viewPoint: CGPoint, in model: AppModel) -> VoiceTarget {
        let whole = model.selection.flatMap { $0.isSeveral || model.selectedNode?.node.isContainer == true ? $0 : nil }
        let top = model.hoverTarget(at: viewPoint)
        if let whole, let top, Self.isPart(top, of: whole, in: model.store) {
            return .thing(whole)
        }
        let hit = Self.isDrawing(top, in: model.store) ? model.hoverTarget(at: viewPoint, skippingDrawings: true) : top
        guard let hit else {
            return .canvas(model.viewport.canvasPoint(for: viewPoint))
        }
        if let whole, Self.isPart(hit, of: whole, in: model.store) {
            return .thing(whole)
        }
        return .thing(hit)
    }

    private static func isDrawing(_ thing: CanvasSelection?, in store: DesignStore) -> Bool {
        guard case .element(let ref)? = thing else { return false }
        return store.node(ref.node)?.kind == .drawing
    }

    private static func isPart(_ hit: CanvasSelection, of selection: CanvasSelection, in store: DesignStore) -> Bool {
        if selection.contains(hit) { return true }
        guard case .element(let ref) = hit else { return false }
        let holders = Set(store.index.ancestors(of: ref.node))
        return selection.things.contains { thing in
            switch thing {
            case .element(let selected): holders.contains(selected.node)
            case .screen(let id): ref.host == .screen(id)
            case .several: false
            }
        }
    }

    private func select(_ target: VoiceTarget, in model: AppModel) {
        switch target {
        case .thing(let thing): model.selection = thing
        case .canvas: model.selection = nil
        case .screenEdit(let id): model.selection = .screen(id)
        }
    }

    private func commandStarts(_ target: VoiceTarget?) {
        guard let model else { return }
        switch target {
        case .thing(let thing)?: model.selection = thing
        case .canvas?: model.selection = nil
        case .screenEdit?, nil: break
        }
    }

    private func said(_ text: String) -> String {
        listenIsAHold && text == VoiceCall.tooSoon ? Self.tooSoonForAHold : text
    }

    private func open(at anchor: CGPoint, azimuth: Angle?, _ state: State) {
        closing?.cancel()
        silenceTimer?.cancel()
        holdTimer?.cancel()
        bubble = Bubble(anchor: anchor, azimuth: azimuth, state: state)
    }

    private func say() {
        mode = .saying
        closing?.cancel()
        let time = problemTime
        closing = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    private func close() {
        mode = nil
        bubble = nil
        lastHeard = nil
        closing?.cancel()
        silenceTimer?.cancel()
        holdTimer?.cancel()
    }

    private func watch(_ call: VoiceCall) {
        withObservationTracking {
            _ = call.caption
            _ = call.isHearing
            _ = call.isListeningAsAsked
            _ = call.hasOpenListen
            _ = call.queuedCount
            _ = call.phase
            _ = call.settling
            _ = call.working
            _ = call.commandLines
        } onChange: { [weak self, weak call] in
            Task { @MainActor [weak self, weak call] in
                guard let self, let call, self.call === call else { return }
                self.refresh()
                self.endIfIdle()
                self.watch(call)
            }
        }
    }

    private func refresh() {
        guard let call, let mode, bubble != nil else { return }
        switch mode {
        case .listening(_, let toggled, let stale):
            let caption = call.caption?.id == stale ? nil : call.caption
            if let caption, caption.kind == .hearing, toggled, caption.id != lastHeard?.caption {
                lastHeard = (clock(), caption.id)
            }
            if askedToListen, !call.hasOpenListen {
                silenceTimer?.cancel()
                holdTimer?.cancel()
                if let caption, caption.kind == .problem, caption.command == nil {
                    self.mode = .failed(caption: caption.id)
                    bubble?.state = .problem(caption.text)
                } else {
                    close()
                }
                return
            }
            bubble?.state = call.isListeningAsAsked ? .listening : .gettingReady
        case .sent(let number):
            if let caption = call.caption, caption.command == number {
                switch caption.kind {
                case .hearing, .working: bubble?.state = .working
                case .done: bubble?.state = .done
                case .said, .problem: bubble?.state = .problem(said(caption.text))
                }
            } else if call.isUnderWay(number) {
                bubble?.state = .working
            } else {
                close()
            }
        case .failed(let id):
            if call.caption?.id != id { close() }
        case .saying:
            break
        }
    }
}
