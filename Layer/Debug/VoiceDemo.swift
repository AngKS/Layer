#if DEBUG
import CoreGraphics
import Foundation

@MainActor
enum VoiceDemo {
    struct Line: Equatable {
        var spoken: String
        var result: String
    }

    static func lines(from script: String) -> [Line] {
        script.split(separator: ";").compactMap { part in
            let sides = part.components(separatedBy: "=>").map { $0.trimmingCharacters(in: .whitespaces) }
            guard sides.count == 2, !sides[0].isEmpty else { return nil }
            return Line(spoken: sides[0], result: sides[1])
        }
    }

    static func steps(from result: String) -> [ScriptedLanguageModel.Step]? {
        var steps: [ScriptedLanguageModel.Step] = []
        for written in result.components(separatedBy: "&&") {
            let parts = written.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1).map(String.init)
            guard let tool = parts.first, VoiceTools.step(for: tool) != VoiceTools.step(for: "") else { return nil }
            let rest = parts.count > 1 ? parts[1] : ""
            let keys = rest.matches(of: /(\w+)=/)
            var arguments: [String: String] = [:]
            for (index, key) in keys.enumerated() {
                let end = index + 1 < keys.count ? keys[index + 1].range.lowerBound : rest.endIndex
                arguments[String(key.1)] = rest[key.range.upperBound..<end].trimmingCharacters(in: .whitespaces)
            }
            let json = (try? JSONSerialization.data(withJSONObject: arguments, options: .sortedKeys)).map { String(decoding: $0, as: UTF8.self) }
            steps.append(ScriptedLanguageModel.Step(tool: tool, arguments: json ?? "{}"))
        }
        return steps.isEmpty ? nil : steps
    }

    static func runIfRequested(on model: AppModel) async {
        let defaults = UserDefaults.standard
        if let script = defaults.string(forKey: "LayerPencilDemo") {
            await PencilDemo.run(script, on: model)
            return
        }
        if let script = defaults.string(forKey: "LayerScreenEditDemo") {
            await ScreenEditDemo.run(script, on: model)
            return
        }
        guard let script = defaults.string(forKey: "LayerVoiceDemo") else { return }
        let freeze = defaults.string(forKey: "LayerVoiceDemoFreeze")
        prepareCanvas(of: model)

        let lines = lines(from: script)
        let route = DemoRoute(lines: lines, freeze: freeze) { [weak model] in model?.voice?.phase == .working }
        let runner = runner(for: lines, freeze: freeze, model: model) { [weak model] step in model?.voice?.showStep(step) }
        await model.startVoiceCall(route: route, runner: runner)
        if freeze == "done" || freeze == "problem" {
            model.voice?.captionTimes = (done: .seconds(3600), problem: .seconds(3600))
        }
    }

    static func prepareCanvas(of model: AppModel) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "LayerVoiceDemoDark") != nil {
            let isDark = defaults.bool(forKey: "LayerVoiceDemoDark")
            model.store.updateCanvas { $0.background = isDark ? CanvasSettings.backgrounds.last : nil }
        }
        if defaults.string(forKey: "LayerVoiceDemoDesign") == "login", model.store.tree.screens.isEmpty {
            addLoginScreen(to: model)
        }
    }

    static func runner(for lines: [Line], freeze: String?, model: AppModel, step: @escaping @MainActor (String) -> Void) -> any VoiceCommandRunner {
        var toolScript: [String: [ScriptedLanguageModel.Step]] = [:]
        for line in lines {
            if let steps = steps(from: line.result) { toolScript[line.spoken.lowercased()] = steps }
        }
        return toolScript.isEmpty
            ? DemoRunner(lines: lines, freeze: freeze, step: step)
            : VoiceAgent(model: model, testModel: ScriptedLanguageModel(script: toolScript))
    }

    private static func addLoginScreen(to model: AppModel) {
        let device = DeviceFrame.iPhone
        let placement = DesignActions.placementForNewScreen(device, in: model)
        func leaf(_ kind: ElementKind, _ frame: CGRect, _ text: String) -> LayerNode {
            var node = LayerNode(kind: kind)
            node.frame = frame
            node.content.text = text
            node.style.tint = Theme.accent
            return node
        }
        var root = LayerNode(kind: .group)
        root.children = [
            leaf(.title, CGRect(x: 20, y: 75, width: 353, height: 41), "Welcome back"),
            leaf(.button, CGRect(x: 20, y: 420, width: 353, height: 50), "Sign in"),
            leaf(.image, CGRect(x: 20, y: 500, width: 200, height: 200), ""),
        ]
        model.store.addScreen(TreeScreen(name: "Login", origin: placement.origin, scale: placement.scale, deviceID: nil, root: root))
        model.ink?.zoomToFit()
    }
}

@MainActor
enum PencilDemo {
    struct Squeeze: Equatable {
        var point: CGPoint
        var azimuth: Double?
        var toggles: Bool
        var line: VoiceDemo.Line
    }

    static func squeeze(from script: String) -> Squeeze? {
        let sides = script.components(separatedBy: "=>").map { $0.trimmingCharacters(in: .whitespaces) }
        guard sides.count == 3, !sides[1].isEmpty else { return nil }
        let fields = sides[0].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard fields.count == 4, let x = Double(fields[0]), let y = Double(fields[1]),
              fields[3] == "hold" || fields[3] == "toggle" else { return nil }
        let azimuth = Double(fields[2])
        guard azimuth != nil || fields[2] == "-" else { return nil }
        return Squeeze(point: CGPoint(x: x, y: y), azimuth: azimuth, toggles: fields[3] == "toggle", line: VoiceDemo.Line(spoken: sides[1], result: sides[2]))
    }

    static func run(_ script: String, on model: AppModel) async {
        guard let squeeze = squeeze(from: script) else {
            VoiceLog.log.error("pencil demo: couldn't read the script")
            return
        }
        let defaults = UserDefaults.standard
        let freeze = defaults.string(forKey: "LayerVoiceDemoFreeze")
        defaults.set(defaults.object(forKey: "LayerPencilDemoWords") as? Bool ?? true, forKey: "pencilVoice.showsWords")
        VoiceDemo.prepareCanvas(of: model)

        let lines = [squeeze.line]
        let pencil = model.pencilVoice
        pencil.script(
            route: { DemoRoute(lines: lines, freeze: freeze, endsWhenTold: true, isBusy: { false }) },
            runner: { model in
                VoiceDemo.runner(for: lines, freeze: freeze, model: model) { [weak model] step in model?.pencilVoice.call?.showStep(step) }
            }
        )
        pencil.readiness = { .ready }
        pencil.squeezeIsOff = { false }
        if freeze == "problem" { pencil.problemTime = .seconds(3600) }
        model.tool = .select

        for _ in 0..<100 where model.canvasSize == .zero || model.topBarBottom == 0 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .seconds(1))
        if !model.store.tree.screens.isEmpty { model.ink?.zoomToFit() }
        try? await Task.sleep(for: .milliseconds(500))

        pencil.hovered()
        if freeze == "done" || freeze == "problem" {
            pencil.call?.captionTimes = (done: .seconds(3600), problem: .seconds(3600))
        }
        try? await Task.sleep(for: .seconds(1))

        pencil.squeezeBegan(at: squeeze.point, azimuth: squeeze.azimuth.map { .degrees($0) })
        if pencil.bubble == nil {
            VoiceLog.log.error("pencil demo: the squeeze opened nothing, over the bar or the chrome, or with Squeeze to Talk off?")
            return
        }
        if squeeze.toggles {
            try? await Task.sleep(for: .milliseconds(200))
            pencil.squeezeEnded()
        }
        for _ in 0..<100 where pencil.call?.caption?.text != squeeze.line.spoken {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .milliseconds(800))
        if freeze == "listening" { return }

        if squeeze.toggles {
            pencil.squeezeBegan(at: nil, azimuth: nil)
            try? await Task.sleep(for: .milliseconds(200))
        }
        pencil.squeezeEnded()
    }
}

@MainActor
enum ScreenEditDemo {
    static func run(_ script: String, on model: AppModel) async {
        let lines = VoiceDemo.lines(from: script)
        guard !lines.isEmpty else {
            VoiceLog.log.error("screen edit demo: couldn't read the script")
            return
        }
        let unavailable = UserDefaults.standard.string(forKey: "LayerScreenEditDemoUnavailable")
        let freeze = UserDefaults.standard.string(forKey: "LayerVoiceDemoFreeze")
        VoiceDemo.prepareCanvas(of: model)

        let pencil = model.pencilVoice
        pencil.script(
            route: { DemoRoute(lines: lines, freeze: nil, endsWhenTold: true, isBusy: { false }) },
            runner: { model in
                VoiceDemo.runner(for: lines, freeze: freeze, model: model) { [weak model] step in model?.pencilVoice.call?.showStep(step) }
            }
        )
        if let unavailable {
            pencil.readiness = { .unavailable(unavailable) }
        } else {
            pencil.readiness = { .ready }
        }
        model.tool = .select

        for _ in 0..<100 where model.canvasSize == .zero || model.topBarBottom == 0 {
            try? await Task.sleep(for: .milliseconds(100))
        }
        try? await Task.sleep(for: .seconds(1))
        if !model.store.tree.screens.isEmpty { model.ink?.zoomToFit() }
        try? await Task.sleep(for: .milliseconds(500))

        guard let screen = model.store.tree.screens.first else {
            VoiceLog.log.error("screen edit demo: no screen to select; launch with -LayerVoiceDemoDesign login")
            return
        }
        model.selection = .screen(screen.id)
        for _ in 0..<100 where pencil.call == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        pencil.call?.captionTimes = (done: .seconds(3600), problem: .seconds(3600))
    }
}

@MainActor
private final class DemoRoute: VoiceRoute {
    let lines: [VoiceDemo.Line]
    let freeze: String?
    let isBusy: @MainActor () -> Bool
    let endsWhenTold: Bool
    private var speaking: Task<Void, Never>?
    private var continuation: AsyncStream<VoiceRouteEvent>.Continuation?
    private var heard = ""

    init(lines: [VoiceDemo.Line], freeze: String?, endsWhenTold: Bool = false, isBusy: @escaping @MainActor () -> Bool) {
        self.lines = lines
        self.freeze = freeze
        self.endsWhenTold = endsWhenTold
        self.isBusy = isBusy
    }

    func start(vocabulary: [String]) async throws -> AsyncStream<VoiceRouteEvent> {
        if endsWhenTold { return startUntilTold() }
        let (events, continuation) = AsyncStream<VoiceRouteEvent>.makeStream()
        self.continuation = continuation
        let (lines, freeze, isBusy) = (lines, freeze, isBusy)
        speaking = Task {
            let room = Task {
                var step = 0
                while !Task.isCancelled {
                    step += 1
                    let swell = (sin(Double(step) * 0.55) + 1) / 2
                    continuation.yield(.level(Float(0.15 + 0.75 * swell * Double.random(in: 0.5...1))))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
            defer { room.cancel() }
            if freeze == "listening" { return await Self.hold() }
            for line in lines {
                try? await Task.sleep(for: .milliseconds(900))
                var heard: [Substring] = []
                let words = line.spoken.split(separator: " ")
                for (index, word) in words.enumerated() {
                    heard.append(word)
                    continuation.yield(.hearing(heard.joined(separator: " ")))
                    if freeze == "hearing", index >= words.count / 2 { return await Self.hold() }
                    try? await Task.sleep(for: .milliseconds(220))
                }
                continuation.yield(.command(line.spoken))
                try? await Task.sleep(for: .milliseconds(300))
                while isBusy() {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                if freeze == "done", !line.result.hasPrefix("!") { return await Self.hold() }
                if freeze == "problem", line.result.hasPrefix("!") { return await Self.hold() }
                try? await Task.sleep(for: .milliseconds(2600))
                if Task.isCancelled { return }
            }
            await Self.hold()
        }
        return events
    }

    private func startUntilTold() -> AsyncStream<VoiceRouteEvent> {
        let (events, continuation) = AsyncStream<VoiceRouteEvent>.makeStream()
        self.continuation = continuation
        let words = lines.first?.spoken.split(separator: " ") ?? []
        speaking = Task { [weak self] in
            let room = Task {
                var step = 0
                while !Task.isCancelled {
                    step += 1
                    let swell = (sin(Double(step) * 0.55) + 1) / 2
                    continuation.yield(.level(Float(0.15 + 0.75 * swell * Double.random(in: 0.5...1))))
                    try? await Task.sleep(for: .milliseconds(50))
                }
            }
            defer { room.cancel() }
            try? await Task.sleep(for: .milliseconds(500))
            for index in words.indices {
                guard !Task.isCancelled else { return }
                let heard = words[...index].joined(separator: " ")
                self?.heard = heard
                continuation.yield(.hearing(heard))
                try? await Task.sleep(for: .milliseconds(220))
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let heard = self?.heard, !heard.isEmpty else { continue }
                continuation.yield(.hearing(heard))
            }
        }
        return events
    }

    func finish() {
        guard endsWhenTold else { return }
        speaking?.cancel()
        continuation?.yield(heard.isEmpty ? .nothingHeard : .command(heard))
    }

    func stop() {
        speaking?.cancel()
        continuation?.finish()
    }

    private static func hold() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }
}

@MainActor
private final class DemoRunner: VoiceCommandRunner {
    let lines: [VoiceDemo.Line]
    let freeze: String?
    let step: @MainActor (String) -> Void

    init(lines: [VoiceDemo.Line], freeze: String?, step: @escaping @MainActor (String) -> Void) {
        self.lines = lines
        self.freeze = freeze
        self.step = step
    }

    func run(_ command: String) async -> VoiceOutcome {
        try? await Task.sleep(for: .milliseconds(700))
        step("Restyling…")
        while freeze == "working", !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(200))
        }
        try? await Task.sleep(for: .milliseconds(1100))
        if Task.isCancelled { return VoiceOutcome(wasCancelled: true) }
        let result = lines.first { $0.spoken == command }?.result ?? "Done"
        return result.hasPrefix("!")
            ? VoiceOutcome(problem: String(result.dropFirst()))
            : VoiceOutcome(lines: [result])
    }
}
#endif
