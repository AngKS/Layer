import CoreGraphics
import Foundation
@testable import Layer
import Testing

@MainActor
@Suite struct SketchConversionBudgetTests {
    private static let fixtures: [SketchFixture] = {
        guard let resources = Bundle(for: BundleMarker.self).resourceURL,
              let loaded = try? SketchFixtureCorpus.load(from: resources) else { return [] }
        return loaded
    }()

    private static func intent(_ frame: CGRect) -> LayerNode.SketchIntent {
        LayerNode.SketchIntent(sketched: frame, on: DeviceFrame.iPhone.size, margin: DeviceFrame.iPhone.margin,
                               confidence: 1, decidedBy: .rules)
    }

    private static func sketched(_ kind: ElementKind, _ words: String = "") -> LayerNode {
        var node = LayerNode(kind: kind)
        node.content.text = words
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        return node
    }

    private static func sketchedScreen(_ name: String, at origin: CGPoint) -> TreeScreen {
        var screen = TreeScreen(name: name, origin: origin, scale: 1, deviceID: nil)
        screen.root.children = (0..<25).map { index in
            var row = LayerNode(kind: .group)
            row.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: 8, alignment: .center))
            row.frame = CGRect(x: 20, y: 20 + 30 * CGFloat(index), width: 0, height: 0)
            row.width = LayerNode.Sizing(.fit)
            row.height = LayerNode.Sizing(.fit)
            row.children = [sketched(.text, "Label \(index)"), sketched(.body, "What setting \(index) does"),
                            sketched(.toggle), sketched(.divider)]
            return row
        }
        return screen
    }

    private static func makeModel(screens count: Int, loose: Bool = false) -> (model: AppModel, screens: [TreeScreen], undo: UndoManager) {
        var tree = TreeContent()
        tree.screens = (0..<count).map { sketchedScreen("Settings \($0 + 1)", at: CGPoint(x: 500 * CGFloat($0), y: 0)) }
        TreeRules.apply(to: &tree, after: nil)
        for screen in tree.screens.indices {
            for row in tree.screens[screen].root.children.indices {
                let origin = tree.screens[screen].root.children[row].frame.origin
                for leaf in tree.screens[screen].root.children[row].children.indices {
                    let frame = tree.screens[screen].root.children[row].children[leaf].frame
                    tree.screens[screen].root.children[row].children[leaf].sketch =
                        intent(frame.offsetBy(dx: origin.x, dy: origin.y))
                }
            }
        }
        if loose {
            for screen in tree.screens.indices {
                tree.screens[screen].root.children = tree.screens[screen].root.children.flatMap { row in
                    row.children.map { leaf in
                        var leaf = leaf
                        leaf.frame = leaf.frame.offsetBy(dx: row.frame.minX, dy: row.frame.minY)
                        (leaf.width, leaf.height) = (LayerNode.Sizing(.fixed), LayerNode.Sizing(.fixed))
                        return leaf
                    }
                }
            }
            TreeRules.apply(to: &tree, after: nil)
        }
        let model = AppModel(document: LayerDocument(file: DesignFile(content: tree)))
        let undo = UndoManager()
        undo.groupsByEvent = false
        model.store.undoManager = undo
        return (model, model.store.tree.screens, undo)
    }

    private struct Timed {
        var id: UUID?
        var total: Duration
        var pass: Duration
    }

    private static func convert(_ strokes: [[CGPoint]], on screenID: TreeScreen.ID, in model: AppModel) -> Timed? {
        let store = model.store
        let rules = RuleInterpreter()
        let start = ContinuousClock.now
        guard let observation = SketchAnalyzer.observe(SketchSamples.strokes(strokes)),
              let screen = store.treeScreen(screenID), let device = store.device(of: screenID) else { return nil }
        let request = SketchRequest(
            observation: observation,
            placement: .onScreen(local: screen.placement.localRect(for: observation.bounds),
                                 existing: store.sketchNeighbours(on: screenID), size: device.size),
            strokes: strokes)
        let reading = rules.reading(for: request)
        _ = rules.isCloseCall(request)
        guard case .element(let kind) = reading else { return nil }
        let confidence = request.scoredReadings.first { $0.reading == reading }?.score ?? 0
        var pass: Duration = .zero
        let id = store.asOwnStep { () -> UUID? in
            let id = store.addSketched(kind, from: observation.bounds, confidence: confidence, decidedBy: .rules) {
                $0.adoptMarks(of: observation)
            }
            let passStart = ContinuousClock.now
            if let id { model.structurePass(over: [id]) }
            pass = ContinuousClock.now - passStart
            return id
        }
        return Timed(id: id, total: ContinuousClock.now - start, pass: pass)
    }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds) / 1e15
    }

    private static func percentiles(_ times: [Double]) -> (p50: Double, p95: Double) {
        let sorted = times.sorted()
        return (sorted[sorted.count / 2], sorted[Int((Double(sorted.count) * 0.95).rounded(.up)) - 1])
    }

    private static func meets(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX <= b.maxX && b.minX <= a.maxX && a.minY <= b.maxY && b.minY <= a.maxY
    }

    private static func containers(in node: LayerNode) -> [UUID] {
        guard node.isContainer else { return [] }
        return [node.id] + node.children.flatMap(containers)
    }

    private struct Measured {
        var p95s: [Double]
        var landed: Int
        var neighbourhoods: [Int]
    }

    private static func measureReadings(_ name: String = "", on screen: TreeScreen, in model: AppModel,
                                        undo: UndoManager) throws -> Measured {
        let onScreen = fixtures.filter { $0.placementKind == .onScreen }
        let label = name.isEmpty ? "" : " \(name)"
        var measured = Measured(p95s: [], landed: 0, neighbourhoods: [])
        for attempt in 1...3 {
            var readings: [Double] = [], passes: [Double] = []
            measured.landed = 0
            measured.neighbourhoods = []
            for fixture in onScreen {
                let looked = StructureInference.neighbourhoodSizes(of: screen.root.id).count
                guard let timed = convert(fixture.strokePaths, on: screen.id, in: model) else { continue }
                readings.append(milliseconds(timed.total))
                passes.append(milliseconds(timed.pass))
                let sizes = StructureInference.neighbourhoodSizes(of: screen.root.id)
                if sizes.count > looked, let size = sizes.last { measured.neighbourhoods.append(size) }
                guard timed.id != nil else { continue }
                measured.landed += 1
                undo.undo()
                model.dismissStructureOffer()
                model.builtStructures = [:]
            }
            try #require(!readings.isEmpty)
            let reading = percentiles(readings), pass = percentiles(passes)
            print(String(format: "BENCH sketch reading%@ p50=%.3f p95=%.3f max=%.3f n=%d attempt=%d",
                         label, reading.p50, reading.p95, readings.max() ?? 0, readings.count, attempt))
            print(String(format: "BENCH structure pass%@ p50=%.3f p95=%.3f max=%.3f n=%d attempt=%d",
                         label, pass.p50, pass.p95, passes.max() ?? 0, passes.count, attempt))
            measured.p95s.append(reading.p95)
            if reading.p95 < 100 { break }
        }
        return measured
    }

    @Test func aReadingLandsWithinBudget() throws {
        try #require(Self.fixtures.count == 156, "the sketch corpus")
        let (model, screens, undo) = Self.makeModel(screens: 1)
        let screen = try #require(screens.first)
        let before = model.store.tree
        try #require(before.screens[0].root.children.flatMap(\.children).count(where: { $0.sketch != nil }) == 100)

        let measured = try Self.measureReadings(on: screen, in: model, undo: undo)
        #expect(measured.landed >= 100, "readings that became a thing on the screen: \(measured.landed)")
        #expect(measured.p95s.contains { $0 < 100 }, "p95 per attempt: \(measured.p95s) ms")
        #expect(model.store.tree == before, "each reading was one step, and undone")
    }

    @Test func aReadingWhosePassTakesInTheWholeScreenLandsWithinBudget() throws {
        try #require(Self.fixtures.count == 156, "the sketch corpus")
        let (model, screens, undo) = Self.makeModel(screens: 1, loose: true)
        let screen = try #require(screens.first)
        let before = model.store.tree
        try #require(screen.root.children.count == 100 && screen.root.children.allSatisfy { !$0.isContainer && $0.isArrangeable })

        let measured = try Self.measureReadings("loose", on: screen, in: model, undo: undo)
        let neighbourhoods = measured.neighbourhoods.sorted()
        #expect(measured.landed >= 100, "readings that became a thing on the screen: \(measured.landed)")
        #expect(neighbourhoods.count == measured.landed, "the pass ran in the root for every reading")
        #expect(neighbourhoods.isEmpty ? false : neighbourhoods[neighbourhoods.count / 2] > 90,
                "the pass took in most of the root for most readings: \(neighbourhoods)")
        #expect(measured.p95s.contains { $0 < 100 }, "p95 per attempt: \(measured.p95s) ms")
        #expect(model.store.tree == before, "each reading was one step, and undone")
    }

    @Test func thePassLooksOnlyAtTheReceivingContainer() throws {
        let (model, screens, _) = Self.makeModel(screens: 2)
        let store = model.store
        let (a, b) = (screens[0], screens[1])
        let containersA = Self.containers(in: a.root), containersB = Self.containers(in: b.root)
        #expect(containersA.count == 26 && containersB.count == 26, "each root and its 25 rows")
        let looked = StructureInference.neighbourhoodSizes(of: a.root.id).count
        let laidOut = Dictionary(uniqueKeysWithValues: (containersA + containersB).map { ($0, LayoutEngine.timesLaidOut($0)) })

        let timed = try #require(Self.convert(try StrokeScript.parse("box 20 785 100 60 8; cross 20 785 100 60"), on: a.id, in: model))
        let id = try #require(timed.id)
        #expect(store.index[id]?.parent == a.root.id, "it landed on A's root, below the rows")

        let sizes = StructureInference.neighbourhoodSizes(of: a.root.id)
        #expect(sizes.count == looked + 1, "the pass looked at A's root once")
        let root = try #require(store.treeScreen(a.id)?.root)
        let frame = try #require(root.children.first { $0.id == id }?.frame)
        let reach = StructureConventions.reach
        let withinReach = root.children.count { $0.id != id && Self.meets($0.frame.insetBy(dx: -reach, dy: -reach), frame) }
        #expect(withinReach >= 2, "the last two rows are within reach")
        #expect((sizes.last ?? .max) <= withinReach + 1, "neighbourhood \(sizes.last ?? -1), within reach \(withinReach)")

        func rise(_ container: UUID) -> Int { LayoutEngine.timesLaidOut(container) - (laidOut[container] ?? 0) }
        #expect(rise(a.root.id) >= 1, "A's root, which received it, was laid out")
        let built = Set(Self.containers(in: root)).subtracting(containersA)
        for container in containersA where container != a.root.id && !built.contains(container) {
            #expect(rise(container) == 0, "a row on A was laid out")
        }
        for container in containersB {
            #expect(rise(container) == 0, "a container on B was laid out")
        }
    }
}

private final class BundleMarker {}
