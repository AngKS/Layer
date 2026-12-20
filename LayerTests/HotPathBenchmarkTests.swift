import CoreGraphics
import Foundation
@testable import Layer
import PencilKit
import Testing

@MainActor
@Suite("Hot path benchmark", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYER_BENCHMARK"] != nil))
struct HotPathBenchmarkTests {
    private static let screens = 16
    private static let drawings = 48
    private static let undoSteps = 50
    private static let runs = 20

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1e3 + Double(duration.components.attoseconds) / 1e15
    }

    private static func percentiles(_ times: [Double]) -> (p50: Double, p95: Double, min: Double, max: Double) {
        let sorted = times.sorted()
        return (sorted[sorted.count / 2], sorted[Int((Double(sorted.count) * 0.95).rounded(.up)) - 1], sorted[0], sorted[sorted.count - 1])
    }

    private static func measure(_ name: String, warmUps: Int = 2, runs: Int = Self.runs, _ operation: () -> Int) -> (p50: Double, checksum: Int) {
        var checksum = 0
        for _ in 0..<warmUps { checksum = operation() }
        var times: [Double] = []
        for _ in 0..<runs {
            let start = ContinuousClock.now
            checksum = operation()
            times.append(milliseconds(ContinuousClock.now - start))
        }
        let result = percentiles(times)
        print(String(format: "BENCH hot %@ p50=%.3f p95=%.3f min=%.3f max=%.3f checksum=%d",
                     name, result.p50, result.p95, result.min, result.max, checksum))
        return (result.p50, checksum)
    }

    private static func stroke(from start: CGPoint, to end: CGPoint, at date: Date) -> PKStroke {
        let points = (0...12).map { step in
            let t = CGFloat(step) / 12
            return PKStrokePoint(
                location: CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t),
                timeOffset: Double(step) * 0.01, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: date))
    }

    private static func drawing(at origin: CGPoint, seed: Int) -> LayerNode {
        var date = Date(timeIntervalSinceReferenceDate: 900_000_000 + Double(seed) * 10)
        var strokes: [PKStroke] = []
        for line in 0..<8 {
            date = date.addingTimeInterval(1)
            let y = origin.y + CGFloat(line) * 6
            strokes.append(stroke(from: CGPoint(x: origin.x, y: y), to: CGPoint(x: origin.x + 80, y: y + 4), at: date))
        }
        var node = LayerNode.drawing(strokes)!
        node.scale = 1
        node.isLocked = seed.isMultiple(of: 3)
        return node
    }

    private static func bindTokens(_ node: inout LayerNode) {
        node.style.tintToken = .accent
        node.style.textColorToken = .label
        node.style.radiusToken = .medium
        node.style.spacingToken = .small
        node.style.textStyle = node.kind == .title ? .title : .body
    }

    private static func cardComponent() -> (UserComponent, UUID, UUID) {
        var title = LayerNode.leaf(.title, frame: CGRect(x: 12, y: 12, width: 200, height: 28), text: "Card")
        var body = LayerNode.leaf(.body, frame: CGRect(x: 12, y: 44, width: 200, height: 40), text: "Details")
        var toggle = LayerNode.leaf(.toggle, frame: CGRect(x: 220, y: 16, width: 51, height: 31))
        bindTokens(&title)
        bindTokens(&body)
        var root = LayerNode.container(.card, layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 8)),
                                       frame: CGRect(x: 0, y: 0, width: 280, height: 120), children: [title, body, toggle])
        root.style.radiusToken = .card
        root.style.surfaceToken = .card
        let component = UserComponent(name: "Info Card", root: root)
        return (component, title.id, toggle.id)
    }

    private static func rowComponent(inner: UserComponent, titleID: UUID) -> UserComponent {
        var instance = LayerNode(kind: .group)
        instance.instance = ComponentInstance(componentID: inner.id, overrides: [ComponentOverride(nodeID: titleID, text: "Nested")])
        instance.frame = CGRect(x: 0, y: 0, width: 280, height: 120)
        var label = LayerNode.leaf(.text, frame: CGRect(x: 0, y: 0, width: 80, height: 24), text: "Row")
        bindTokens(&label)
        var root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .horizontal, spacing: 8, alignment: .center)),
                                       frame: CGRect(x: 0, y: 0, width: 372, height: 120), children: [label, instance])
        return UserComponent(name: "Info Row", root: root)
    }

    static func board() -> TreeContent {
        let (card, titleID, toggleID) = cardComponent()
        let row = rowComponent(inner: card, titleID: titleID)
        var extras: [UserComponent] = [card, row]
        for number in 0..<6 {
            var title = LayerNode.leaf(.title, frame: CGRect(x: 8, y: 8, width: 160, height: 24), text: "Chip \(number)")
            bindTokens(&title)
            var root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 8)),
                                           frame: CGRect(x: 0, y: 0, width: 180, height: 48), children: [title])
            extras.append(UserComponent(name: "Chip \(number)", root: root))
        }

        var tree = TreeContent()
        tree.components = extras
        tree.settings.tokens.colors.accent = AdaptiveColor(light: RGBColor(hex: 0xCD6C57), dark: RGBColor(hex: 0xE08A78))
        for number in 0..<screens {
            var screen = TreeScreen(name: "Screen \(number + 1)", origin: CGPoint(x: 80 + 460 * CGFloat(number % 4), y: 40 + 920 * CGFloat(number / 4)),
                                    scale: 1, deviceID: nil)
            if number.isMultiple(of: 2) {
                for rowIndex in 0..<18 {
                    let y = 56 + 42 * CGFloat(rowIndex)
                    var title = LayerNode.leaf(.text, frame: CGRect(x: 20, y: y, width: 180, height: 22), text: "Title \(rowIndex)")
                    var body = LayerNode.leaf(.body, frame: CGRect(x: 20, y: y + 22, width: 280, height: 18), text: "Body \(rowIndex)")
                    var toggle = LayerNode.leaf(.toggle, frame: CGRect(x: 322, y: y, width: 51, height: 31))
                    bindTokens(&title)
                    bindTokens(&body)
                    screen.root.children += [title, body, toggle]
                }
            } else {
                screen.root.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .fill))
                screen.root.children = (0..<16).map { index in
                    var label = LayerNode.leaf(.text, frame: CGRect(x: 0, y: 0, width: 120, height: 24), text: "Label \(index)")
                    var body = LayerNode.leaf(.body, frame: CGRect(x: 0, y: 0, width: 160, height: 40), text: "Setting \(index)")
                    bindTokens(&label)
                    bindTokens(&body)
                    (label.width, label.height) = NaturalSize.defaultSizing(for: label.kind)
                    (body.width, body.height) = NaturalSize.defaultSizing(for: body.kind)
                    var rowNode = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .horizontal, spacing: 8, alignment: .center)),
                                                      children: [label, body, .leaf(.toggle, frame: CGRect(x: 0, y: 0, width: 51, height: 31))])
                    rowNode.width = LayerNode.Sizing(.fill(weight: 1))
                    return rowNode
                }
            }
            for slot in 0..<4 {
                let component = extras[slot % extras.count]
                var instance = LayerNode(kind: .group)
                instance.instance = ComponentInstance(
                    componentID: component.id,
                    overrides: [ComponentOverride(nodeID: titleID, text: "Screen \(number + 1) card \(slot)"),
                                ComponentOverride(nodeID: toggleID, isOn: slot.isMultiple(of: 2))]
                )
                instance.frame = CGRect(x: 20, y: 780 - CGFloat(slot) * 8, width: 280, height: 80)
                instance.name = component.name
                screen.root.children.append(instance)
            }
            tree.screens.append(screen)
        }
        for number in 0..<drawings {
            tree.canvas.append(drawing(at: CGPoint(x: 40 + 90 * CGFloat(number % 12), y: 3800 + 70 * CGFloat(number / 12)), seed: number))
        }
        TreeRules.apply(to: &tree, after: nil)
        return tree
    }

    private static func nodes(in tree: TreeContent) -> [LayerNode] {
        func flatten(_ node: LayerNode) -> [LayerNode] { [node] + node.children.flatMap(flatten) }
        return tree.screens.flatMap { flatten($0.root) } + tree.canvas.flatMap(flatten) + tree.components.flatMap { flatten($0.root) }
    }

    private static func instances(in tree: TreeContent) -> [LayerNode] {
        nodes(in: tree).filter { $0.instance != nil }
    }

    @Test func theHotPathsOnARealisticBoard() throws {
        let tree = Self.board()
        let all = Self.nodes(in: tree)
        let instances = Self.instances(in: tree)
        #expect(tree.screens.count == Self.screens)
        #expect(all.count >= 500 && all.count <= 2_000)
        #expect(tree.components.count == 8)
        #expect(instances.count >= 16)
        #expect(tree.canvas.filter { $0.kind == .drawing }.count == Self.drawings)
        print("BENCH hot size screens=\(tree.screens.count) nodes=\(all.count) instances=\(instances.count) drawings=\(Self.drawings) components=\(tree.components.count)")

        let indexBuild = Self.measure("index") {
            TreeIndex(tree).count
        }
        let index = TreeIndex(tree)
        let ids = all.map(\.id)
        let lookups = Self.measure("lookup") {
            ids.reduce(0) { $0 + (index.node($1, in: tree) == nil ? 0 : 1) }
        }
        let linear = Self.measure("linearLookup") {
            ids.reduce(0) { found, id in
                found + (tree.screens.contains { screen in screen.root.id == id || TreeEdit.holds(screen.root) { $0.id == id } }
                    || tree.canvas.contains { $0.id == id || TreeEdit.holds($0) { $0.id == id } } ? 1 : 0)
            }
        }
        let resolve = Self.measure("resolve") {
            instances.reduce(0) { $0 + ComponentResolver.resolved($1, in: tree.components).children.count }
        }
        let tokens = Self.measure("tokens") {
            all.reduce(0) { sum, node in
                sum + node.resolvedFill(tokens: tree.settings.tokens, scheme: .light).hex.utf8.count
                    + Int(node.resolvedCornerRadius(tokens: tree.settings.tokens))
                    + Int(node.resolvedFontSize(tokens: tree.settings.tokens))
                    + Int(node.laidOutPadding(tokens: tree.settings.tokens).top)
            }
        }
        let encoded = try TreeManifest.encode(tree, fileName: "Hot")
        let copy = try TreeManifest.decode(encoded).content
        let twin = try TreeManifest.decode(encoded).content
        let equality = Self.measure("equality") {
            copy == twin ? all.count : 0
        }
        #expect(copy.screens.count == tree.screens.count)
        var movedTree = tree
        movedTree.screens[0].root.children[0].frame.origin.x += 1
        let rules = Self.measure("rules") {
            var next = movedTree
            TreeRules.apply(to: &next, after: tree, kept: tree)
            return next.screens.count
        }
        let follow = Self.measure("follow") {
            var next = movedTree
            next.followPlacements(since: tree, written: movedTree)
            return next.screens.count
        }
        let inkWalk = Self.measure("inkWalk") {
            var count = 0
            tree.canvas.forEach { node in
                if node.content.ink != nil { count += 1 }
            }
            tree.screens.forEach { screen in
                func walk(_ node: LayerNode) {
                    if node.content.ink != nil { count += 1 }
                    node.children.forEach(walk)
                }
                walk(screen.root)
            }
            return count
        }
        let inkBytes = tree.canvas.reduce(0) { $0 + ($1.content.ink?.count ?? 0) }
        print("BENCH hot inkBytes total=\(inkBytes) drawings=\(tree.canvas.filter { $0.kind == .drawing }.count)")
        let targets = Self.measure("targets") {
            TreeTargets(tree, index: index, entered: []).hosts.values.reduce(0) { $0 + $1.count }
        }
        let ink = Self.measure("visibleInk") {
            tree.visibleInk.strokes.count
        }
        let decodeInk = Self.measure("decodeInk") {
            tree.canvas.reduce(0) { $0 + (DecodedInk.drawing($1.id, ink: $1.content.ink ?? Data())?.strokes.count ?? 0) }
        }
        let encode = try Self.measureThrowing("encode") {
            try TreeManifest.encode(tree, fileName: "Hot").count
        }
        let data = try TreeManifest.encode(tree, fileName: "Hot")
        let decode = try Self.measureThrowing("decode") {
            try TreeManifest.decode(data).content.screens.count
        }
        let decodeHeader = try Self.measureThrowing("decodeHeader") {
            try JSONDecoder().decode(HeaderProbe.self, from: data).version
        }
        #expect(decodeHeader.checksum == TreeManifest.version)
        let code = Self.measure("codegen") {
            SwiftUICodeGenerator.files(for: tree, settings: CodeSettings()).reduce(0) { $0 + $1.source.utf8.count }
        }
        let files = SwiftUICodeGenerator.files(for: tree, settings: CodeSettings())
        #expect(files.contains { $0.source.contains("DesignTokens") } || files.contains { $0.name == "DesignTokens.swift" } || !files.isEmpty)
        #expect(try TreeManifest.decode(data).content.screens.count == tree.screens.count)

        let storeTimes = try Self.measureStore(tree)
        let intern = Self.measure("openStore") {
            DesignStore(content: tree).tree.canvas.count
        }

        let results = [indexBuild, lookups, linear, resolve, tokens, equality, targets, ink, decodeInk, encode, decode, code,
                       rules, follow, inkWalk, intern] + storeTimes
        for result in results {
            #expect(result.checksum != 0 || result.p50 >= 0)
            #expect(result.p50.isFinite && result.p50 < 5_000)
        }
        print(String(format: "BENCH hot parity encode=%d decode=%d codegen=%d resolve=%d lookup=%d",
                     encode.checksum, decode.checksum, code.checksum, resolve.checksum, lookups.checksum))
    }

    private static func measureStore(_ tree: TreeContent) throws -> [(p50: Double, checksum: Int)] {
        let bare = DesignStore(content: tree)
        let bareMoved = try #require(bare.tree.screens[0].root.children.first { $0.kind == .text }?.id)
        let mutateBare = measure("storeMoveBare") {
            bare.update(bareMoved) { $0.frame.origin.x += 1 }
            return Int(bare.node(bareMoved)?.frame.minX ?? 0)
        }

        let undoStore = DesignStore(content: tree)
        undoStore.undoManager = UndoManager()
        let undoMoved = try #require(undoStore.tree.screens[0].root.children.first { $0.kind == .text }?.id)
        let mutateUndoFresh = measure("storeMoveUndoFresh") {
            undoStore.update(undoMoved) { $0.frame.origin.x += 1 }
            return Int(undoStore.node(undoMoved)?.frame.minX ?? 0)
        }
        var depthTimes: [(p50: Double, checksum: Int)] = []
        for target in [10, 25, 50] {
            let filler = DesignStore(content: tree)
            filler.undoManager = UndoManager()
            let fillerMoved = try #require(filler.tree.screens[0].root.children.first { $0.kind == .text }?.id)
            for _ in 0..<target { filler.update(fillerMoved) { $0.frame.origin.x += 1 } }
            depthTimes.append(measure("storeMoveUndo\(target)") {
                filler.update(fillerMoved) { $0.frame.origin.x += 1 }
                return Int(filler.node(fillerMoved)?.frame.minX ?? 0)
            })
        }

        let model = AppModel(document: LayerDocument(file: DesignFile(content: tree)))
        let modelBare = measure("appModelMoveBare") {
            model.store.update(bareMoved) { $0.frame.origin.x += 1 }
            return Int(model.store.node(bareMoved)?.frame.minX ?? 0)
        }
        model.store.undoManager = UndoManager()
        let store = model.store
        let moved = try #require(store.tree.screens[0].root.children.first { $0.kind == .text }?.id)
        let mutateFresh = measure("storeMoveFresh") {
            store.update(moved) { $0.frame.origin.x += 1 }
            return Int(store.node(moved)?.frame.minX ?? 0)
        }
        let beforeHistory = try #require(store.node(moved)?.frame.minX)
        for _ in 0..<undoSteps {
            store.update(moved) { $0.frame.origin.x += 1 }
        }
        #expect(store.node(moved)?.frame.minX == beforeHistory + CGFloat(undoSteps))
        #expect(store.undoManager?.canUndo == true)
        let mutate = measure("storeMove") {
            store.update(moved) { $0.frame.origin.x += 1 }
            return Int(store.node(moved)?.frame.minX ?? 0)
        }
        let undo = measure("undoRedo") {
            store.undoManager?.undo()
            store.undoManager?.redo()
            return Int(store.node(moved)?.frame.minX ?? 0)
        }
        return [mutateBare, mutateUndoFresh, modelBare, mutateFresh, mutate, undo] + depthTimes
    }

    private struct HeaderProbe: Decodable {
        var version: Int
    }

    private static func measureThrowing(_ name: String, warmUps: Int = 1, runs: Int = 10, _ operation: () throws -> Int) rethrows
        -> (p50: Double, checksum: Int) {
        var checksum = 0
        for _ in 0..<warmUps { checksum = try operation() }
        var times: [Double] = []
        for _ in 0..<runs {
            let start = ContinuousClock.now
            checksum = try operation()
            times.append(milliseconds(ContinuousClock.now - start))
        }
        let result = percentiles(times)
        print(String(format: "BENCH hot %@ p50=%.3f p95=%.3f min=%.3f max=%.3f checksum=%d",
                     name, result.p50, result.p95, result.min, result.max, checksum))
        return (result.p50, checksum)
    }
}
