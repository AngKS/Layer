import Foundation
@testable import Layer
import os
import SwiftUI
import Testing
import UIKit

@MainActor
private final class SlowWarmingRunner: VoiceCommandRunner {
    var holdsWarmUp = true
    private(set) var commands: [String] = []

    func warmUp() async {
        while holdsWarmUp { try? await Task.sleep(for: .milliseconds(5)) }
    }

    func run(_ command: String) async -> VoiceOutcome {
        commands.append(command)
        return VoiceOutcome(lines: ["Done"])
    }
}

@MainActor
private final class Bench {
    let app: AppModel
    let screen: TreeScreen.ID
    let runner = FakeRunner()
    var routes: [FakeRoute] = []
    var now = ContinuousClock.now
    var routesHoldStart = false
    var pencil: PencilVoice!

    static let overTitle = CGPoint(x: 4100, y: 4055)
    static let overButton = CGPoint(x: 4100, y: 4265)
    static let overScreen = CGPoint(x: 4200, y: 4400)
    static let overCanvas = CGPoint(x: 3000, y: 3000)

    init(readiness: ProviderReadiness = .ready, runner custom: (any VoiceCommandRunner)? = nil) {
        (app, screen) = VoiceFixture.login()
        app.tool = .select
        let runner = custom ?? self.runner
        pencil = PencilVoice(
            model: app,
            makeRoute: { [unowned self] in
                let route = FakeRoute()
                route.holdsStart = routesHoldStart
                routes.append(route)
                return route
            },
            makeRunner: { _ in runner },
            clock: { [unowned self] in now }
        )
        pencil.squeezeIsOff = { false }
        pencil.phoneCallIsUp = { false }
        pencil.otherWindows = { [] }
        pencil.readiness = { readiness }
        pencil.silenceCheck = .milliseconds(5)
        app.pencilVoice = pencil
    }

    func element(_ index: Int) -> CanvasSelection {
        let id = app.store.screenLeaves(screen)[index].id
        return .element(.init(host: .screen(screen), node: id))
    }

    var title: CanvasSelection { element(0) }
    var button: CanvasSelection { element(1) }
    var state: PencilVoice.State? { pencil.bubble?.state }

    func toggle(at point: CGPoint = Bench.overButton) async -> Bool {
        pencil.squeezeBegan(at: point, azimuth: .radians(0.1))
        now += .milliseconds(200)
        pencil.squeezeEnded()
        return await eventually { self.state == .listening }
    }

    func hold(at point: CGPoint = Bench.overButton) async -> Bool {
        pencil.squeezeBegan(at: point, azimuth: .radians(0.1))
        guard await eventually({ self.state == .listening }) else { return false }
        now += .seconds(1)
        pencil.squeezeEnded()
        return true
    }

    func hear(_ words: String, on route: Int = 0) async -> Bool {
        routes[route].send(.hearing(words))
        return await eventually { self.shows(words) }
    }

    func shows(_ words: String) -> Bool {
        pencil.call?.caption?.kind == .hearing && pencil.call?.caption?.text == words
    }

    func end() {
        pencil.call?.end()
        app.endVoiceCall()
    }
}

@Suite("Push-to-talk with Apple Pencil Pro", .serialized)
@MainActor
struct PencilVoiceTests {
    @Test(.timeLimit(.minutes(1)))
    func aQuickSqueezeTogglesAndTheNextSends() async {
        let bench = Bench()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: .radians(0.1))
        #expect(bench.pencil.bubble == PencilVoice.Bubble(anchor: Bench.overButton, azimuth: .radians(0.1), state: .gettingReady))
        bench.now += .milliseconds(200)
        bench.pencil.squeezeEnded()
        #expect(await observed { bench.state == .listening })
        #expect(bench.routes.count == 1 && bench.routes[0].finishCount == 0)
        bench.routes[0].send(.hearing("make it blue"))
        #expect(await observed { bench.shows("make it blue") })

        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: .radians(0.1))
        #expect(bench.routes[0].finishCount == 1)
        #expect(bench.state == .working)
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        #expect(bench.routes.count == 1 && bench.routes[0].finishCount == 1)

        bench.pencil.call?.captionTimes = (.milliseconds(100), .milliseconds(100))
        bench.routes[0].send(.command("make it blue"))
        #expect(await observed { bench.state == .done })
        #expect(bench.runner.commands == ["make it blue"])
        #expect(await observed { bench.pencil.bubble == nil })
        bench.end()
    }

    @Test func aHeldSqueezeSendsOnRelease() async {
        let bench = Bench()
        #expect(await bench.hold())
        #expect(bench.routes.count == 1 && bench.routes[0].finishCount == 1)
        #expect(bench.state == .working)
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        bench.end()
    }

    @Test func theSecondSqueezeSendsWithoutAHoverPose() async {
        let bench = Bench()
        #expect(await bench.toggle())
        #expect(await bench.hear("make it blue"))
        bench.pencil.squeezeBegan(at: nil, azimuth: nil)
        #expect(bench.routes[0].finishCount == 1)
        bench.pencil.squeezeEnded()
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        bench.end()
    }

    @Test func aSqueezeOutOfRangeStartsNothing() async {
        let bench = Bench()
        bench.pencil.squeezeBegan(at: nil, azimuth: nil)
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty && bench.app.selection == nil)
        bench.end()
    }

    @Test func aSqueezeOverChromeOrInDrawStartsNothing() async {
        let bench = Bench()
        bench.app.chromeFrames["format"] = CGRect(x: 4050, y: 4200, width: 200, height: 200)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeEnded()
        bench.app.topBarBottom = 60
        bench.pencil.squeezeBegan(at: CGPoint(x: 300, y: 30), azimuth: nil)
        bench.pencil.squeezeEnded()
        bench.app.chromeFrames = [:]
        bench.app.tool = .draw
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeEnded()
        bench.app.tool = .select
        bench.pencil.squeezeIsOff = { true }
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty && bench.app.selection == nil)
        bench.end()
    }

    @Test func aSqueezeDuringACallOnlyRetargets() async {
        let bench = Bench()
        await bench.app.startVoiceCall(route: FakeRoute(), runner: FakeRunner())
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.app.selection == bench.button)
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty)
        #expect(bench.pencil.retarget?.point == Bench.overButton)
        bench.end()
    }

    @Test func aSqueezeOverAnElementSelectsIt() async {
        let bench = Bench()
        bench.runner.holds = true
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.app.selection == bench.button)
        #expect(await eventually { bench.state == .listening })
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        bench.app.selection = bench.title
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(bench.app.selection == bench.button)
        bench.runner.holds = false
        bench.end()
    }

    @Test func aSqueezeOverADrawingTargetsWhatIsBeneath() async {
        let bench = Bench()
        var ink = LayerNode.standard(.drawing)
        ink.frame = CGRect(x: 4050, y: 4200, width: 150, height: 100)
        ink.isLocked = true
        let drawing = NodeRef(host: .canvas, node: bench.app.store.addCanvasNode(ink, scale: 1))
        #expect(bench.app.hoverTarget(at: Bench.overButton) == .element(drawing))
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.app.selection == bench.button)
        bench.end()
    }

    @Test func aSqueezeOnPartOfASelectionKeepsTheWholeSelection() async {
        let bench = Bench()
        let both = CanvasSelection([bench.title, bench.button])
        bench.app.selection = both
        #expect(await bench.hold())
        #expect(bench.app.selection == both)
        bench.app.selection = nil
        bench.routes[0].send(.command("make them blue"))
        #expect(await eventually { bench.runner.commands == ["make them blue"] })
        #expect(bench.app.selection == both)
        bench.end()
    }

    @Test func aSqueezeOnAMemberOfASelectedGroupKeepsTheGroup() async throws {
        let bench = Bench()
        let (title, button) = (bench.title, bench.button)
        let both = try #require(CanvasSelection([title, button]))
        let g = try #require(bench.app.store.group(both))
        bench.app.selection = .element(g)

        #expect(await bench.hold())
        #expect(bench.app.selection == .element(g), "the group stays selected, not the button")

        let picture = CanvasPicture.capture(from: bench.app, handles: VoiceHandles())
        let selected = picture.screens.flatMap(\.elements).filter(\.isSelected)
        #expect(selected.map(\.kind) == ["group"])
        #expect(Set(selected.flatMap(\.children).map(\.kind)) == ["title", "button"])
        #expect(!selected.flatMap(\.children).map(\.isSelected).contains(true))
        bench.end()
    }

    @Test func aSqueezeOverCanvasPlacesTheNewScreenThere() async throws {
        let bench = Bench()
        bench.app.selection = bench.button
        bench.runner.holds = true
        #expect(await bench.hold(at: Bench.overCanvas))
        #expect(bench.app.selection == nil)
        bench.routes[0].send(.command("a settings screen"))
        #expect(await eventually { bench.runner.commands == ["a settings screen"] })
        let anchor = Bench.overCanvas
        #expect(bench.runner.targets == [.canvas(anchor)])

        let device = bench.app.store.canvas.sketchDevice
        #expect(DesignActions.placementForNewScreen(device, in: bench.app, near: anchor).origin == anchor)
        bench.app.generateScreen(from: "a settings screen", near: anchor)
        let made = try #require(bench.app.store.tree.screens.last)
        #expect(made.origin == anchor)
        bench.app.stopGenerating()
        await bench.app.waitForGeneration()

        bench.runner.holds = false
        bench.end()
    }

    @Test func aNewScreenAtAPointMovesRightPastAScreenThere() throws {
        let (app, screen) = VoiceFixture.login()
        let login = try #require(app.store.treeScreen(screen))
        let frame = login.canvasFrame(on: app.store.tree.device(of: login))
        let placement = DesignActions.placementForNewScreen(.iPhone, in: app, near: CGPoint(x: 3900, y: 4100))
        #expect(placement.origin == CGPoint(x: (frame.maxX + 60).rounded(), y: 4100))
        let usual = DesignActions.placementForNewScreen(.iPhone, in: app)
        #expect(usual.origin == CGPoint(x: (frame.maxX + 60).rounded(), y: login.origin.y))
    }

    @Test func aToggleLeftSilentCloses() async {
        let bench = Bench()
        #expect(await bench.toggle())
        bench.now += .seconds(19)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .listening && !bench.routes[0].isStopped)
        bench.routes[0].send(.hearing("make the"))
        #expect(await eventually { bench.pencil.call?.caption?.kind == .hearing })
        try? await Task.sleep(for: .milliseconds(50))
        bench.now += .seconds(19)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .listening && !bench.routes[0].isStopped)
        bench.now += .seconds(2)
        #expect(await eventually { bench.routes[0].isStopped && bench.pencil.bubble == nil })
        #expect(bench.runner.commands.isEmpty)
        bench.end()
    }

    @Test func anUnavailableModelSaysSoInTheBubble() async {
        let bench = Bench(readiness: .unavailable("Apple Intelligence is turned off in Settings."))
        bench.pencil.hovered()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.state == .problem("Apple Intelligence is turned off in Settings."))
        bench.pencil.squeezeEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.routes.isEmpty && bench.runner.warmUps == 0)
        bench.end()
    }

    @Test func hoveringWarmsOnce() async {
        let bench = Bench()
        bench.pencil.hovered()
        bench.pencil.hovered()
        #expect(await eventually { bench.runner.warmUps == 1 })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.warmUps == 1 && !bench.routes.contains(where: \.wasStarted))
        bench.end()
    }

    @Test func aSqueezeWhileGettingReadyListensOnceReady() async {
        let slow = SlowWarmingRunner()
        let bench = Bench(runner: slow)
        bench.pencil.hovered()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.now += .milliseconds(200)
        bench.pencil.squeezeEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .gettingReady && !bench.routes.contains(where: \.wasStarted))
        slow.holdsWarmUp = false
        #expect(await eventually { bench.state == .listening && bench.routes.count == 1 })
        bench.end()
    }

    @Test func aHoldLetGoBeforeTheMicrophoneIsOnSaysSo() async {
        let bench = Bench()
        bench.routesHoldStart = true
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.routes.count == 1 })
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        let problem = PencilVoice.State.problem("Didn't catch that. Wait for the tap, then speak.")
        #expect(await eventually { bench.state == problem })
        #expect(bench.routes[0].isStopped)
        bench.routes[0].holdsStart = false
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == problem && bench.runner.commands.isEmpty)
        bench.end()
    }

    @Test func tappingTheBubbleCancels() async {
        let bench = Bench()
        #expect(await bench.toggle())
        bench.pencil.tapBubble()
        #expect(bench.routes[0].isStopped && bench.pencil.bubble == nil)
        bench.routes[0].send(.command("make it blue"))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.commands.isEmpty)
        bench.end()
    }

    @Test func leavingTheScreenStopsListening() async {
        let bench = Bench()
        bench.runner.holds = true
        #expect(await bench.hold())
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(await bench.toggle())
        bench.app.windowLeftTheScreen()
        #expect(bench.routes[1].isStopped && bench.pencil.bubble == nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.cancelled.isEmpty)
        bench.runner.holds = false
        bench.end()
    }

    @Test func anEarlierCommandsProblemDoesNotEndAListenThatIsStarting() async {
        let bench = Bench()
        bench.runner.holds = true
        bench.runner.outcomes = [VoiceOutcome(problem: "Can't reach the internet.")]
        #expect(await bench.hold())
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        bench.routesHoldStart = true
        bench.pencil.squeezeBegan(at: Bench.overTitle, azimuth: nil)
        #expect(await eventually { bench.routes.count == 2 })
        bench.runner.holds = false
        #expect(await eventually { bench.pencil.call?.caption?.kind == .problem })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .gettingReady)
        bench.routes[1].holdsStart = false
        #expect(await eventually { bench.state == .listening })
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        #expect(bench.routes[1].finishCount == 1)
        bench.routes[1].send(.command("make it red"))
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it red"] })
        #expect(bench.app.selection == bench.title)
        bench.end()
    }

    @Test func leavingWhileTheMicrophoneComesOnTurnsItOff() async {
        let bench = Bench()
        bench.routesHoldStart = true
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.routes.count == 1 })
        bench.pencil.call?.captionTimes = (.seconds(60), .seconds(60))
        bench.app.windowLeftTheScreen()
        #expect(bench.routes[0].isStopped && bench.pencil.bubble == nil)
        bench.end()
    }

    @Test func theSameProblemTwiceIsStillShown() async {
        let bench = Bench()
        bench.routesHoldStart = true
        let problem = PencilVoice.State.problem("Didn't catch that. Wait for the tap, then speak.")
        for attempt in 1...2 {
            bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
            #expect(await eventually { bench.routes.count == attempt })
            bench.now += .seconds(1)
            bench.pencil.squeezeEnded()
            #expect(await eventually { bench.state == problem })
            try? await Task.sleep(for: .milliseconds(50))
            #expect(bench.state == problem)
        }
        bench.end()
    }

    @Test func aToggleWithNothingSaidClosesAtOnce() async {
        let bench = Bench()
        #expect(await bench.toggle())
        bench.pencil.call?.finishWait = .seconds(60)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.routes[0].finishCount == 1)
        bench.pencil.squeezeEnded()
        bench.routes[0].send(.nothingHeard)
        #expect(await eventually { bench.pencil.bubble == nil && bench.routes[0].isStopped })
        #expect(bench.runner.commands.isEmpty && !(bench.pencil.call?.isHearing ?? true))
        bench.end()
    }

    @Test func aToggleSendsWordsNotYetShown() async {
        let bench = Bench()
        #expect(await bench.toggle())
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.routes[0].finishCount == 1 && !bench.routes[0].isStopped)
        bench.pencil.squeezeEnded()
        bench.routes[0].send(.command("undo"))
        #expect(await eventually { bench.runner.commands == ["undo"] })
        bench.end()
    }

    @Test func aPencilCallIsLetGoOf() async {
        let (app, _) = VoiceFixture.login()
        app.tool = .select
        var pencil: PencilVoice? = PencilVoice(model: app, makeRoute: { FakeRoute() }, makeRunner: { _ in FakeRunner() })
        pencil?.readiness = { .ready }
        pencil?.phoneCallIsUp = { false }
        pencil?.hovered()
        #expect(await eventually { pencil?.call?.phase == .listening })
        try? await Task.sleep(for: .milliseconds(50))
        weak let call = pencil?.call
        pencil = nil
        #expect(await eventually { call == nil })
    }

    @Test func closingTheDesignEndsThePencilCallOnceIdle() async {
        let bench = Bench()
        bench.runner.holds = true
        #expect(await bench.hold())
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        let call = bench.pencil.call
        bench.app.close()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(call?.phase == .working && bench.runner.cancelled.isEmpty)
        bench.runner.holds = false
        #expect(await eventually { call?.phase == .ended && bench.pencil.call == nil })
        let idle = Bench()
        idle.pencil.hovered()
        #expect(await eventually { idle.pencil.call?.phase == .listening })
        let idleCall = idle.pencil.call
        idle.app.close()
        #expect(idleCall?.phase == .ended)
    }

    @Test func hoveringDuringAPhoneCallMakesNoPencilCall() async {
        let bench = Bench()
        await bench.app.startVoiceCall(route: FakeRoute(), runner: FakeRunner())
        bench.pencil.hovered()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call == nil && bench.runner.warmUps == 0)
        bench.end()
    }

    private static let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private static let bubbleSize = CGSize(width: 200, height: 56)

    private static func bubbleFrame(at tip: CGPoint, azimuth: Angle?, topInset: CGFloat = 80) -> CGRect {
        CGRect(origin: PencilVoiceBubble.origin(anchor: tip, azimuth: azimuth, size: bubbleSize, in: bounds, topInset: topInset), size: bubbleSize)
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    @Test func aRightHandedPencilPutsTheBubbleUpAndLeft() {
        let tip = CGPoint(x: 500, y: 400)
        let frame = Self.bubbleFrame(at: tip, azimuth: .degrees(45))
        #expect(frame.midX < tip.x && frame.midY < tip.y)
        #expect(Self.distance(from: tip, to: frame) >= 28 - 0.01)
    }

    @Test func aLeftHandedPencilPutsTheBubbleUpAndRight() {
        let tip = CGPoint(x: 500, y: 400)
        let frame = Self.bubbleFrame(at: tip, azimuth: .degrees(135))
        #expect(frame.midX > tip.x && frame.midY < tip.y)
        #expect(Self.distance(from: tip, to: frame) >= 28 - 0.01)
    }

    @Test func theGripMeasuredOnTheIPadPutsTheBubbleLeft() {
        let tip = CGPoint(x: 500, y: 400)
        let frame = Self.bubbleFrame(at: tip, azimuth: .radians(0.1))
        #expect(frame.maxX <= tip.x - 28 + 0.01)
        #expect(abs(frame.midY - tip.y) < 28)
    }

    @Test func aTipNearTheTopKeepsTheBubbleBelowTheBar() {
        let tip = CGPoint(x: 500, y: 90)
        let frame = Self.bubbleFrame(at: tip, azimuth: .degrees(45), topInset: 80)
        #expect(frame.minY >= 80)
        #expect(frame.minX >= 12 && frame.maxX <= 1000 - 12 && frame.maxY <= 800 - 12)
        let corner = Self.bubbleFrame(at: CGPoint(x: 5, y: 795), azimuth: .degrees(-45))
        #expect(corner.minX >= 12 && corner.maxY <= 800 - 12)
    }

    @Test func noAzimuthPutsTheBubbleBelow() {
        let tip = CGPoint(x: 500, y: 400)
        let frame = Self.bubbleFrame(at: tip, azimuth: nil)
        #expect(frame.origin == CGPoint(x: 400, y: 428))
    }

    @Test func belowTheBarTheBubbleSwivelsOffTheTip() {
        let tip = CGPoint(x: 400, y: 110)
        let frame = Self.bubbleFrame(at: tip, azimuth: .degrees(90), topInset: 80)
        #expect(frame.minY >= 80)
        #expect(Self.distance(from: tip, to: frame) >= 14 - 0.01)
    }

    @Test func byTheRightEdgeTheBubbleSwivelsOffTheTip() {
        let tip = CGPoint(x: 980, y: 400)
        let frame = Self.bubbleFrame(at: tip, azimuth: .degrees(180))
        #expect(frame.maxX <= 1000 - 12)
        #expect(Self.distance(from: tip, to: frame) >= 14 - 0.01)
    }

    @Test func theBubbleKeepsOffTheSelectionsActions() {
        let tip = CGPoint(x: 500, y: 400)
        let preferred = Self.bubbleFrame(at: tip, azimuth: .degrees(45))
        let actions = preferred.insetBy(dx: -20, dy: 10)
        let origin = PencilVoiceBubble.origin(anchor: tip, azimuth: .degrees(45), size: Self.bubbleSize, in: Self.bounds, topInset: 80, avoiding: [actions])
        let frame = CGRect(origin: origin, size: Self.bubbleSize)
        #expect(!frame.intersects(actions))
        #expect(Self.distance(from: tip, to: frame) >= 28 - 0.01)
        let free = PencilVoiceBubble.origin(anchor: tip, azimuth: .degrees(45), size: Self.bubbleSize, in: Self.bounds, topInset: 80, avoiding: [])
        #expect(free == preferred.origin)
    }

    @Test func theBubbleKeepsOffWhatIsSpokenAboutAndTheActionsOverIt() {
        let tip = CGPoint(x: 500, y: 400)
        let button = CGRect(x: 390, y: 385, width: 220, height: 30)
        let actions = CGRect(x: 370, y: 320, width: 260, height: 50)
        let origin = PencilVoiceBubble.origin(
            anchor: tip, azimuth: .degrees(45), size: Self.bubbleSize, in: Self.bounds, topInset: 80, avoiding: [actions], subject: button)
        let frame = CGRect(origin: origin, size: Self.bubbleSize)
        #expect(!frame.intersects(button) && !frame.intersects(actions))
        let screen = CGRect(x: 300, y: 100, width: 400, height: 650)
        let onScreen = CGRect(
            origin: PencilVoiceBubble.origin(
                anchor: tip, azimuth: .degrees(45), size: Self.bubbleSize, in: Self.bounds, topInset: 80, avoiding: [actions], subject: screen
            ),
            size: Self.bubbleSize
        )
        #expect(!onScreen.intersects(actions))
        #expect(Self.distance(from: tip, to: onScreen) >= 28 - 0.01)
    }

    @Test func theBubbleKeepsItsSideFromStateToState() {
        let tip = CGPoint(x: 605, y: 436)
        let button = CGRect(x: 499, y: 422, width: 212, height: 29)
        let actions = CGRect(x: 468, y: 360, width: 274, height: 52)
        let bounds = CGRect(x: 0, y: 0, width: 1210, height: 834)
        let sizes = [CGSize(width: 200, height: 48), CGSize(width: 262, height: 62), CGSize(width: 78, height: 48),
                     CGSize(width: 90, height: 48), CGSize(width: 300, height: 48)]
        let afresh = Set(sizes.map {
            PencilVoiceBubble.turn(anchor: tip, azimuth: .degrees(45), size: $0, in: bounds, topInset: 88, avoiding: [actions], subject: button)
        })
        #expect(afresh.count > 1)
        let planned = PencilVoiceBubble.plannedSizes(showsWords: true, largestMeasured: .zero)
        let turn = PencilVoiceBubble.turn(anchor: tip, azimuth: .degrees(45), sizes: planned, in: bounds, topInset: 88, avoiding: [actions], subject: button)
        var sides: Set<[Bool]> = []
        for size in sizes {
            #expect(!PencilVoiceBubble.isBlocked(turn: turn, anchor: tip, azimuth: .degrees(45), size: size, in: bounds, topInset: 88, avoiding: [actions]))
            let frame = CGRect(
                origin: PencilVoiceBubble.origin(anchor: tip, azimuth: .degrees(45), turn: turn, size: size, in: bounds, topInset: 88),
                size: size
            )
            #expect(!frame.intersects(actions) && !frame.intersects(button))
            sides.insert([frame.midX < tip.x, frame.midY < tip.y])
        }
        #expect(sides.count == 1)
    }

    @Test func inATightSpotTheSideIsTheOneForTheBubblesActualSize() {
        let bounds = CGRect(x: 0, y: 0, width: 330, height: 800)
        let tip = CGPoint(x: 165, y: 400)
        let chrome = [CGRect(x: 0, y: 300, width: 330, height: 60), CGRect(x: 0, y: 440, width: 330, height: 60)]
        let working = CGSize(width: 80, height: 48)
        let sizes = PencilVoiceBubble.plannedSizes(showsWords: false, largestMeasured: .zero)
        let planned = PencilVoiceBubble.turn(anchor: tip, azimuth: .degrees(0), sizes: sizes, in: bounds, topInset: 80, avoiding: chrome)
        let plannedFrame = CGRect(
            origin: PencilVoiceBubble.origin(anchor: tip, azimuth: .degrees(0), turn: planned, size: working, in: bounds, topInset: 80),
            size: working
        )
        #expect(Self.distance(from: tip, to: plannedFrame) < 14 || chrome.contains { $0.intersects(plannedFrame) })
        let turn = PencilVoiceBubble.turn(anchor: tip, azimuth: .degrees(0), sizes: sizes, actual: working, in: bounds, topInset: 80, avoiding: chrome)
        let frame = CGRect(
            origin: PencilVoiceBubble.origin(anchor: tip, azimuth: .degrees(0), turn: turn, size: working, in: bounds, topInset: 80),
            size: working
        )
        #expect(Self.distance(from: tip, to: frame) >= 14 - 0.01)
        #expect(!chrome.contains { $0.intersects(frame) })
        #expect(!PencilVoiceBubble.isBlocked(turn: turn, anchor: tip, azimuth: .degrees(0), size: working, in: bounds, topInset: 80, avoiding: chrome))
    }

    @Test func aSideOnWhatIsSpokenAboutIsBlockedOnlyIfAnotherSideMissesIt() {
        let tip = CGPoint(x: 500, y: 400)
        let size = CGSize(width: 200, height: 52)
        let opposite = CGRect(
            origin: PencilVoiceBubble.origin(anchor: tip, azimuth: .degrees(45), turn: 0, size: size, in: Self.bounds, topInset: 80),
            size: size
        )
        #expect(PencilVoiceBubble.isBlocked(
            turn: 0, anchor: tip, azimuth: .degrees(45), size: size, in: Self.bounds, topInset: 80, avoiding: [], subject: opposite
        ))
        let screen = CGRect(x: 100, y: 0, width: 800, height: 800)
        #expect(!PencilVoiceBubble.isBlocked(
            turn: 0, anchor: tip, azimuth: .degrees(45), size: size, in: Self.bounds, topInset: 80, avoiding: [], subject: screen
        ))
    }

    @Test func theBubbleShowsTheNewestWholeWords() {
        #expect(PencilVoiceBubble.newestWords(of: "make it blue") == "make it blue")
        let said = "make the sign in button blue and give it a little more space above"
        let shown = PencilVoiceBubble.newestWords(of: said)
        #expect(shown == "…and give it a little more space above…")
        #expect(shown.dropFirst().dropLast().split(separator: " ").count == PencilVoiceBubble.wordLimit)
        #expect(PencilVoiceBubble.newestWords(of: "one two three four five six seven eight") == "one two three four five six seven eight")
    }

    @Test func theSqueezeIsThePencilsWhileAToggleIsOpenOrBeingSent() async {
        let bench = Bench()
        #expect(!bench.pencil.ownsSqueeze)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(!bench.pencil.ownsSqueeze)
        bench.now += .milliseconds(200)
        bench.pencil.squeezeEnded()
        #expect(await eventually { bench.state == .listening })
        #expect(bench.pencil.ownsSqueeze)
        #expect(await bench.hear("make it blue"))
        bench.pencil.squeezeBegan(at: CGPoint(x: 10, y: 10), azimuth: nil)
        #expect(bench.state == .working && bench.pencil.ownsSqueeze)
        bench.pencil.squeezeEnded()
        #expect(!bench.pencil.ownsSqueeze)
        bench.end()
    }

    @Test func turningOnDrawMidSqueezeStopsListening() async {
        let bench = Bench()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening })
        bench.app.tool = .draw
        #expect(bench.pencil.bubble == nil && bench.routes[0].isStopped)
        #expect(!bench.pencil.ownsSqueeze)
        bench.app.tool = .select
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening && bench.routes.count == 2 })
        #expect(bench.runner.commands.isEmpty)
        bench.end()
    }

    @Test func theBubbleShowsOnlyWordsHeardForThisListen() async {
        let bench = Bench()
        bench.runner.holds = true
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening })
        #expect(await bench.hear("make it"))
        #expect(bench.pencil.wordsHeard == "make it")
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        #expect(bench.state == .working && bench.pencil.wordsHeard == nil)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.pencil.call?.caption?.kind == .hearing && bench.pencil.call?.caption?.text == "make it")
        #expect(bench.pencil.wordsHeard == nil)
        #expect(await eventually { bench.state == .listening })
        #expect(await bench.hear("make it red", on: 1))
        #expect(bench.pencil.wordsHeard == "make it red")
        bench.runner.holds = false
        bench.end()
    }

    @Test func hoveringWhileTheModelIsUnavailableChecksSeldom() async {
        let bench = Bench()
        var checks = 0
        bench.pencil.readiness = { checks += 1; return .unavailable("No key.") }
        for _ in 0..<50 { bench.pencil.hovered() }
        #expect(checks == 1)
        bench.now += PencilVoice.readinessRetry
        bench.pencil.hovered()
        #expect(checks == 2)
        NotificationCenter.default.post(name: ModelPreferences.changed, object: nil)
        bench.pencil.hovered()
        #expect(checks == 3)
        bench.end()
    }

    @Test func startingAPhoneCallStopsAPencilListen() async {
        let bench = Bench()
        #expect(await bench.toggle())
        #expect(bench.pencil.call?.gate === bench.app.voiceCommands)
        await bench.app.startVoiceCall(route: FakeRoute(), runner: FakeRunner())
        #expect(bench.routes[0].isStopped && bench.pencil.bubble == nil)
        #expect(bench.app.voice?.gate === bench.app.voiceCommands)
        #expect(bench.runner.commands.isEmpty)
        bench.end()
    }

    @Test func aSqueezeDuringAnotherWindowsCallDoesNothing() async {
        let bench = Bench()
        let other = VoiceFixture.login().app
        other.phoneLine = bench.app.phoneLine
        await other.startVoiceCall(route: FakeRoute(), runner: FakeRunner())
        let call = other.voice
        bench.pencil.phoneCallIsUp = { [line = bench.app.phoneLine] in line.call === call && call != nil }
        #expect(bench.app.phoneLine.call === other.voice)
        bench.pencil.hovered()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call == nil && bench.routes.isEmpty && bench.pencil.bubble == nil)
        #expect(bench.app.selection == nil)
        #expect(bench.pencil.retarget == nil)
        other.endVoiceCall()
        bench.end()
    }

    @Test func aHoldWhoseEndNeverComesStopsAfterAMinute() async {
        let bench = Bench()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening })
        bench.now += .seconds(59)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .listening && !bench.routes[0].isStopped)
        bench.now += .seconds(2)
        #expect(await eventually { bench.routes[0].isStopped && bench.state == .problem(PencilVoice.heldTooLong) })
        #expect(bench.runner.commands.isEmpty)
        bench.end()
    }

    @Test func aHeldSqueezeThatFailsSendsNothing() async {
        let bench = Bench()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening })
        #expect(await bench.hear("make it blue"))
        bench.now += .seconds(1)
        bench.pencil.squeezeFailed()
        #expect(bench.routes[0].isStopped && bench.routes[0].finishCount == 0 && bench.pencil.bubble == nil)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening && bench.routes.count == 2 })
        bench.end()
    }

    @Test func aSqueezeStartedAgainListensOnce() async {
        let bench = Bench()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening })
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.routes.count == 1 && !bench.routes[0].isStopped && bench.state == .listening)
        bench.end()
    }

    @Test func closingWhileARouteSettlesStopsIt() async {
        let bench = Bench()
        #expect(await bench.hold())
        #expect(bench.routes[0].finishCount == 1 && !bench.routes[0].isStopped)
        bench.app.close()
        #expect(bench.routes[0].isStopped)
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.pencil.call == nil })
        #expect(bench.runner.commands.isEmpty)
    }

    @Test func aSentBubbleDoesNotShowAnEarlierCommandsOutcome() async {
        let bench = Bench()
        bench.runner.holds = true
        #expect(await bench.hold())
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(await bench.hold())
        #expect(bench.state == .working)
        bench.pencil.call?.captionTimes = (.seconds(60), .seconds(60))
        bench.runner.holds = false
        #expect(await eventually { bench.pencil.call?.caption?.kind == .done })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .working)
        bench.routes[1].send(.command("make it red"))
        #expect(await eventually { bench.state == .done })
        bench.end()
    }

    @Test func aSqueezeOverTheLastBubbleStartsANewListen() async {
        let bench = Bench()
        #expect(await bench.hold())
        bench.pencil.call?.captionTimes = (.seconds(60), .seconds(60))
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.state == .done })
        bench.app.chromeFrames[PencilVoiceBubble.chromeName] = CGRect(x: 4000, y: 4200, width: 250, height: 120)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening && bench.routes.count == 2 })
        bench.pencil.squeezeFailed()
        bench.app.chromeFrames["format"] = CGRect(x: 4000, y: 4200, width: 250, height: 120)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.bubble == nil && bench.routes.count == 2)
        bench.end()
    }

    @Test func aToggleStopsAfterAMinuteThoughWordsKeepComing() async {
        let bench = Bench()
        #expect(await bench.toggle())
        for words in ["the radio", "is on", "in the kitchen"] {
            bench.now += .seconds(15)
            #expect(await bench.hear(words))
            try? await Task.sleep(for: .milliseconds(30))
        }
        #expect(bench.state == .listening && !bench.routes[0].isStopped)
        bench.now += .seconds(16)
        #expect(await eventually { bench.routes[0].isStopped && bench.state == .problem(PencilVoice.heldTooLong) })
        #expect(bench.runner.commands.isEmpty)
        bench.end()
    }

    @Test func aCommandWhoseWordsArriveLateIsNotTheNextBubbles() async {
        let bench = Bench()
        #expect(await bench.hold())
        #expect(await bench.hold())
        #expect(bench.routes.count == 2 && bench.state == .working)
        bench.pencil.call?.captionTimes = (.seconds(60), .seconds(60))
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(await eventually { bench.pencil.call?.caption?.kind == .done })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .working)
        bench.routes[1].send(.command("make it red"))
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it red"] && bench.state == .done })
        bench.end()
    }

    @Test func anEarlierListensFailureIsNotTheNextBubbles() async {
        let bench = Bench()
        #expect(await bench.hold())
        #expect(await bench.hold())
        bench.pencil.call?.captionTimes = (.seconds(60), .seconds(60))
        bench.routes[0].send(.failed("The microphone stopped. Squeeze to try again."))
        #expect(await eventually { bench.pencil.call?.caption?.kind == .problem })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.state == .working)
        bench.routes[1].send(.command("make it red"))
        #expect(await eventually { bench.state == .done })
        bench.end()
    }

    @Test func aToggleWithNothingSaidClosesWhileAnotherCommandRuns() async {
        let bench = Bench()
        bench.runner.holds = true
        #expect(await bench.hold())
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(await bench.toggle())
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeEnded()
        #expect(bench.state == .working)
        bench.routes[1].send(.nothingHeard)
        #expect(await eventually { bench.pencil.bubble == nil && bench.routes[1].isStopped })
        #expect(bench.pencil.call?.phase == .working)
        bench.runner.holds = false
        bench.end()
    }

    @Test func aSqueezeStopsAPencilListeningInAnotherWindow() async {
        let bench = Bench()
        let other = Bench()
        bench.pencil.otherWindows = { [other.app] }
        #expect(await other.toggle())
        #expect(await other.hear("make it"))
        #expect(await bench.toggle())
        #expect(other.routes[0].isStopped && other.pencil.bubble == nil)
        #expect(other.runner.commands.isEmpty && !other.pencil.ownsSqueeze)
        other.end()
        bench.end()
    }

    @Test func hoveringInDrawMakesNoPencilCall() async {
        let bench = Bench()
        bench.app.tool = .draw
        bench.pencil.hovered()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call == nil && bench.runner.warmUps == 0)
        bench.app.tool = .select
        bench.pencil.hovered()
        #expect(await eventually { bench.runner.warmUps == 1 })
        bench.end()
    }

    @Test func aSqueezeOnADrawingInTheSelectionKeepsTheWholeSelection() async {
        let bench = Bench()
        var ink = LayerNode.standard(.drawing)
        ink.frame = CGRect(x: 4050, y: 4200, width: 150, height: 100)
        ink.isLocked = true
        let drawing = NodeRef(host: .canvas, node: bench.app.store.addCanvasNode(ink, scale: 1))
        let both = CanvasSelection([.element(drawing), bench.title])
        bench.app.selection = both
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.app.selection == both)
        bench.end()
    }

    @Test func squeezeToTalkIsOnUntilTurnedOffInSettings() {
        withOwnSettings { settings in
            let open = AppModel(document: LayerDocument(), settings: settings)
            #expect(open.squeezesToTalk)
            settings.set(false, forKey: AppModel.squeezesToTalkKey)
            #expect(!AppModel(document: LayerDocument(), settings: settings).squeezesToTalk)
            open.readSqueezesToTalk()
            #expect(!open.squeezesToTalk)
            settings.set(true, forKey: AppModel.squeezesToTalkKey)
            open.readSqueezesToTalk()
            #expect(open.squeezesToTalk)
        }
    }

    @Test func theMagicPenTabAndSettingsShareSqueezeToTalk() {
        #expect(!AppModel.squeezesToTalkKey.contains("."))
        withOwnSettings { settings in
            let design = AppModel(document: LayerDocument(), settings: settings)
            let other = AppModel(document: LayerDocument(), settings: settings)
            let elsewhere = AppModel(document: LayerDocument())
            design.openDesigns = { [design, other, elsewhere] }
            design.setSqueezesToTalk(false)
            #expect(!design.squeezesToTalk && !other.squeezesToTalk)
            #expect(settings.object(forKey: AppModel.squeezesToTalkKey) as? Bool == false)
            #expect(elsewhere.squeezesToTalk)
            AppModel.setSqueezesToTalk(true, in: settings, designs: [design, other])
            #expect(design.squeezesToTalk && other.squeezesToTalk)
            #expect(settings.object(forKey: AppModel.squeezesToTalkKey) as? Bool == true)
        }
    }

    @Test func withSqueezeToTalkOnTheCanvasHasTheSqueezeOutsideDraw() {
        let bench = Bench()
        #expect(bench.app.squeezesToTalk && bench.app.squeezeRouter.hearsSqueezes)
        bench.app.tool = .draw
        #expect(!bench.app.squeezeRouter.hearsSqueezes)
    }

    @Test func withSqueezeToTalkOffASqueezeStartsNothing() async {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        bench.app.squeezesToTalk = false
        #expect(!router.hearsSqueezes)
        bench.app.tool = .draw
        #expect(!router.hearsSqueezes)
        bench.app.tool = .select
        #expect(!router.hearsSqueezes)
        bench.pencil.hovered()
        for point in [Bench.overButton, Bench.overScreen, Bench.overCanvas] {
            router.began(at: point, azimuth: nil, roll: nil)
            #expect(router.taker == .nobody)
            #expect(bench.pencil.bubble == nil && !bench.pencil.ownsSqueeze)
            bench.now += .milliseconds(200)
            router.ended()
            #expect(bench.pencil.bubble == nil && !bench.pencil.ownsSqueeze)
        }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call == nil && bench.routes.isEmpty && bench.runner.warmUps == 0)
        #expect(bench.app.selection == nil)
        #expect(bench.runner.commands.isEmpty)
    }

    @Test func turningSqueezeToTalkOffMidListenStopsListening() async {
        let bench = Bench()
        #expect(await bench.toggle())
        #expect(await bench.hear("make it blue"))
        bench.app.squeezesToTalk = false
        #expect(bench.pencil.bubble == nil && bench.routes[0].isStopped)
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeEnded()
        #expect(bench.pencil.bubble == nil && bench.routes[0].finishCount == 0)

        bench.app.squeezesToTalk = true
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening && bench.routes.count == 2 })
        bench.app.squeezesToTalk = false
        #expect(bench.pencil.bubble == nil && bench.routes[1].isStopped)
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        #expect(bench.routes[1].finishCount == 0)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.commands.isEmpty && bench.pencil.bubble == nil)
        bench.end()
    }

    @Test func turningSqueezeToTalkOffEndsThePencilsCall() async throws {
        let bench = Bench()
        bench.pencil.hovered()
        #expect(await eventually { bench.runner.warmUps == 1 })
        #expect(bench.pencil.call != nil)
        bench.app.squeezesToTalk = false
        #expect(await eventually { bench.pencil.call == nil })

        bench.app.squeezesToTalk = true
        bench.runner.holds = true
        #expect(await bench.hold())
        try #require(bench.routes.last).send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        bench.app.squeezesToTalk = false
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call != nil)
        bench.runner.holds = false
        #expect(await eventually { bench.pencil.call == nil })

        bench.app.squeezesToTalk = true
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening && bench.pencil.call != nil })
        bench.end()
    }

    @Test func withSqueezeToTalkOffTheScrubberHasEverySqueeze() async {
        let bench = Bench()
        #expect(await bench.toggle())
        #expect(await bench.hear("make it blue"))
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(bench.pencil.ownsSqueeze)
        bench.app.squeezesToTalk = false
        #expect(!bench.pencil.ownsSqueeze)
        bench.pencil.squeezeEnded()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(!bench.pencil.ownsSqueeze)
        bench.pencil.squeezeEnded()
        #expect(!bench.pencil.ownsSqueeze)
        bench.end()
    }

    @Test func theSystemsSqueezeSettingComesFirst() async {
        #expect(PencilVoice.systemKeepsSqueeze(.ignore))
        #expect(PencilVoice.systemKeepsSqueeze(.runSystemShortcut))
        for action: UIPencilPreferredAction in [.switchEraser, .switchPrevious, .showColorPalette, .showInkAttributes, .showContextualPalette] {
            #expect(!PencilVoice.systemKeepsSqueeze(action))
        }
        let bench = Bench()
        bench.pencil.squeezeIsOff = { true }
        bench.pencil.hovered()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.bubble == nil && bench.pencil.call == nil && bench.routes.isEmpty)
    }

    @Test func aChangeForAScreenLeavesTheSelectionAsItIs() async {
        let bench = Bench()
        #expect(await bench.toggle())
        bench.pencil.call?.captionTimes = (.milliseconds(100), .milliseconds(100))
        #expect(bench.app.selection == bench.button)
        #expect(bench.pencil.call?.submit("make it blue", about: .screenEdit(UUID())) != nil)
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(bench.app.selection == bench.button)
        #expect(bench.pencil.call?.submit("make it green", about: .screenEdit(bench.screen)) != nil)
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it green"] })
        #expect(bench.app.selection == bench.button)
        bench.pencil.tapBubble()
        bench.end()
    }

    @Test func aQueuedChangeForLoginLeavesProfileSelected() async throws {
        let bench = Bench()
        let profile = try #require(bench.app.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 4600, y: 4000), scale: 0.6))).id
        bench.runner.holds = true
        #expect(await bench.hold())
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(bench.app.selection == bench.button)
        bench.app.selection = .screen(bench.screen)
        #expect(await bench.pencil.submit("make it dark", about: .screenEdit(bench.screen)) != nil)
        bench.app.selection = .screen(profile)
        bench.pencil.holdBegan(about: profile, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        bench.runner.holds = false
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it dark"] })
        #expect(bench.runner.targets.last == .screenEdit(bench.screen))
        #expect(bench.app.selection == .screen(profile))
        #expect(bench.state == .listening && bench.routes[1].finishCount == 0)
        bench.pencil.holdEnded()
        #expect(bench.routes[1].finishCount == 1)
        bench.end()
    }

    @Test func holdingTheFieldListensAboutItsScreenAndLettingGoSends() async {
        let bench = Bench()
        let screen = bench.screen
        bench.pencil.holdBegan(about: screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        #expect(bench.app.selection == .screen(screen))
        #expect(bench.pencil.bubble?.anchor == CGPoint(x: 500, y: 300))
        bench.pencil.holdEnded()
        #expect(bench.routes[0].finishCount == 1)
        bench.routes[0].send(.command("make it dark"))
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        #expect(bench.runner.targets == [.screenEdit(screen)])
        bench.end()
    }

    @Test func holdingTheFieldIsntASqueeze() async {
        let bench = Bench()
        bench.pencil.squeezeIsOff = { true }
        bench.app.tool = .draw
        bench.app.squeezesToTalk = false
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        bench.pencil.holdEnded()
        #expect(bench.routes[0].finishCount == 1)
        bench.end()
    }

    @Test func aSqueezeDuringAHoldLeavesItListening() async {
        let bench = Bench()
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.now += .milliseconds(100)
        bench.pencil.squeezeEnded()
        #expect(bench.state == .listening && !bench.pencil.ownsSqueeze)
        #expect(bench.routes[0].finishCount == 0)
        #expect(bench.app.selection == .screen(bench.screen))
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        bench.pencil.squeezeFailed()
        #expect(bench.state == .listening && !bench.routes[0].isStopped)
        bench.pencil.holdEnded()
        #expect(bench.routes[0].finishCount == 1)
        bench.end()
    }

    @Test func turningSqueezeToTalkOffLeavesAHoldListening() async {
        let bench = Bench()
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        bench.app.squeezesToTalk = false
        #expect(bench.state == .listening && !bench.routes[0].isStopped)
        #expect(bench.pencil.call != nil)
        bench.pencil.holdEnded()
        #expect(bench.routes[0].finishCount == 1)
        bench.routes[0].send(.command("make it dark"))
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        bench.end()
    }

    @Test func holdingDuringAPhoneCallOnlySelects() async {
        let bench = Bench()
        await bench.app.startVoiceCall(route: FakeRoute(), runner: FakeRunner())
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(bench.app.selection == .screen(bench.screen))
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty)
        #expect(bench.pencil.retarget?.point == CGPoint(x: 500, y: 300))
        bench.pencil.holdEnded()
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty)
        bench.end()
    }

    @Test func holdingDuringAnotherWindowsCallDoesNothing() async {
        let bench = Bench()
        bench.pencil.phoneCallIsUp = { true }
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        bench.pencil.holdEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call == nil && bench.routes.isEmpty && bench.pencil.bubble == nil)
        #expect(bench.app.selection == nil && bench.pencil.retarget == nil)
    }

    @Test func aHoldWhoseFieldWentAwaySendsNothing() async {
        let bench = Bench()
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        #expect(await bench.hear("make the title"))
        bench.pencil.holdLost()
        #expect(bench.routes[0].finishCount == 0 && bench.routes[0].isStopped)
        #expect(!bench.pencil.isListening && bench.pencil.call?.isListeningAsAsked != true)
        #expect(bench.state == .problem(PencilVoice.holdLost))
        bench.pencil.holdEnded()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.commands.isEmpty && bench.routes[0].finishCount == 0)
        #expect(bench.pencil.call?.settling.isEmpty != false)
        #expect(await bench.toggle())
        bench.pencil.holdLost()
        #expect(bench.state == .listening && !bench.routes[1].isStopped)
        bench.pencil.tapBubble()
        bench.end()
    }

    @Test func aSecondHoldWhileListeningIsIgnored() async {
        let bench = Bench()
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 600, y: 300))
        #expect(await eventually { bench.state == .listening })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.routes.count == 1)
        #expect(bench.pencil.bubble?.anchor == CGPoint(x: 500, y: 300))
        bench.end()
    }

    @Test func aHoldLetGoBeforeTheMicrophoneIsOnSaysToKeepHolding() async {
        let hold = PencilVoice.State.problem(PencilVoice.tooSoonForAHold)
        #expect(PencilVoice.tooSoonForAHold != VoiceCall.tooSoon)
        let bench = Bench()
        bench.routesHoldStart = true
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.routes.count == 1 })
        bench.pencil.holdEnded()
        #expect(await eventually { bench.state == hold })
        #expect(bench.runner.commands.isEmpty)
        bench.end()
        let slow = SlowWarmingRunner()
        let ready = Bench(runner: slow)
        ready.pencil.holdBegan(about: ready.screen, at: CGPoint(x: 500, y: 300))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(ready.state == .gettingReady)
        ready.pencil.holdEnded()
        #expect(ready.state == hold)
        slow.holdsWarmUp = false
        ready.end()
        let squeeze = Bench()
        squeeze.routesHoldStart = true
        squeeze.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { squeeze.routes.count == 1 })
        squeeze.now += .seconds(1)
        squeeze.pencil.squeezeEnded()
        #expect(await eventually { squeeze.state == .problem(VoiceCall.tooSoon) })
        squeeze.end()
    }

    @Test func aHoldsEndLeavesASqueezesListenAlone() async {
        let bench = Bench()
        bench.pencil.squeezeBegan(at: Bench.overButton, azimuth: nil)
        #expect(await eventually { bench.state == .listening })
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        bench.pencil.holdEnded()
        #expect(bench.state == .listening && bench.routes[0].finishCount == 0)
        #expect(bench.app.selection == bench.button)
        bench.now += .seconds(1)
        bench.pencil.squeezeEnded()
        #expect(bench.routes[0].finishCount == 1)

        #expect(await bench.toggle())
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        bench.pencil.holdEnded()
        #expect(bench.state == .listening && bench.routes[1].finishCount == 0)
        #expect(bench.pencil.ownsSqueeze)
        bench.end()
    }

    @Test func holdingTheFieldStopsAPencilListeningInAnotherWindow() async {
        let bench = Bench()
        let other = Bench()
        bench.pencil.otherWindows = { [other.app] }
        #expect(await other.toggle())
        #expect(await other.hear("make it"))
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(other.routes[0].isStopped && other.pencil.bubble == nil)
        #expect(await eventually { bench.state == .listening })
        #expect(other.runner.commands.isEmpty)
        other.end()
        bench.end()
    }

    @Test func typedWordsGoThroughThePencilsCall() async {
        let bench = Bench()
        let number = await bench.pencil.submit("make the title red", about: .screenEdit(bench.screen))
        #expect(number != nil)
        #expect(await eventually { bench.runner.commands == ["make the title red"] })
        #expect(bench.runner.targets == [.screenEdit(bench.screen)])
        #expect(bench.app.selection == nil)
        let anyRouteStarted = bench.routes.contains(where: \.wasStarted)
        #expect(!anyRouteStarted)
        #expect(await bench.pencil.submit("   ", about: .screenEdit(bench.screen)) == nil)
        bench.end()
    }

    @Test func typedWordsWaitTheirTurnBehindAHeldCommand() async {
        let bench = Bench()
        bench.runner.holds = true
        #expect(await bench.hold())
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue"] })
        #expect(await bench.pencil.submit("make it red", about: .screenEdit(bench.screen)) != nil)
        #expect(bench.pencil.call?.queuedCount == 1)
        bench.runner.holds = false
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it red"] })
        bench.end()
    }

    @Test func typedWordsWaitBehindASpokenCommandStillSettling() async {
        let bench = Bench()
        #expect(await bench.hold())
        #expect(bench.pencil.call?.settling.isEmpty == false)
        let typed = Task { await bench.pencil.submit("make it red", about: .screenEdit(bench.screen)) }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.commands.isEmpty)
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it red"] })
        #expect(await typed.value != nil)

        #expect(await bench.hold())
        let next = Task { await bench.pencil.submit("make it green", about: .screenEdit(bench.screen)) }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.commands.count == 2)
        bench.routes[1].send(.nothingHeard)
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it red", "make it green"] })
        #expect(await next.value != nil)
        bench.end()
    }

    @Test func typedWordsGoBeforeASqueezeSentAfterThem() async {
        let bench = Bench()
        #expect(await bench.hold())
        let typed = Task { await bench.pencil.submit("make it red", about: .screenEdit(bench.screen)) }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await bench.hold())
        bench.routes[1].send(.command("undo that"))
        try? await Task.sleep(for: .milliseconds(50))
        bench.routes[0].send(.nothingHeard)
        #expect(await eventually { bench.runner.commands.count == 2 })
        #expect(bench.runner.commands == ["make it red", "undo that"])
        #expect(await typed.value != nil)
        bench.end()
    }

    @Test func aTypedChangeKeepsItsCallUntilItsReplyHasShown() async {
        let bench = Bench()
        bench.app.selection = .screen(bench.screen)
        bench.pencil.prepare()
        #expect(await eventually { bench.pencil.call?.phase == .listening })
        bench.pencil.call?.captionTimes = (.seconds(1), .seconds(1))
        bench.runner.holds = true
        let number = await bench.pencil.submit("make it red", about: .screenEdit(bench.screen))
        #expect(await eventually { bench.runner.commands == ["make it red"] })
        bench.app.squeezesToTalk = false
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call != nil)
        bench.runner.holds = false
        #expect(await eventually { bench.pencil.call?.caption?.kind == .done && bench.pencil.call?.caption?.command == number })
        try? await Task.sleep(for: .milliseconds(200))
        #expect(bench.pencil.call?.caption?.command == number)
        #expect(await eventually { bench.pencil.call == nil })
        bench.end()
    }

    @Test func aHeldChangeKeepsItsCallUntilItsReplyHasShown() async {
        let bench = Bench()
        bench.runner.holds = true
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        bench.pencil.call?.captionTimes = (.seconds(1), .seconds(1))
        bench.pencil.holdEnded()
        bench.routes[0].send(.command("make it dark"))
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        bench.app.squeezesToTalk = false
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call != nil && bench.state == .working)
        bench.runner.holds = false
        #expect(await eventually { bench.state == .done })
        try? await Task.sleep(for: .milliseconds(200))
        #expect(bench.pencil.call != nil && bench.state == .done)
        #expect(await eventually { bench.pencil.call == nil && bench.pencil.bubble == nil })
        bench.end()
    }

    @Test func typedWordsWaitingOnTheCallKeepIt() async {
        let runner = SlowWarmingRunner()
        let bench = Bench(runner: runner)
        let typed = Task { await bench.pencil.submit("make it red", about: .screenEdit(bench.screen)) }
        #expect(await eventually { bench.pencil.call != nil })
        bench.app.squeezesToTalk = false
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call != nil)
        runner.holdsWarmUp = false
        #expect(await typed.value != nil)
        #expect(await eventually { runner.commands == ["make it red"] })
        bench.end()
    }

    @Test func preparingGetsTheModelReadyOnce() async {
        let bench = Bench()
        bench.pencil.prepare()
        bench.pencil.prepare()
        #expect(await eventually { bench.runner.warmUps == 1 })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.warmUps == 1 && !bench.routes.contains(where: \.wasStarted))
        bench.end()

        let duringACall = Bench()
        duringACall.pencil.phoneCallIsUp = { true }
        duringACall.pencil.prepare()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(duringACall.pencil.call == nil && duringACall.runner.warmUps == 0)

        let squeezeOff = Bench()
        squeezeOff.app.squeezesToTalk = false
        squeezeOff.pencil.squeezeIsOff = { true }
        squeezeOff.app.tool = .draw
        squeezeOff.pencil.prepare()
        #expect(await eventually { squeezeOff.runner.warmUps == 1 })
        squeezeOff.end()
    }

    @Test func aCallTheFieldStartedEndsWhenItsScreenIsDeselected() async {
        let bench = Bench()
        bench.app.selection = .screen(bench.screen)
        bench.pencil.prepare()
        #expect(await eventually { bench.pencil.call?.phase == .listening })
        bench.app.selection = nil
        #expect(await eventually { bench.pencil.call == nil })

        bench.app.selection = .screen(bench.screen)
        bench.runner.holds = true
        #expect(await bench.pencil.submit("make it dark", about: .screenEdit(bench.screen)) != nil)
        bench.pencil.call?.captionTimes = (.milliseconds(200), .milliseconds(200))
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        bench.app.selection = nil
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.call != nil)
        bench.runner.holds = false
        #expect(await eventually { bench.pencil.call?.caption?.kind == .done })
        #expect(await eventually { bench.pencil.call == nil })

        bench.app.selection = .screen(bench.screen)
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        bench.app.selection = nil
        bench.pencil.holdLost()
        #expect(await eventually { bench.pencil.call == nil })
        #expect(bench.state == .problem(PencilVoice.holdLost))
        bench.end()

        let hovered = Bench()
        hovered.pencil.hovered()
        #expect(await eventually { hovered.pencil.call?.phase == .listening })
        hovered.app.selection = .screen(hovered.screen)
        hovered.pencil.prepare()
        hovered.app.selection = nil
        try? await Task.sleep(for: .milliseconds(50))
        #expect(hovered.pencil.call != nil)
        hovered.end()

        let used = Bench()
        used.app.selection = .screen(used.screen)
        used.pencil.prepare()
        #expect(await eventually { used.pencil.call?.phase == .listening })
        let call = used.pencil.call
        #expect(await used.toggle())
        #expect(used.app.selection == used.button && used.pencil.call === call)
        used.pencil.tapBubble()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(used.pencil.call === call)
        used.end()
    }

    @Test func hoveringWithACallUpDoesNotReadTheSystemsSqueezeSetting() async {
        let bench = Bench()
        bench.pencil.hovered()
        #expect(await eventually { bench.pencil.call?.phase == .listening })
        var reads = 0
        bench.pencil.squeezeIsOff = { reads += 1; return false }
        for _ in 0..<5 { bench.pencil.hovered() }
        #expect(reads == 0)
        bench.end()
    }

    @Test func isListeningFollowsAHeldListen() async {
        let bench = Bench()
        #expect(!bench.pencil.isListening)
        bench.pencil.holdBegan(about: bench.screen, at: CGPoint(x: 500, y: 300))
        #expect(await eventually { bench.state == .listening })
        #expect(bench.pencil.isListening)
        bench.pencil.holdEnded()
        #expect(!bench.pencil.isListening)
        bench.end()
    }

    @Test func aFieldsReplyKeepsTheCallThoughTheCaptionHasMovedOn() async throws {
        let bench = Bench()
        bench.app.selection = .screen(bench.screen)
        bench.pencil.prepare()
        #expect(await eventually { bench.pencil.call?.phase == .listening })
        let call = try #require(bench.pencil.call)
        call.captionTimes = (done: .milliseconds(100), problem: .milliseconds(1500))
        bench.runner.holds = true
        bench.runner.outcomes = [VoiceOutcome(problem: "No connection."), VoiceOutcome(lines: ["Done"])]
        let first = try #require(await bench.pencil.submit("make it red", about: .screenEdit(bench.screen)))
        let second = try #require(await bench.pencil.submit("make it blue", about: .screenEdit(bench.screen)))
        #expect(await eventually { bench.runner.commands == ["make it red"] })
        bench.app.squeezesToTalk = false
        bench.runner.holds = false
        #expect(await until { call.progress(of: second) == .done("Done") || call.phase == .ended })
        #expect(await until { call.caption == nil || call.phase == .ended })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(bench.pencil.call === call)
        #expect(call.progress(of: first) == .problem("No connection."))
        #expect(await until { bench.pencil.call == nil })
        bench.end()
    }
}

@Suite("Routing Apple Pencil Pro's squeeze", .serialized)
@MainActor
struct SqueezeRouterTests {
    private func field(on bench: Bench) -> Scrubber.Target {
        bench.app.chromeFrames["format"] = CGRect(x: 0, y: 0, width: 300, height: 600)
        return ScrubbedField(10).target("W", at: .zero, range: 0...100)
    }

    private let overField = CGPoint(x: 100, y: 100)

    @Test func aSqueezeOverAHoveredFieldBringsUpItsRulerNotTheBubble() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        scrubber.hovered = field(on: bench)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target?.label == "W")
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty)
        #expect(router.taker == .ruler)
        router.ended()
        scrubber.end()
        bench.end()
    }

    @Test func theSqueezeThatKeepsAValueStartsNothingElse() async {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        scrubber.begin(field(on: bench))
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        router.ended()
        #expect(scrubber.target == nil)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty)
        #expect(bench.app.selection == nil)
        bench.end()
    }

    @Test func aSqueezeOverTheCanvasListens() async {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        #expect(router.taker == .voice)
        #expect(await eventually { bench.state == .listening })
        bench.now += .seconds(1)
        router.ended()
        #expect(bench.routes[0].finishCount == 1)
        #expect(router.taker == nil)
        bench.end()
    }

    @Test func aToggleListeningIsSentWhereverThePenIs() async {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        bench.now += .milliseconds(200)
        router.ended()
        #expect(await eventually { bench.state == .listening })
        scrubber.hovered = field(on: bench)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(bench.routes[0].finishCount == 1)
        #expect(scrubber.target == nil)
        #expect(router.taker == .voice)
        router.ended()
        bench.end()
    }

    @Test func oneSqueezesRepeatedStartsActOnce() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        scrubber.hovered = field(on: bench)
        for _ in 0..<4 {
            router.began(at: overField, azimuth: nil, roll: .degrees(0))
            #expect(scrubber.target?.label == "W")
        }
        router.ended()
        scrubber.end()
        bench.end()
    }

    @Test func withSqueezeToTalkOffOnlyARulerTakesASqueeze() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        bench.app.squeezesToTalk = false
        #expect(!router.talks && !router.hearsSqueezes)
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        #expect(router.taker == .nobody)
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty)
        router.ended()

        scrubber.hovered = field(on: bench)
        #expect(router.hearsSqueezes)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target?.label == "W")
        #expect(router.taker == .ruler)
        bench.app.tool = .draw
        #expect(!router.hearsSqueezes)
        bench.end()
    }

    @Test func theHandlerIsThereOnlyWhileDrawIsOffAndSomethingWouldTakeIt() {
        #expect(!SqueezeRouter.wantsHandler(drawIsOn: true, talks: true, rulerWantsSqueeze: true))
        #expect(SqueezeRouter.wantsHandler(drawIsOn: false, talks: true, rulerWantsSqueeze: false))
        #expect(!SqueezeRouter.wantsHandler(drawIsOn: false, talks: false, rulerWantsSqueeze: false))
        #expect(SqueezeRouter.wantsHandler(drawIsOn: false, talks: false, rulerWantsSqueeze: true))
        #expect(SqueezeRouter.wantsHandler(drawIsOn: false, talks: false, rulerWantsSqueeze: false, squeezeUnderWay: true))
        #expect(!SqueezeRouter.wantsHandler(drawIsOn: true, talks: false, rulerWantsSqueeze: false, squeezeUnderWay: true))
    }

    @Test func aHoverLeftByAFieldThatWentAwayIsntARuler() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        scrubber.hovered = field(on: bench)
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        #expect(scrubber.target == nil && scrubber.hovered == nil)
        #expect(bench.pencil.bubble != nil)
        router.ended()
        bench.end()
    }

    @Test func aHoverLeftBehindWithThePenOutOfRangeIsntARulerEither() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        scrubber.hovered = field(on: bench)
        router.began(at: nil, azimuth: nil, roll: nil)
        #expect(scrubber.target == nil && scrubber.hovered == nil)
        #expect(router.taker == .voice)
        #expect(bench.pencil.bubble == nil)
        router.ended()
        bench.end()
    }

    @Test func drawComingOnPutsAPencilRulerAway() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        scrubber.hovered = field(on: bench)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target != nil)
        bench.app.tool = .draw
        #expect(scrubber.target == nil)
        #expect(router.taker == nil)
        bench.end()
    }

    @Test func aRulerUpTakesTheSqueezeThoughAToggleListens() async {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        bench.now += .milliseconds(200)
        router.ended()
        #expect(await eventually { bench.state == .listening })
        scrubber.begin(field(on: bench))
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        #expect(router.taker == .ruler)
        #expect(scrubber.target == nil)
        #expect(bench.routes[0].finishCount == 0 && bench.state == .listening)
        router.ended()
        bench.end()
    }

    @Test func theHandlerStaysForTheWholeSqueeze() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        bench.app.squeezesToTalk = false
        let width = field(on: bench)
        scrubber.hovered = width
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        router.ended()
        scrubber.hovered = nil
        #expect(router.hearsSqueezes)

        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        #expect(scrubber.target == nil)
        #expect(router.hearsSqueezes)
        scrubber.hovered = width
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target == nil)
        scrubber.hovered = nil
        #expect(router.hearsSqueezes)
        let changed = OSAllocatedUnfairLock(initialState: false)
        withObservationTracking { _ = router.hearsSqueezes } onChange: { changed.withLock { $0 = true } }
        router.ended()
        #expect(!router.hearsSqueezes)
        #expect(changed.withLock { $0 })
        bench.end()
    }

    @Test func aNewSelectionForgetsTheFieldThePenWasOver() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        bench.app.selection = bench.button
        let width = ScrubbedField(10)
        bench.app.chromeFrames["format"] = CGRect(x: 0, y: 0, width: 300, height: 600)
        scrubber.hovered = width.target("W", at: .zero, range: 0...100)
        bench.app.selection = bench.title
        #expect(scrubber.hovered == nil)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target == nil && width.sets.isEmpty)
        router.ended()
        scrubber.begin(width.target("W", at: .zero, range: 0...100))
        bench.app.selection = bench.button
        #expect(scrubber.target == nil)
        bench.end()
    }

    @Test func aSqueezeOverAFormsFieldScrubsItAndStartsNoVoiceCommand() async {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        #expect(router.talks && router.windowHandlerIsOn)
        bench.app.chromeFrames[SqueezeRouter.formChrome] = CGRect(x: 0, y: 0, width: 360, height: 700)
        router.formCameUp()
        #expect(router.formHandlerIsOn && !router.windowHandlerIsOn && !router.sheetHandlerIsOn)
        for (label, start) in [("Title size", CGFloat(28)), ("Width", CGFloat(393))] {
            let field = ScrubbedField(start)
            var target = field.target(label, at: CGRect(x: 20, y: 80, width: 80, height: 32), range: 1...4000)
            target.owner = .form
            scrubber.hovered = target
            router.began(at: overField, azimuth: nil, roll: .degrees(0))
            #expect(router.taker == .ruler)
            #expect(scrubber.target?.label == label && scrubber.target?.owner == .form)
            router.ended()
            scrubber.rolled(to: .degrees(3))
            #expect(field.value == start + 3)
            router.began(at: overField, azimuth: nil, roll: .degrees(3))
            router.ended()
            #expect(scrubber.target == nil && field.value == start + 3)
            scrubber.hovered = nil
        }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.pencil.bubble == nil && bench.routes.isEmpty)

        let left = ScrubbedField(8)
        var leftTarget = left.target("Small radius", at: .zero, range: 1...400)
        leftTarget.owner = .form
        scrubber.hovered = leftTarget
        router.began(at: Bench.overButton, azimuth: nil, roll: nil)
        #expect(scrubber.target == nil && scrubber.hovered == nil)
        #expect(router.taker == .voice)
        router.failed()

        router.formWent()
        bench.app.chromeFrames[SqueezeRouter.formChrome] = nil
        #expect(router.windowHandlerIsOn && !router.formHandlerIsOn)
        bench.end()
    }

    @Test func aFieldsHoverIsAFieldsOnlyOverTheFormatPanel() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        let controls = CGRect(x: 20, y: 700, width: 200, height: 50)
        bench.app.chromeFrames["view controls"] = controls
        scrubber.hovered = field(on: bench)
        router.began(at: CGPoint(x: controls.midX, y: controls.midY), azimuth: nil, roll: nil)
        #expect(scrubber.target == nil && scrubber.hovered == nil)
        router.ended()

        bench.app.chromeFrames["format"] = nil
        bench.app.chromeFrames["panel sheet"] = CGRect(x: 0, y: 400, width: 800, height: 400)
        scrubber.hovered = ScrubbedField(10).target("W", at: .zero, range: 0...100)
        router.began(at: CGPoint(x: 100, y: 500), azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target?.label == "W")
        router.ended()
        scrubber.end()

        scrubber.hovered = ZoomStops.target(frame: controls, current: { 1 }, zoom: { _ in })
        router.began(at: CGPoint(x: controls.midX, y: controls.midY), azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target?.owner == .zoom)
        router.ended()
        scrubber.end()
        bench.end()
    }

    @Test func theSystemsSqueezeSettingKeepsTheRulersAwayToo() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        bench.pencil.squeezeIsOff = { true }
        scrubber.hovered = field(on: bench)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target == nil)
        #expect(router.taker == .nobody)
        router.ended()
        scrubber.begin(field(on: bench))
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target != nil)
        router.ended()
        scrubber.end()
        bench.end()
    }

    @Test func aSqueezeWhoseEndWasLostIsOverOnceItsStartsStop() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        router.clock = { [unowned bench] in bench.now }
        let scrubber = bench.app.scrubber
        scrubber.hovered = field(on: bench)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target?.label == "W")
        bench.now += .seconds(1)
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target?.label == "W")
        bench.now += SqueezeRouter.longestSqueeze
        router.began(at: overField, azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target == nil)
        #expect(router.taker == .ruler)
        router.ended()
        bench.end()
    }

    @Test func aSqueezeHeldOnIsOneSqueezeHoweverLong() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        router.clock = { [unowned bench] in bench.now }
        let scrubber = bench.app.scrubber
        scrubber.hovered = field(on: bench)
        for _ in 0..<200 {
            router.began(at: overField, azimuth: nil, roll: .degrees(0))
            bench.now += .milliseconds(500)
        }
        #expect(scrubber.target?.label == "W")
        router.ended()
        scrubber.end()
        bench.end()
    }

    @Test func inANarrowWindowThePanelsSheetHasTheSqueeze() {
        let bench = Bench()
        let router = bench.app.squeezeRouter
        bench.app.isInspectorOpen = true
        #expect(!bench.app.panelIsASheet)
        #expect(router.windowHandlerIsOn && !router.sheetHandlerIsOn)
        bench.app.isCompactSizeClass = true
        #expect(bench.app.panelIsASheet)
        #expect(!router.windowHandlerIsOn && router.sheetHandlerIsOn)
        bench.app.isInspectorOpen = false
        bench.app.isLayersOpen = true
        #expect(bench.app.panelIsASheet && router.sheetHandlerIsOn)
        bench.app.isLayersOpen = false
        #expect(!bench.app.panelIsASheet)
        #expect(router.windowHandlerIsOn && !router.sheetHandlerIsOn)
        bench.app.isInspectorOpen = true
        bench.app.squeezesToTalk = false
        #expect(!router.windowHandlerIsOn && !router.sheetHandlerIsOn)
        bench.end()
    }

    @Test func aSqueezeInThePanelsSheetIsInWindowPoints() {
        #expect(SqueezeRouter.windowPoint(CGPoint(x: 100, y: 40), offsetBy: CGPoint(x: 10, y: 500)) == CGPoint(x: 110, y: 540))
        #expect(SqueezeRouter.windowPoint(nil, offsetBy: CGPoint(x: 10, y: 500)) == nil)

        let bench = Bench()
        let router = bench.app.squeezeRouter
        let scrubber = bench.app.scrubber
        #expect(router.sheetOrigin == .zero)
        bench.app.chromeFrames["panel sheet"] = CGRect(x: 0, y: 500, width: 800, height: 400)
        #expect(router.sheetOrigin == CGPoint(x: 0, y: 500))
        scrubber.hovered = ScrubbedField(10).target("W", at: .zero, range: 0...100)
        router.began(at: SqueezeRouter.windowPoint(CGPoint(x: 100, y: 40), offsetBy: router.sheetOrigin), azimuth: nil, roll: .degrees(0))
        #expect(scrubber.target?.label == "W")
        router.ended()
        scrubber.end()
        bench.end()
    }
}

@Suite("What a screen's field sends and shows", .serialized)
@MainActor
struct ScreenEditorTests {
    private func addProfile(to bench: Bench) -> TreeScreen.ID {
        bench.app.store.addFreeScreen([], name: "Profile", origin: CGPoint(x: 4600, y: 4000), scale: 0.6)
    }

    @Test func aChangeShowsItsStepThenItsReplyThenClears() async throws {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        let screen = bench.screen
        bench.runner.holds = true
        #expect(await editor.send("make it dark", to: screen))
        let call = try #require(bench.pencil.call)
        call.captionTimes = (done: .milliseconds(100), problem: .milliseconds(100))
        #expect(editor.isBusy(for: screen))
        guard case .working = editor.progress(for: screen) else {
            Issue.record("a change just sent is on its way")
            return
        }
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        #expect(bench.runner.targets == [.screenEdit(screen)])
        call.showStep("Restyling…")
        #expect(editor.progress(for: screen) == .working("Restyling…"))
        #expect(editor.line(for: screen) == .working("Restyling…"))
        bench.runner.outcomes = [VoiceOutcome(lines: ["Restyled the screen."])]
        bench.runner.holds = false
        #expect(await until { editor.progress(for: screen) == .done("Restyled the screen.") })
        #expect(editor.line(for: screen) == .reply("Restyled the screen."))
        #expect(!editor.isBusy(for: screen))
        #expect(await until { editor.progress(for: screen) == .over })
        #expect(editor.line(for: screen) == nil)
        bench.end()
    }

    @Test func aBlankChangeSendsNothing() async {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        #expect(await !editor.send("  ", to: bench.screen))
        #expect(await !editor.send("\n", to: bench.screen))
        #expect(bench.runner.commands.isEmpty && bench.pencil.call == nil)
        #expect(editor.progress(for: bench.screen) == .over)
    }

    @Test func aSecondChangeToTheSameScreenWaitsForTheFirst() async {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        bench.runner.holds = true
        #expect(await editor.send("make it dark", to: bench.screen))
        #expect(await !editor.send("make it light", to: bench.screen))
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.commands.count == 1 && bench.pencil.call?.queuedCount == 0)
        bench.runner.holds = false
        #expect(await until { !editor.isBusy(for: bench.screen) })
        #expect(await editor.send("make it light", to: bench.screen))
        #expect(await eventually { bench.runner.commands == ["make it dark", "make it light"] })
        bench.end()
    }

    @Test func aChangeStillBeingSentKeepsItsScreenBusy() async {
        let runner = SlowWarmingRunner()
        let bench = Bench(runner: runner)
        let editor = ScreenEditor(model: bench.app)
        let first = Task { await editor.send("make it dark", to: bench.screen) }
        #expect(await until { editor.isBusy(for: bench.screen) })
        #expect(editor.progress(for: bench.screen) == .working(nil))
        #expect(editor.line(for: bench.screen) == .working(ScreenEditor.noStepYet))
        #expect(await !editor.send("make it light", to: bench.screen))
        runner.holdsWarmUp = false
        #expect(await first.value)
        #expect(await eventually { runner.commands == ["make it dark"] })
        bench.end()
    }

    @Test func changesToTwoScreensAreFollowedApart() async {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        let second = addProfile(to: bench)
        bench.runner.holds = true
        #expect(await editor.send("make it dark", to: bench.screen))
        #expect(editor.progress(for: second) == .over)
        #expect(editor.isBusy(for: bench.screen) && !editor.isBusy(for: second))
        #expect(await editor.send("make it light", to: second))
        #expect(editor.isBusy(for: second))
        #expect(editor.line(for: second) == .working(ScreenEditor.noStepYet))
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        bench.pencil.call?.showStep("Restyling…")
        #expect(editor.progress(for: bench.screen) == .working("Restyling…"))
        #expect(editor.progress(for: second) == .working(nil))
        bench.runner.holds = false
        #expect(await eventually { bench.runner.targets == [.screenEdit(bench.screen), .screenEdit(second)] })
        bench.end()
    }

    @Test func theFieldSaysWhyWhenNoModelCanBeAsked() async {
        let bench = Bench(readiness: .unavailable("Turn on Apple Intelligence."))
        let editor = ScreenEditor(model: bench.app)
        #expect(editor.whyUnavailable() == "Turn on Apple Intelligence.")
        #expect(await !editor.send("make it dark", to: bench.screen))
        #expect(bench.pencil.call == nil && bench.runner.commands.isEmpty)
        #expect(editor.progress(for: bench.screen) == .over)
        let ready = Bench()
        #expect(ScreenEditor(model: ready.app).whyUnavailable() == nil)
    }

    @Test func aGoneScreenOrAClosedDesignTakesNoChange() async {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        let second = addProfile(to: bench)
        bench.app.store.deleteScreen(second)
        #expect(await !editor.send("make it dark", to: second))
        bench.app.close()
        #expect(await !editor.send("make it dark", to: bench.screen))
        #expect(bench.pencil.call == nil && bench.runner.commands.isEmpty)
    }

    @Test func aChangesStepStaysWhileWordsAreHeard() async throws {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        bench.runner.holds = true
        #expect(await editor.send("make it dark", to: bench.screen))
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        bench.pencil.call?.showStep("Restyling…")
        #expect(await bench.toggle())
        #expect(await bench.hear("make the title"))
        #expect(editor.progress(for: bench.screen) == .working("Restyling…"))
        #expect(editor.line(for: bench.screen) == .working("Restyling…"))
        bench.pencil.tapBubble()
        bench.end()
    }

    @Test func eachChangeKeepsItsOwnReply() async throws {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        let second = addProfile(to: bench)
        bench.runner.holds = true
        #expect(await editor.send("make it dark", to: bench.screen))
        let call = try #require(bench.pencil.call)
        call.captionTimes = (done: .seconds(1), problem: .seconds(1))
        #expect(await editor.send("make it light", to: second))
        bench.runner.outcomes = [VoiceOutcome(lines: ["Restyled Login."]), VoiceOutcome(problem: "No connection.")]
        bench.runner.holds = false
        #expect(await until { editor.progress(for: second) == .problem("No connection.") })
        #expect(editor.line(for: second) == .problem("No connection."))
        #expect(editor.progress(for: bench.screen) == .done("Restyled Login."))
        #expect(await until { editor.progress(for: bench.screen) == .over && editor.progress(for: second) == .over })
        bench.end()
    }

    @Test func aChangeIsFollowedOnTheCallItWasSentOn() async throws {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        let second = addProfile(to: bench)
        #expect(await editor.send("make it dark", to: bench.screen))
        let call = try #require(bench.pencil.call)
        call.captionTimes = (done: .seconds(30), problem: .seconds(30))
        #expect(await until { editor.progress(for: bench.screen) == .done("Done") })
        call.end()
        #expect(editor.progress(for: bench.screen) == .over)
        bench.runner.holds = true
        #expect(await editor.send("make it light", to: second))
        #expect(bench.pencil.call !== call)
        #expect(editor.isBusy(for: second))
        #expect(editor.progress(for: bench.screen) == .over)
        bench.end()
    }

    @Test func aSendCancelledByItsFieldStillWaitsItsTurn() async {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        #expect(await bench.hold())
        #expect(bench.pencil.call?.settling.isEmpty == false)
        let typed = Task { await editor.send("make it red", to: bench.screen) }
        try? await Task.sleep(for: .milliseconds(50))
        typed.cancel()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(bench.runner.commands.isEmpty)
        bench.routes[0].send(.command("make it blue"))
        #expect(await eventually { bench.runner.commands == ["make it blue", "make it red"] })
        #expect(await typed.value)
        bench.end()
    }

    @Test func aDraftOutlivesItsField() {
        let bench = Bench()
        let editor = bench.app.screenEditor
        let profile = addProfile(to: bench)
        #expect(editor.draft(for: bench.screen).text.isEmpty)
        editor.setDraft("make the title", for: bench.screen)
        bench.app.selection = .screen(profile)
        editor.setDraft("add a photo", for: profile)
        bench.app.selection = .screen(bench.screen)
        #expect(editor.draft(for: bench.screen).text == "make the title")
        #expect(editor.draft(for: profile).text == "add a photo")
        editor.setDraft("", for: profile)
        #expect(editor.draft(for: profile) == ScreenEditor.Draft())
    }

    @Test func aDraftIsSentFromTheEditor() async {
        let unavailable = Bench(readiness: .unavailable("Turn on Apple Intelligence."))
        let refused = unavailable.app.screenEditor
        refused.setDraft("make it dark ", for: unavailable.screen)
        let sending = refused.sendDraft(for: unavailable.screen)
        #expect(refused.draft(for: unavailable.screen).text.isEmpty && refused.draft(for: unavailable.screen).isSending)
        #expect(await sending?.value == false)
        #expect(refused.draft(for: unavailable.screen) == ScreenEditor.Draft(text: "make it dark "))

        let bench = Bench()
        let editor = bench.app.screenEditor
        editor.setDraft("make it dark", for: bench.screen)
        let sent = editor.sendDraft(for: bench.screen)
        #expect(await sent?.value == true)
        #expect(editor.draft(for: bench.screen) == ScreenEditor.Draft())
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        editor.setDraft("  ", for: bench.screen)
        #expect(editor.sendDraft(for: bench.screen) == nil)
        #expect(editor.draft(for: bench.screen) == ScreenEditor.Draft())
        bench.end()
    }

    @Test func theDesignHasOneScreenEditor() {
        let bench = Bench()
        let first = bench.app.screenEditor
        #expect(bench.app.screenEditor === first)
    }
}

@MainActor
struct ScreenEditFieldTests {
    @Test func aChangeThatCouldNotBeSentIsPutBack() async throws {
        let bench = Bench(readiness: .unavailable("Turn on Apple Intelligence."))
        let editor = ScreenEditor(model: bench.app)
        var draft = ScreenEditor.Draft()
        draft.text = "make it dark "
        let taken = draft.takeForSending()
        let words = try #require(taken)
        #expect(words == "make it dark")
        #expect(draft.text.isEmpty && draft.isSending)
        draft.sendEnded(await editor.send(words, to: bench.screen))
        #expect(draft.text == "make it dark " && !draft.isSending)
    }

    @Test func aChangeSentLeavesTheFieldClear() async throws {
        let bench = Bench()
        let editor = ScreenEditor(model: bench.app)
        var draft = ScreenEditor.Draft()
        draft.text = "make it dark"
        let taken = draft.takeForSending()
        let words = try #require(taken)
        draft.sendEnded(await editor.send(words, to: bench.screen))
        #expect(draft.text.isEmpty && !draft.isSending)
        #expect(await eventually { bench.runner.commands == ["make it dark"] })
        bench.end()
    }

    @Test func blankWordsAreNotSent() {
        var draft = ScreenEditor.Draft()
        draft.text = "  \n"
        let taken = draft.takeForSending()
        #expect(taken == nil)
        #expect(draft.text.isEmpty && !draft.isSending)
    }

    @Test func wordsTypedSinceStay() {
        var draft = ScreenEditor.Draft()
        draft.text = "make it dark"
        let taken = draft.takeForSending()
        #expect(taken == "make it dark")
        draft.text = "make it light"
        draft.sendEnded(false)
        #expect(draft.text == "make it light")
    }
}
