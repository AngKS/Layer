import A2UICore
import BasicCatalog
import CoreGraphics
import Foundation
import OrderedJSON

struct A2UIImport: Sendable {
    struct Screen: Sendable {
        var surfaceID: String
        var root: LayerNode
        var name: String?
        var deviceID: String?
    }

    var screens: [Screen] = []
    var diagnostics: [A2UIDiagnostic] = []
    var work = 0
}

enum A2UIImporter {
    static let layerActionName = "layer.none"

    static let maximumGraphDepth = 50

    static let maximumJSONDepth = 64

    static let maximumPathSteps = 64

    static let maximumPathIndex = 1_000

    static let maximumDataModelValues = 50_000

    static let maximumChildRequests = 10 * TreeRules.maximumNodes

    static let maximumWordSearch = 100

    static let maximumBytes = 16_000_000

    static var tooLarge: A2UIDiagnostic {
        A2UIDiagnostic(reason: .parseFailed, message: "This is larger than \(maximumBytes / 1_000_000) MB, so it isn't read.")
    }

    static func importJSON(_ data: Data) -> A2UIImport {
        importJSON(data, tokens: .standard, trustsLayerLook: true)
    }

    static func looksLikeA2UI(_ text: String) -> Bool {
        guard let first = text.trimmingCharacters(in: .whitespacesAndNewlines).first else { return false }
        return first == "{" || first == "["
    }

    static func importJSON(_ data: Data, tokens: DesignTokens, trustsLayerLook: Bool) -> A2UIImport {
        let (items, read) = guardedMessages(from: data)
        var diagnostics = read
        let messages = parse(items, into: &diagnostics)
        var screens: [A2UIImport.Screen] = []
        var budget = ScreenBuilder.Budget(nodes: TreeRules.maximumNodes, childRequests: maximumChildRequests)
        var work = 0
        for surface in gather(messages, trustsLayerLook: trustsLayerLook, into: &diagnostics) {
            guard budget.nodes > 0 else {
                diagnostics.append(A2UIDiagnostic(
                    reason: .invalidComponent,
                    message: "The import has \(TreeRules.maximumNodes) nodes already, so surface \(surface.id) and any after it aren't imported."))
                break
            }
            var builder = ScreenBuilder(surface: surface, budget: budget, tokens: tokens, trustsLayerLook: trustsLayerLook)
            if let root = builder.build() {
                screens.append(A2UIImport.Screen(surfaceID: surface.id, root: root, name: surface.name, deviceID: surface.deviceID))
            }
            diagnostics += builder.diagnostics
            budget = builder.budget
            work += builder.work
        }
        return A2UIImport(screens: screens, diagnostics: diagnostics, work: work)
    }
}

extension A2UIImporter {
    enum Reading: Sendable {
        case value(OrderedJSON.JSONValue)
        case tooDeep
        case notJSON
    }

    static func decodeJSON(_ data: Data) -> Reading {
        guard !nests(data, deeperThan: maximumJSONDepth) else { return .tooDeep }
        guard let value = try? JSONDecoder().decode(OrderedJSON.JSONValue.self, from: data) else { return .notJSON }
        return .value(value)
    }

    static func guardedMessages(from data: Data) -> (messages: [OrderedJSON.JSONValue], diagnostics: [A2UIDiagnostic]) {
        guard data.count <= maximumBytes else { return ([], [tooLarge]) }
        var diagnostics: [A2UIDiagnostic] = []
        let messages = items(in: data, into: &diagnostics)
        return (messages, diagnostics)
    }

    fileprivate static func parse(_ items: [OrderedJSON.JSONValue], into diagnostics: inout [A2UIDiagnostic]) -> [AgentToRendererMessage] {
        var messages: [AgentToRendererMessage] = []
        for (index, item) in items.enumerated() {
            let place = "messages[\(index)]"
            guard let fields = item.objectValue else {
                diagnostics.append(A2UIDiagnostic(reason: .parseFailed, path: place, message: "A message must be a JSON object."))
                continue
            }
            guard fields["version"]?.stringValue == "1.0" else {
                let written = fields["version"].map { "is version \($0.stringValue ?? "\($0)")" } ?? "has no version"
                diagnostics.append(A2UIDiagnostic(
                    reason: .notVersion1, path: "\(place).version",
                    message: "This message \(written): only A2UI 1.0 can be imported."))
                continue
            }
            do {
                messages += try AgentToRendererMessage.parseAll(item, protocolVersion: .v10)
            } catch let error as A2UIValidationError {
                let path = error.details.first.map { detail in
                    detail.path.hasPrefix("messages.0") ? place + detail.path.dropFirst("messages.0".count) : detail.path
                }
                diagnostics.append(A2UIDiagnostic(reason: .parseFailed, path: path ?? place, message: error.message))
            } catch {
                diagnostics.append(A2UIDiagnostic(reason: .parseFailed, path: place, message: error.localizedDescription))
            }
        }
        return messages
    }

    private static func items(in data: Data, into diagnostics: inout [A2UIDiagnostic]) -> [OrderedJSON.JSONValue] {
        let whole = decodeJSON(data)
        switch whole {
        case .value(.array(let items)):
            return items
        case .value(let value):
            if case .object(let fields) = value { return fields["messages"]?.arrayValue ?? [value] }
            diagnostics.append(A2UIDiagnostic(reason: .parseFailed, message: "This JSON holds no A2UI messages."))
            return []
        case .tooDeep, .notJSON:
            break
        }
        var items: [OrderedJSON.JSONValue] = []
        var skipped: [A2UIDiagnostic] = []
        var anyTooDeep = false
        let whitespace: Set<UInt8> = [0x20, 0x09, 0x0D]
        for (index, line) in data.split(separator: 0x0A, omittingEmptySubsequences: false).enumerated()
        where !line.allSatisfy(whitespace.contains) {
            switch decodeJSON(Data(line)) {
            case .value(let item):
                items.append(item)
            case .tooDeep:
                anyTooDeep = true
                skipped.append(A2UIDiagnostic(
                    reason: .parseFailed, path: "line \(index + 1)",
                    message: "This line is nested more than \(maximumJSONDepth) deep, deeper than any A2UI, so it's skipped."))
            case .notJSON:
                skipped.append(A2UIDiagnostic(
                    reason: .parseFailed, path: "line \(index + 1)", message: "This line isn't JSON, so it's skipped."))
            }
        }
        guard items.isEmpty else {
            diagnostics += skipped
            return items
        }
        if case .tooDeep = whole {
            diagnostics.append(A2UIDiagnostic(
                reason: .parseFailed,
                message: "This JSON is nested more than \(maximumJSONDepth) deep, deeper than any A2UI, so it isn't read."))
        } else if anyTooDeep {
            diagnostics += skipped
        } else {
            diagnostics.append(A2UIDiagnostic(reason: .parseFailed, message: "This isn't JSON, so there's nothing to import."))
        }
        return []
    }

    private static func nests(_ data: Data, deeperThan limit: Int) -> Bool {
        var depth = 0
        var inString = false
        var escaped = false
        for byte in data {
            if byte == 0x0A || byte == 0x0D {
                inString = false
                escaped = false
                continue
            }
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""):
                inString = true
            case UInt8(ascii: "["), UInt8(ascii: "{"):
                depth += 1
                if depth > limit { return true }
            case UInt8(ascii: "]"), UInt8(ascii: "}"):
                depth = max(depth - 1, 0)
            default:
                break
            }
        }
        return false
    }

    fileprivate static func isTooLong(_ path: String) -> Bool {
        path.split(separator: "/", maxSplits: maximumPathSteps, omittingEmptySubsequences: true).count > maximumPathSteps
    }

    fileprivate static func listGrowth(of path: String) -> Int? {
        var growth = 0
        for step in path.split(separator: "/", omittingEmptySubsequences: true)
        where !step.isEmpty && step.allSatisfy({ $0.isASCII && $0.isNumber }) && !(step.count > 1 && step.hasPrefix("0")) {
            guard step.count <= 9, let index = Int(step), index <= maximumPathIndex else { return nil }
            growth += index + 1
        }
        return growth
    }

    fileprivate static func count(_ value: OrderedJSON.JSONValue) -> Int {
        var total = 0
        var pending = [value]
        while let next = pending.popLast() {
            total += 1
            if let items = next.arrayValue { pending += items } else if let fields = next.objectValue { pending += fields.values }
        }
        return total
    }
}

private typealias Component = [String: OrderedJSON.JSONValue]

private struct Surface {
    let id: String
    var catalogID: String?
    var wasCreated = false
    var components: [String: Component] = [:]
    var order: [String] = []
    var dataModel: OrderedJSON.JSONValue?
    var name: String?
    var deviceID: String?

    init(id: String) {
        self.id = id
    }

    mutating func write(_ written: [Component], in action: String, into diagnostics: inout [A2UIDiagnostic]) {
        var ids: Set<String> = []
        for (index, component) in written.enumerated() {
            let place = "\(action).components[\(index)]"
            guard let id = component["id"]?.stringValue, !id.isEmpty else {
                diagnostics.append(A2UIDiagnostic(
                    reason: .invalidComponent, path: "\(place).id", message: "A component without an id can't be imported."))
                continue
            }
            if !ids.insert(id).inserted {
                diagnostics.append(A2UIDiagnostic(
                    reason: .duplicateID, componentID: id, path: place,
                    message: "Two components in one message have the id \(id), so the later one is used."))
            }
            if components[id] == nil { order.append(id) }
            components[id] = component
        }
    }
}

extension A2UIImporter {
    fileprivate static func gather(_ messages: [AgentToRendererMessage], trustsLayerLook: Bool, into diagnostics: inout [A2UIDiagnostic]) -> [Surface] {
        var surfaces: [Surface?] = []
        var index: [String: Int] = [:]
        var valuesLeft = maximumDataModelValues

        func surfaceIndex(_ id: String, for action: String) -> Int {
            if let found = index[id] { return found }
            diagnostics.append(A2UIDiagnostic(
                reason: .unresolved, path: "\(action).surfaceId",
                message: "Surface \(id) wasn't created before this \(action), so it's imported as it is."))
            return made(id)
        }

        func made(_ id: String) -> Int {
            surfaces.append(Surface(id: id))
            index[id] = surfaces.count - 1
            return surfaces.count - 1
        }

        func fits(_ values: Int, at path: String) -> Bool {
            guard values > valuesLeft else {
                valuesLeft -= values
                return true
            }
            if valuesLeft >= 0 {
                diagnostics.append(A2UIDiagnostic(
                    reason: .binding, path: path,
                    message: "The data model passes \(maximumDataModelValues) values here, so this and what comes after it isn't written."))
            }
            valuesLeft = -1
            return false
        }

        for message in messages {
            switch message {
            case .createSurface(let create):
                let found: Int
                if let known = index[create.surfaceID] {
                    guard surfaces[known]?.wasCreated == false else {
                        diagnostics.append(A2UIDiagnostic(
                            reason: .duplicateID, path: "createSurface.surfaceId",
                            message: "Surface \(create.surfaceID) is created twice, so the second createSurface is ignored."))
                        continue
                    }
                    found = known
                } else {
                    found = made(create.surfaceID)
                }
                surfaces[found]?.wasCreated = true
                surfaces[found]?.catalogID = create.catalogID
                let layer = trustsLayerLook ? create.metadata?["extensions"]?.objectValue?["layer"]?.objectValue : nil
                surfaces[found]?.name = layer?["name"]?.stringValue
                surfaces[found]?.deviceID = layer?["deviceID"]?.stringValue
                if let components = create.components {
                    surfaces[found]?.write(components, in: "createSurface", into: &diagnostics)
                }
                if let model = create.dataModel, fits(1 + model.values.map(count).reduce(0, +), at: "createSurface.dataModel") {
                    if let encoded = try? JSONEncoder().encode(model), case .value(let value) = decodeJSON(encoded) {
                        surfaces[found]?.dataModel = value
                    }
                }
            case .updateComponents(let update):
                let found = surfaceIndex(update.surfaceID, for: "updateComponents")
                surfaces[found]?.write(update.components, in: "updateComponents", into: &diagnostics)
            case .updateDataModel(let update):
                let found = surfaceIndex(update.surfaceID, for: "updateDataModel")
                guard !isTooLong(update.path) else {
                    diagnostics.append(A2UIDiagnostic(
                        reason: .binding, path: "updateDataModel.path",
                        message: "Its path is more than \(maximumPathSteps) steps long, so this update is skipped."))
                    continue
                }
                guard let growth = listGrowth(of: update.path) else {
                    diagnostics.append(A2UIDiagnostic(
                        reason: .binding, path: "updateDataModel.path",
                        message: "Its path reaches past item \(maximumPathIndex) of a list, so this update is skipped."))
                    continue
                }
                guard fits(1 + growth + (update.value.map(count) ?? 0), at: "updateDataModel.value") else { continue }
                var model = surfaces[found]?.dataModel ?? [:]
                surfaces[found]?.dataModel = nil
                model[update.path] = update.value
                surfaces[found]?.dataModel = model
            case .deleteSurface(let delete):
                if let found = index.removeValue(forKey: delete.surfaceID) { surfaces[found] = nil }
            case .callRendererFunction(let call):
                diagnostics.append(A2UIDiagnostic(
                    reason: .functionNotRun, path: "callRendererFunction",
                    message: "Layer never runs functions, so \(call.callFunction.call) isn't called."))
            case .agentFunctionResponse:
                diagnostics.append(A2UIDiagnostic(
                    reason: .functionNotRun, path: "agentFunctionResponse",
                    message: "Layer never calls an agent's functions, so this answer is ignored."))
            }
        }
        return surfaces.compactMap(\.self)
    }
}

private struct Rhythm {
    let screen: CGFloat
    let section: CGFloat
    let tight: CGFloat
    let cardPadding: CGFloat

    init(_ tokens: DesignTokens) {
        screen = tokens.spacing(nearest: 24)
        section = tokens.spacing(nearest: 12)
        tight = tokens.spacing(nearest: 8)
        cardPadding = tokens.card.padding
    }
}

private struct Place {
    var depth = 0
    var ancestors: [String] = []
    var scope = ""
    var axis: LayerNode.Axis?

    func inside(_ id: String, axis: LayerNode.Axis? = nil) -> Place {
        Place(depth: depth + 1, ancestors: ancestors + [id], scope: scope, axis: axis)
    }
}

private struct Request {
    var id: String
    var parent: String?
    var field: String?
    var place: Place
}

private struct OpenContainer {
    var node: LayerNode
    var id: String
    var component: Component
    var place: Place
    var requests: [Request]
    var next = 0
    var fillers: [LayerNode]?
    var filled: Set<[Int]> = []
}

private enum Start {
    case node(LayerNode)
    case container(OpenContainer)
    case instead(Request)
    case nothing
}

private struct ScreenBuilder {
    struct Budget {
        var nodes: Int
        var childRequests: Int
        var saidChildRequestsAreSpent = false
    }

    let surface: Surface
    private(set) var diagnostics: [A2UIDiagnostic] = []
    private(set) var budget: Budget
    private(set) var work = 0

    private var catalogs: [String: AnyCatalog] = [:]
    private var componentOfNode: [UUID: String] = [:]
    private var madeNodes = 0
    private var keysMade: [String: Int] = [:]
    private var given: Set<String> = []
    private var tabBars: [LayerNode] = []
    private var referencesOf: [String: [GraphTopologyValidator.Reference]] = [:]
    private var wordsBelow: [String: String?] = [:]

    private static let strict = ValidationConfig(protocolVersion: .v10)
    private static let basicCatalog = BasicCatalog.makeCatalog(version: .v10)
    private static let basicValidator = PayloadValidator(catalog: basicCatalog, config: strict)
    private static let layerValidator = PayloadValidator(catalog: LayerCatalog.catalog, config: strict)

    private static let containerTypes: Set<String> = ["Column", "Row", "List", "LayerGrid", "LayerOverlay", "LayerFree"]

    private static let secondaryText = RGBColor(hex: 0x8A8A8E)

    private let rhythm: Rhythm
    private let tokens: DesignTokens
    private let trustsLayerLook: Bool
    private var styledByLayerLook: Set<UUID> = []

    init(surface: Surface, budget: Budget, tokens: DesignTokens, trustsLayerLook: Bool) {
        self.surface = surface
        self.budget = budget
        self.rhythm = Rhythm(tokens)
        self.tokens = tokens
        self.trustsLayerLook = trustsLayerLook
    }

    mutating func build() -> LayerNode? {
        guard let rootComponent = surface.components["root"] else {
            report(.missingRoot, nil, nil, "Surface \(surface.id) has no component with the id root, so it makes no screen.")
            return nil
        }
        let reached = walk()
        check(reached)
        let mapped = tree(from: "root")
        guard !mapped.isEmpty else { return nil }
        let rootType = rootComponent["component"]?.stringValue
        var root = screenRoot(mapped, isScreen: mapped.count == 1 && (rootType == "Column" || rootType == "LayerFree"))
        root.children += tabBars
        fix(&root)
        root.alignTextWithContainers(leaving: styledByLayerLook)
        root.keepBlockSizes(tokens: tokens)
        budget.nodes -= Self.count(root)
        return root
    }

    private static func count(_ root: LayerNode) -> Int {
        var total = 0
        var pending = [root]
        while let node = pending.popLast() {
            total += 1
            pending += node.children
        }
        return total
    }

    private mutating func report(_ reason: A2UIDiagnostic.Reason, _ id: String?, _ path: String?, _ message: String) {
        guard given.insert(reason.rawValue + "|" + (id ?? "") + "|" + (path ?? "") + "|" + message).inserted else { return }
        diagnostics.append(A2UIDiagnostic(reason: reason, componentID: id, path: path, message: message))
    }

    private mutating func catalog(of id: String) -> AnyCatalog? {
        if let known = catalogs[id] { return known }
        guard let component = surface.components[id] else { return nil }
        let found = readsAsBasic(component, id: id) ? Self.basicCatalog : LayerCatalog.catalog
        catalogs[id] = found
        return found
    }

    private mutating func check(_ reached: Set<String>) {
        for id in surface.order where reached.contains(id) {
            guard let component = surface.components[id], let catalog = catalog(of: id) else { continue }
            do {
                try (catalog.id == LayerCatalog.id ? Self.layerValidator : Self.basicValidator).validateComponent(component)
            } catch let error as A2UIValidationError {
                if error.details.contains(where: { $0.code == "unknown_component" }) {
                    let type = component["component"]?.stringValue ?? ""
                    report(.unknownComponent, id, "component", "Layer doesn't know the component \(type), so it and what it holds aren't imported.")
                } else if error.details.isEmpty {
                    report(.invalidComponent, id, nil, error.message)
                } else {
                    for detail in error.details { report(.invalidComponent, id, detail.path, detail.message) }
                }
            } catch {
                report(.invalidComponent, id, nil, error.localizedDescription)
            }
        }
    }

    private mutating func readsAsBasic(_ component: Component, id: String) -> Bool {
        let named = component["@catalogId"]?.stringValue ?? surface.catalogID
        if named == LayerCatalog.basicID { return true }
        if named == LayerCatalog.id { return false }
        if let named {
            report(.noCatalog, id, nil, "Layer doesn't know the catalogue \(named), so it's read with Layer's own.")
        } else {
            report(.noCatalog, id, nil, "Neither it nor its surface names a catalogue, so it's read with Layer's own.")
        }
        return false
    }

    private mutating func walk() -> Set<String> {
        var open: Set<String> = ["root"]
        var done: Set<String> = []
        var stack: [(id: String, references: [GraphTopologyValidator.Reference], next: Int)] = [("root", references(of: "root"), 0)]
        while let top = stack.last {
            guard top.next < top.references.count else {
                open.remove(top.id)
                done.insert(top.id)
                stack.removeLast()
                continue
            }
            stack[stack.count - 1].next += 1
            work += 1
            let reference = top.references[top.next]
            let target = reference.referenceID
            if surface.components[target] == nil {
                report(.unresolved, top.id, reference.field, "It holds \(target), which isn't there, so that's left out.")
            } else if open.contains(target) {
                reportCycle(from: top.id, field: reference.field, to: target)
            } else if !done.contains(target) {
                open.insert(target)
                stack.append((target, references(of: target), 0))
            }
        }
        for id in surface.order where !done.contains(id) {
            report(.unreachable, id, nil, "Nothing reaches it from root, so it isn't imported.")
        }
        return done
    }

    private mutating func references(of id: String) -> [GraphTopologyValidator.Reference] {
        if let known = referencesOf[id] { return known }
        guard let component = surface.components[id] else { return [] }
        work += 1
        let found: [GraphTopologyValidator.Reference]
        if let type = component["component"]?.stringValue, let schema = catalog(of: id)?.components[type]?.schema.jsonValue {
            found = GraphTopologyValidator.extractReferences(from: component, schema: schema)
        } else {
            var plain: [GraphTopologyValidator.Reference] = []
            if let child = component["child"]?.stringValue { plain.append((child, "child")) }
            for (index, item) in (component["children"]?.arrayValue ?? []).enumerated() {
                if let child = item.stringValue { plain.append((child, "children[\(index)]")) }
            }
            if let template = component["children"]?.objectValue?["componentId"]?.stringValue {
                plain.append((template, "children.componentId"))
            }
            found = plain
        }
        let properties: [Substring] = found.map { reference in reference.field.prefix { $0 != "[" && $0 != "." } }
        let order = found.indices.sorted { a, b in
            properties[a] != properties[b] ? properties[a] < properties[b] : a < b
        }
        let references = order.map { found[$0] }
        referencesOf[id] = references
        return references
    }

    private mutating func reportCycle(from id: String, field: String, to ancestor: String) {
        report(.cycle, id, field, "It holds \(ancestor), which already holds it, so that reference is cut.")
    }

    private mutating func admit(_ id: String, from parent: String?, field: String?, at place: Place) -> Component? {
        guard let component = surface.components[id] else { return nil }
        if place.ancestors.contains(id) {
            if let parent, let field { reportCycle(from: parent, field: field, to: id) }
            return nil
        }
        guard place.depth <= A2UIImporter.maximumGraphDepth else {
            report(.tooDeep, id, nil, "It's more than \(A2UIImporter.maximumGraphDepth) levels below root, so it and what it holds aren't imported.")
            return nil
        }
        guard let type = component["component"]?.stringValue, catalogs[id]?.components[type] != nil else { return nil }
        guard madeNodes <= budget.nodes else { return nil }
        return component
    }

    private mutating func considered(_ count: Int, by id: String) -> Int {
        let allowed = spend(count, by: id)
        work += allowed
        return allowed
    }

    private mutating func mayLookFurther(for id: String) -> Bool {
        guard spend(1, by: id) == 1 else { return false }
        work += 1
        return true
    }

    private mutating func spend(_ count: Int, by id: String) -> Int {
        let allowed = min(count, max(0, budget.childRequests))
        budget.childRequests -= allowed
        if allowed < count, !budget.saidChildRequestsAreSpent {
            budget.saidChildRequestsAreSpent = true
            report(.invalidComponent, id, "children",
                   "The import asks for more than \(A2UIImporter.maximumChildRequests) children in all, counting what it looks through for buttons' words, so from here on what it holds isn't imported.")
        }
        return allowed
    }

    private mutating func tree(from id: String) -> [LayerNode] {
        var open: [OpenContainer] = []
        var built: [LayerNode] = []
        var next: Request? = Request(id: id, place: Place())
        while next != nil || !open.isEmpty {
            if let request = next {
                next = nil
                switch start(request) {
                case .node(let node):
                    Self.hand([node], to: &open, or: &built)
                case .container(let container):
                    open.append(container)
                case .instead(let other):
                    next = other
                case .nothing:
                    break
                }
            } else if open[open.count - 1].next < open[open.count - 1].requests.count {
                next = open[open.count - 1].requests[open[open.count - 1].next]
                open[open.count - 1].next += 1
            } else {
                var done = open.removeLast()
                let after = done.fillers.map {
                    done.node.fillSlots(with: $0, startingFilled: done.filled, kinds: Self.slotKinds, fill: Self.fill(_:with:))
                } ?? []
                finish(&done.node, done.id, done.component, at: done.place)
                Self.hand([done.node] + after, to: &open, or: &built)
            }
        }
        return built
    }

    private static func hand(_ nodes: [LayerNode], to open: inout [OpenContainer], or built: inout [LayerNode]) {
        guard let last = open.indices.last else {
            built += nodes
            return
        }
        if open[last].fillers != nil { open[last].fillers? += nodes } else { open[last].node.children += nodes }
    }

    private static func slotKinds(_ filler: LayerNode) -> Set<ElementKind> {
        if filler.isContainer { return [] }
        return [.text, .body].contains(filler.kind) ? [.title, .text, .body] : [filler.kind]
    }

    private static func fill(_ slot: inout LayerNode, with filler: LayerNode) {
        filler.content.forEachHeld { key, value in slot.content[key] = value }
        if let name = filler.name { slot.name = name }
        if let accessibility = filler.accessibility { slot.accessibility = accessibility }
    }

    private mutating func block(_ block: BlockSpec, _ id: String, _ component: Component, at place: Place) -> OpenContainer {
        let values = settings(of: id, component, block.propertySpecs, at: place)
        var node = LayerNode.block(block, setting: values, tokens: tokens)
        let base = key(for: id, at: place)
        node.source = LayerNode.Source(origin: .template, key: base + "/" + block.mark)
        componentOfNode[node.id] = id
        madeNodes += 1
        claim(&node.children, under: base, for: id)
        let requests = childRequests(of: id, component, at: place.inside(id))
        return OpenContainer(node: node, id: id, component: component, place: place, requests: requests, fillers: [],
                             filled: LayerNode.slots(wordedBy: values, in: block, tokens: tokens))
    }

    private mutating func claim(_ nodes: inout [LayerNode], under key: String, for id: String) {
        for index in nodes.indices {
            let part = key + "/" + String(index)
            nodes[index].source = LayerNode.Source(origin: .imported, key: part)
            componentOfNode[nodes[index].id] = id
            madeNodes += 1
            claim(&nodes[index].children, under: part, for: id)
        }
    }

    private mutating func flat(_ kind: ElementKind, _ id: String, _ component: Component, at place: Place) -> LayerNode {
        var node = make(kind, id, at: place)
        for (key, value) in settings(of: id, component, kind.spec.properties, at: place) { node.content[key] = value }
        node.content.keepToEachOther(kind.spec.properties)
        return node
    }

    private mutating func settings(of id: String, _ component: Component, _ properties: [PropertySpec],
                                   at place: Place) -> [PropertyKey: PropertyValue] {
        var values: [PropertyKey: PropertyValue] = [:]
        for property in properties {
            let field = property.key.rawValue
            let written = value(component[field], of: id, field: field, at: place)
            let read: PropertyValue?
            switch (property.type, written) {
            case (.bool, .boolean(let on)):
                read = .bool(on)
            case (.number(_, let step), let number?):
                read = number.doubleValue.flatMap { step == 1 && $0 != $0.rounded() ? nil : .number($0) }
            case (.fraction, let number?):
                read = number.doubleValue.map(PropertyValue.number)
            case (.symbol, .string(let name)) where !name.isEmpty:
                read = .text(name)
            case (.text, .string(let words)), (.choice, .string(let words)):
                read = .text(words)
            default:
                read = nil
            }
            guard let read, property.kept(read) == read else { continue }
            values[property.key] = read
        }
        return values
    }

    private mutating func start(_ request: Request) -> Start {
        let id = request.id, place = request.place
        guard let component = admit(id, from: request.parent, field: request.field, at: place) else { return .nothing }
        let type = component["component"]?.stringValue ?? ""
        if let kind = trustedKind(of: component), let mapping = kind.spec.a2ui, mapping.component == type, !mapping.readsForeign {
            var node = mapped(kind, mapping, id, component, at: place)
            finish(&node, id, component, at: place)
            return .node(node)
        }
        if let block = LayerCatalog.block(named: type) {
            return .container(self.block(block, id, component, at: place))
        }
        switch type {
        case _ where Self.containerTypes.contains(type):
            var node = make(.group, id, at: place)
            node.layout = layout(of: id, component, spacing: place.depth == 0 && type == "Column" ? rhythm.screen : rhythm.section)
            let requests = childRequests(of: id, component, at: place.inside(id, axis: node.layout?.stackAxis))
            return .container(OpenContainer(node: node, id: id, component: component, place: place, requests: requests))
        case "Card":
            return .container(card(id, component, at: place))
        case "Tabs":
            let tabs = component["tabs"]?.arrayValue ?? []
            let titles = tabs.enumerated().compactMap { index, tab in
                string(tab.objectValue?["title"], of: id, field: "tabs[\(index)].title", at: place)
            }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            var said = "Layer has no tabs, so the first tab's content is imported, with a tab bar of the tabs' titles."
            if titles.count > TabBars.maximum { said += " A tab bar holds five, so the rest are left out." }
            report(.nearestKind, id, "tabs", said)
            if !titles.isEmpty {
                var bar = make(.tabBar, id, part: "tabBar", at: place)
                bar.frame.size = ElementKind.tabBar.spec.size.size(sketched: .zero)
                bar.set(.items, to: .items(titles.prefix(TabBars.maximum).map {
                    PropertyItem(title: $0, symbol: TabSymbols.guess($0) ?? TabSymbols.fallback)
                }))
                bar.pin = .bottom
                tabBars.append(bar)
            }
            guard let first = component["tabs"]?.arrayValue?.first?.objectValue?["child"]?.stringValue else { return .nothing }
            return .instead(Request(id: first, parent: id, field: "tabs[0].child", place: place.inside(id, axis: place.axis)))
        case "Modal":
            report(.nearestKind, id, "content", "Layer has no modal sheets, so only what opens this one is imported.")
            guard let trigger = component["trigger"]?.stringValue else { return .nothing }
            return .instead(Request(id: trigger, parent: id, field: "trigger", place: place.inside(id, axis: place.axis)))
        default:
            guard var node = leaf(id, component, type: type, at: place) else { return .nothing }
            finish(&node, id, component, at: place)
            return .node(node)
        }
    }

    private mutating func leaf(_ id: String, _ component: Component, type: String, at place: Place) -> LayerNode? {
        if let kind = LayerCatalog.kind(flatNamed: type) {
            return flat(kind, id, component, at: place)
        }
        let field: (String) -> String? = { component[$0]?.stringValue }
        if LayerCatalog.componentNames.contains(type) || Self.basicReadByMapping.contains(type),
           let kind = Catalogue.kind(forA2UIComponent: type, field: field), let mapping = kind.spec.a2ui {
            return mapped(kind, mapping, id, component, at: place)
        }
        var node: LayerNode
        switch type {
        case "Text":
            node = text(id, component, at: place)
        case "Image":
            let picture = Catalogue.kind(forA2UIComponent: type, field: field) ?? .image
            node = make(component["variant"]?.stringValue == "icon" ? .symbol : picture, id, at: place)
            if node.kind == .symbol { node.content.symbol = "photo" }
            node.name = Self.nonEmpty(string(component["description"], of: id, field: "description", at: place))
        case "Icon":
            node = make(.symbol, id, at: place)
            node.content.symbol = iconSymbol(component, id: id, at: place)
        case "AudioPlayer":
            node = make(.image, id, at: place)
            node.name = Self.nonEmpty(string(component["description"], of: id, field: "description", at: place))
            report(.nearestKind, id, nil, "Layer can't play sound, so it's an image placeholder.")
        case "Divider":
            node = make(.divider, id, at: place)
            if component["axis"]?.stringValue == "vertical" {
                report(.nearestKind, id, "axis", "Layer's dividers run across, so this vertical one does too.")
            }
        case "Button":
            node = button(id, component, at: place)
        case "TextField":
            let kind = Catalogue.kind(forA2UIComponent: type, field: field) ?? .textField
            node = make(kind, id, at: place)
            let label = Self.nonEmpty(string(component["label"], of: id, field: "label", at: place))
            node.content.text = label
                ?? Self.nonEmpty(string(component["placeholder"], of: id, field: "placeholder", at: place))
                ?? kind.placeholder
        case "CheckBox":
            node = checkBox(id, component, at: place)
        case "ChoicePicker":
            node = choicePicker(id, component, at: place)
        default:
            report(.unknownComponent, id, "component", "Layer has no node for the component \(type), so it isn't imported.")
            return nil
        }
        return node
    }

    private static let basicReadByMapping: Set<String> = ["Slider", "DateTimeInput", "ChoicePicker", "Video"]

    private func trustedKind(of component: Component) -> ElementKind? {
        guard trustsLayerLook,
              let kind = component["@metadata"]?.objectValue?["extensions"]?.objectValue?["layer"]?.objectValue?["kind"]?.stringValue
        else { return nil }
        return ElementKind(rawValue: kind)
    }

    private mutating func mapped(_ kind: ElementKind, _ mapping: A2UIMapping, _ id: String, _ component: Component,
                                 at place: Place) -> LayerNode {
        var node = make(kind, id, at: place)
        for field in mapping.fields {
            switch field.source {
            case .fixed:
                continue
            case .name:
                node.name = Self.nonEmpty(string(component[field.name], of: id, field: field.name, at: place))
            case .property(let key):
                guard let property = kind.spec.property(key) else { continue }
                if case .flag = field.form {
                    guard mapping.fields.first(where: { other in
                        if case .flag = other.form, case .property(key) = other.source { true } else { false }
                    })?.name == field.name, let value = flagged(property, in: mapping, component, of: id, at: place)
                    else { continue }
                    node.content[key] = value
                    continue
                }
                if case .chosen = field.form {
                    if component["variant"]?.stringValue == "multipleSelection" {
                        report(.nearestKind, id, "variant",
                               "Layer's \(kind.spec.name.lowercased()) have one chosen, so only the first chosen is kept.")
                    }
                    guard let value = chosen(component[field.name], among: component["options"], of: id, field: field.name,
                                             at: place).flatMap(property.kept) else { continue }
                    node.content[key] = value
                    continue
                }
                if case .part(_, let name, let words) = field.form {
                    guard let value = part(of: id, key: key, field: name, words: words, as: property, at: place)
                        .flatMap(property.kept) else { continue }
                    node.content[key] = value
                    continue
                }
                if case .steps(let minimum, let maximum) = field.form {
                    guard let divisions = number(component[field.name], of: id, field: field.name, at: place),
                          divisions.isFinite, divisions >= 1,
                          let low = kind.spec.property(minimum).flatMap(node.content.value(of:)),
                          let high = kind.spec.property(maximum).flatMap(node.content.value(of:)),
                          case .number(let from) = low, case .number(let to) = high,
                          let value = property.kept(.number(abs(to - from) / divisions.rounded()))
                    else { continue }
                    node.content[key] = value
                    continue
                }
                guard let value = read(component[field.name], as: property, in: field.form, of: id, field: field.name, at: place)
                else { continue }
                node.content[key] = value
            }
        }
        node.content.keepToEachOther(kind.spec.properties)
        return node
    }

    private mutating func flagged(_ property: PropertySpec, in mapping: A2UIMapping, _ component: Component, of id: String,
                                  at place: Place) -> PropertyValue? {
        guard case .choice(let words) = property.type else { return nil }
        var flags: [(on: Set<String>, isSet: Bool)] = []
        for field in mapping.fields {
            guard case .property(property.key) = field.source, case .flag(let on) = field.form else { continue }
            flags.append((on, bool(component[field.name], of: id, field: field.name, at: place) ?? false))
        }
        return words.first { word in flags.allSatisfy { $0.on.contains(word) == $0.isSet } }.map(PropertyValue.text)
    }

    private mutating func part(of id: String, key: PropertyKey, field: String, words: [String: String],
                               as property: PropertySpec, at place: Place) -> PropertyValue? {
        let partID = id + "_" + key.rawValue
        guard let child = surface.components[partID] else {
            guard case .choice(let choices) = property.type else { return nil }
            return choices.first { words[$0] == nil }.map(PropertyValue.text)
        }
        switch property.type {
        case .symbol:
            return .text(iconSymbol(child, id: partID, at: place))
        case .choice:
            let theirs = string(child[field], of: partID, field: field, at: place)
            return words.first { $0.value == theirs }.map { PropertyValue.text($0.key) }
        default:
            return string(child[field], of: partID, field: field, at: place).map(PropertyValue.text)
        }
    }

    private mutating func chosen(_ written: OrderedJSON.JSONValue?, among options: OrderedJSON.JSONValue?, of id: String,
                                 field: String, at place: Place) -> PropertyValue? {
        guard let value = strings(written, of: id, field: field, at: place)?.first else { return nil }
        let values = (options?.arrayValue ?? []).map { $0.objectValue?["value"]?.stringValue }
        if let position = values.firstIndex(of: value) { return .number(Double(position)) }
        return Int(value).map { .number(Double($0)) }
    }

    private mutating func read(_ written: OrderedJSON.JSONValue?, as property: PropertySpec, in form: A2UIMapping.Form,
                               of id: String, field: String, at place: Place) -> PropertyValue? {
        let value: PropertyValue?
        switch property.type {
        case .text, .symbol:
            value = string(written, of: id, field: field, at: place).map(PropertyValue.text)
        case .bool:
            value = bool(written, of: id, field: field, at: place).map(PropertyValue.bool)
        case .fraction:
            value = number(written, of: id, field: field, at: place).map(PropertyValue.number)
        case .shape:
            value = string(written, of: id, field: field, at: place).flatMap(ShapeKind.init(rawValue:)).map(PropertyValue.shape)
        case .choice:
            let word = string(written, of: id, field: field, at: place)
            value = (form.ours(forTheirs: word) ?? word).map(PropertyValue.text)
        case .image:
            value = nil
        case .texts:
            guard case .options = form else { value = nil; break }
            let options = self.value(written, of: id, field: field, at: place)?.arrayValue ?? []
            let labels = options.enumerated().compactMap { index, option in
                string(option.objectValue?["label"], of: id, field: "\(field)[\(index)].label", at: place)
            }
            value = .texts(labels)
        case .index:
            guard case .integer = form else { value = nil; break }
            value = number(written, of: id, field: field, at: place).map(PropertyValue.number)
        case .number:
            value = number(written, of: id, field: field, at: place).map(PropertyValue.number)
        case .items:
            guard case .items = form else { value = nil; break }
            let items = self.value(written, of: id, field: field, at: place)?.arrayValue ?? []
            value = .items(items.enumerated().compactMap { index, item in
                let object = item.objectValue
                guard let title = string(object?["title"], of: id, field: "\(field)[\(index)].title", at: place) else { return nil }
                let symbol = string(object?["symbol"], of: id, field: "\(field)[\(index)].symbol", at: place)
                return PropertyItem(title: title, symbol: symbol.flatMap { $0.isEmpty ? nil : $0 }
                    ?? TabSymbols.guess(title) ?? TabSymbols.fallback)
            })
        }
        return value.flatMap(property.kept)
    }

    private mutating func make(_ kind: ElementKind, _ id: String, part: String? = nil, at place: Place) -> LayerNode {
        var node = LayerNode(kind: kind)
        (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
        node.source = LayerNode.Source(origin: .imported, key: key(for: id, part: part, at: place))
        componentOfNode[node.id] = id
        madeNodes += 1
        return node
    }

    private mutating func key(for id: String, part: String? = nil, at place: Place) -> String {
        var key = Self.escaped(id, keepingSlashes: false)
        if let part { key += "/" + part }
        if !place.scope.isEmpty { key += "@" + Self.escaped(place.scope, keepingSlashes: true) }
        let made = keysMade[key, default: 0] + 1
        keysMade[key] = made
        if made > 1 { key += "#\(made)" }
        return key
    }

    private mutating func finish(_ node: inout LayerNode, _ id: String, _ component: Component, at place: Place) {
        let look = self.look(of: id, component)
        if let kind = look.kind, kind != node.kind {
            node.kind = kind
            (node.width, node.height) = NaturalSize.defaultSizing(for: kind)
            if !node.isContainer {
                node.layout = nil
                node.padding = LayerNode.Padding()
            }
        }
        if let axis = place.axis, let weight = component["weight"]?.doubleValue, weight > 0 {
            let fill = LayerNode.Sizing(.fill(weight: CGFloat(weight)))
            if axis == .horizontal { node.width = fill } else { node.height = fill }
        }
        if let label = component["@accessibility"]?.objectValue?["label"],
           let words = Self.nonEmpty(string(label, of: id, field: "@accessibility.label", at: place)) {
            node.accessibility = LayerNode.Accessibility(label: words)
        }
        if look.style != nil { styledByLayerLook.insert(node.id) }
        look.apply(to: &node)
    }

    private static func escaped(_ text: String, keepingSlashes: Bool) -> String {
        var escaped = text.replacingOccurrences(of: "~", with: "~0")
        if !keepingSlashes { escaped = escaped.replacingOccurrences(of: "/", with: "~1") }
        return escaped.replacingOccurrences(of: "@", with: "~2").replacingOccurrences(of: "#", with: "~3")
    }

    private mutating func layout(of id: String, _ component: Component, spacing: CGFloat) -> LayerNode.Layout {
        switch component["component"]?.stringValue {
        case "LayerGrid":
            return .grid(LayerNode.Grid(
                columns: component["columns"]?.intValue ?? 2,
                columnSpacing: (trustsLayerLook ? component["columnSpacing"]?.doubleValue.map { CGFloat($0) } : nil) ?? rhythm.section,
                rowSpacing: (trustsLayerLook ? component["rowSpacing"]?.doubleValue.map { CGFloat($0) } : nil) ?? rhythm.section,
                alignment: LayerNode.Alignment(horizontal: .start, vertical: .start)))
        case "LayerOverlay":
            return .overlay(LayerNode.Alignment(
                horizontal: component["horizontal"]?.stringValue.flatMap(LayerNode.Edge3.init(rawValue:)) ?? .center,
                vertical: component["vertical"]?.stringValue.flatMap(LayerNode.Edge3.init(rawValue:)) ?? .center))
        case "LayerFree":
            return .free
        case let type:
            let scrolls = type == "List" && component["direction"]?.stringValue == "horizontal"
            let isRow = type == "Row" || scrolls
            if type == "List", !scrolls {
                report(.nearestKind, id, nil, "A list scrolls in an app; here it's a column that doesn't.")
            }
            let alignment: LayerNode.CrossAlignment
            switch component["align"]?.stringValue {
            case "start": alignment = .start
            case "center": alignment = .center
            case "end": alignment = .end
            default: alignment = .fill
            }
            let justify: LayerNode.Justify
            switch component["justify"]?.stringValue {
            case "center": justify = .center
            case "end": justify = .end
            case "spaceBetween": justify = .spaceBetween
            case "spaceAround": justify = .spaceAround
            case "spaceEvenly": justify = .spaceEvenly
            case "stretch":
                justify = .start
                report(.nearestKind, id, "justify", "Layer doesn't stretch children along a row or column, so they start at its start.")
            default: justify = .start
            }
            return .stack(LayerNode.Stack(axis: isRow ? .horizontal : .vertical, spacing: spacing, alignment: alignment,
                                          justify: justify, scrolls: scrolls))
        }
    }

    private mutating func childRequests(of id: String, _ component: Component, at place: Place) -> [Request] {
        if let template = component["children"]?.objectValue {
            return repeated(template["componentId"]?.stringValue, over: template["path"]?.stringValue, of: id, at: place)
        }
        let children = component["children"]?.arrayValue ?? []
        return children.prefix(considered(children.count, by: id)).enumerated().compactMap { index, item in
            item.stringValue.map { Request(id: $0, parent: id, field: "children[\(index)]", place: place) }
        }
    }

    private mutating func repeated(_ item: String?, over path: String?, of id: String, at place: Place) -> [Request] {
        guard let item, let path else { return [] }
        let pointer = Self.pointer(path, in: place.scope)
        let count: Int
        if A2UIImporter.isTooLong(pointer) {
            report(.template, id, "children", "Its children repeat over a path more than \(A2UIImporter.maximumPathSteps) steps long, so one is shown.")
            count = 1
        } else if let list = surface.dataModel?[pointer]?.arrayValue {
            count = min(list.count, max(0, budget.nodes) + 1)
        } else {
            let why = surface.dataModel == nil ? "no data model was sent" : "the data model has no list there"
            report(.template, id, "children", "Its children repeat over \(path), but \(why), so one is shown.")
            count = 1
        }
        return (0..<considered(count, by: id)).map { index in
            var each = place
            each.scope = "\(pointer)/\(index)"
            return Request(id: item, parent: id, field: "children.componentId", place: each)
        }
    }

    private mutating func card(_ id: String, _ component: Component, at place: Place) -> OpenContainer {
        var card = make(.card, id, at: place)
        card.padding = LayerNode.Padding(all: rhythm.cardPadding)
        card.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: rhythm.tight))
        var requests: [Request] = []
        let inside = place.inside(id)
        if let childID = component["child"]?.stringValue, let child = admit(childID, from: id, field: "child", at: inside) {
            if let type = child["component"]?.stringValue, Self.containerTypes.contains(type) {
                card.layout = look(of: childID, child).layout ?? layout(of: childID, child, spacing: rhythm.tight)
                requests = childRequests(of: childID, child, at: inside.inside(childID, axis: card.layout?.stackAxis))
            } else {
                requests = [Request(id: childID, parent: id, field: "child", place: inside)]
            }
        }
        return OpenContainer(node: card, id: id, component: component, place: place, requests: requests)
    }

    private mutating func text(_ id: String, _ component: Component, at place: Place) -> LayerNode {
        let written = string(component["text"], of: id, field: "text", at: place).map(Markdown.init)
        let kind: ElementKind
        if written?.isHeading == true {
            kind = .title
        } else if written?.words.contains(where: \.isNewline) == true {
            kind = .body
        } else {
            kind = .text
        }
        var node = make(kind, id, at: place)
        node.content.text = written?.words ?? kind.placeholder
        if component["variant"]?.stringValue == "caption" { node.style.textColor = Self.secondaryText }
        return node
    }

    private mutating func button(_ id: String, _ component: Component, at place: Place) -> LayerNode {
        if let action = component["action"],
           action.objectValue?["event"]?.objectValue?["name"]?.stringValue != A2UIImporter.layerActionName {
            report(.actionNotRun, id, "action", "Its action isn't run in Layer.")
        }
        let inside = place.inside(id)
        let childID = component["child"]?.stringValue
        var child: Component?
        if let childID { child = admit(childID, from: id, field: "child", at: inside) }
        if let childID, let child, child["component"]?.stringValue == "Icon" {
            report(.nearestKind, id, "child", "Layer's buttons show words, so a button showing only an icon is the icon.")
            var symbol = make(.symbol, id, at: place)
            symbol.content.symbol = iconSymbol(child, id: childID, at: inside)
            return symbol
        }
        var button = make(.button, id, at: place)
        if let look = Self.buttonLook?.ours(forTheirs: component["variant"]?.stringValue) {
            button.content[.buttonLook] = .text(look)
        }
        button.content.text = words(of: childID, child, in: id, at: inside) ?? ElementKind.button.placeholder
        return button
    }

    private static let buttonLook: A2UIMapping.Form? = ElementKind.button.spec.a2ui?.fields.first {
        if case .property(.buttonLook) = $0.source { true } else { false }
    }?.form

    private mutating func words(of childID: String?, _ child: Component?, in id: String, at place: Place) -> String? {
        guard let childID, let child else { return nil }
        if child["component"]?.stringValue == "Text" {
            return string(child["text"], of: childID, field: "text", at: place).map { Markdown($0).words }
        }
        report(.nearestKind, id, "child", "Layer's buttons show words only, so only the first text inside it is kept.")
        let textID: String?
        if let found = wordsBelow[childID] {
            textID = found
        } else {
            textID = firstText(below: childID, for: id)
            wordsBelow[childID] = textID
        }
        guard let textID, let text = surface.components[textID] else { return nil }
        return string(text["text"], of: textID, field: "text", at: place).map { Markdown($0).words }
    }

    private mutating func firstText(below childID: String, for id: String) -> String? {
        var queue = [childID]
        var seen: Set<String> = [childID]
        var next = 0
        while next < queue.count, next < A2UIImporter.maximumWordSearch, mayLookFurther(for: id) {
            let current = queue[next]
            next += 1
            guard let component = surface.components[current] else { continue }
            if component["component"]?.stringValue == "Text" { return current }
            for reference in references(of: current) {
                guard queue.count < A2UIImporter.maximumWordSearch, mayLookFurther(for: id) else { break }
                if seen.insert(reference.referenceID).inserted { queue.append(reference.referenceID) }
            }
        }
        return nil
    }

    private mutating func iconSymbol(_ component: Component, id: String, at place: Place) -> String {
        if component["name"]?.objectValue?["svgPath"] != nil {
            report(.nearestKind, id, "name", "Layer draws SF Symbols, not SVG paths, so this icon is a placeholder.")
            return SystemSymbol.placeholder
        }
        return string(component["name"], of: id, field: "name", at: place).map(A2UIIcons.symbol(for:)) ?? SystemSymbol.placeholder
    }

    private mutating func checkBox(_ id: String, _ component: Component, at place: Place) -> LayerNode {
        let isOn = bool(component["value"], of: id, field: "value", at: place) ?? false
        if let kind = look(of: id, component).kind, kind != .group, kind != .card {
            var node = make(kind, id, at: place)
            node.content.isOn = isOn
            return node
        }
        var row = make(.group, id, at: place)
        row.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: rhythm.tight, alignment: .center))
        var box = make(.checkbox, id, part: "box", at: place)
        box.content.isOn = isOn
        var label = make(.text, id, part: "label", at: place)
        label.content.text = string(component["label"], of: id, field: "label", at: place) ?? ElementKind.text.placeholder
        row.children = [box, label]
        return row
    }

    private mutating func choicePicker(_ id: String, _ component: Component, at place: Place) -> LayerNode {
        let mark: ElementKind = component["variant"]?.stringValue == "multipleSelection" ? .checkbox : .radio
        let chosen = Set(strings(component["value"], of: id, field: "value", at: place) ?? [])
        var column = make(.group, id, at: place)
        column.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: rhythm.tight))
        if let label = Self.nonEmpty(string(component["label"], of: id, field: "label", at: place)) {
            var text = make(.text, id, part: "label", at: place)
            text.content.text = label
            column.children.append(text)
        }
        for (index, option) in (component["options"]?.arrayValue ?? []).enumerated() {
            guard madeNodes <= budget.nodes else { break }
            var row = make(.group, id, part: "\(index)", at: place)
            row.layout = .stack(LayerNode.Stack(axis: .horizontal, spacing: rhythm.tight, alignment: .center))
            var box = make(mark, id, part: "\(index)/mark", at: place)
            box.content.isOn = option.objectValue?["value"]?.stringValue.map { chosen.contains($0) } ?? false
            var text = make(.text, id, part: "\(index)/label", at: place)
            text.content.text = string(option.objectValue?["label"], of: id, field: "options[\(index)].label", at: place)
                ?? ElementKind.text.placeholder
            row.children = [box, text]
            column.children.append(row)
        }
        return column
    }

    private mutating func value(_ written: OrderedJSON.JSONValue?, of id: String, field: String, at place: Place) -> OrderedJSON.JSONValue? {
        guard let written, let fields = written.objectValue else { return written }
        if let path = fields["@path"]?.stringValue {
            let pointer = Self.pointer(path, in: place.scope)
            guard !A2UIImporter.isTooLong(pointer) else {
                report(.binding, id, field, "It reads a path more than \(A2UIImporter.maximumPathSteps) steps long, so a placeholder stands in.")
                return nil
            }
            guard let model = surface.dataModel else {
                report(.binding, id, field, "It reads \(path) from a data model that wasn't sent, so a placeholder stands in.")
                return nil
            }
            guard let found = model[pointer], found != .null else {
                report(.binding, id, field, "It reads \(path), which the data model doesn't have, so a placeholder stands in.")
                return nil
            }
            return found
        }
        if let call = fields["@call"]?.stringValue {
            report(.functionNotRun, id, field, "Its value comes from \(call), which Layer never runs, so a placeholder stands in.")
            return nil
        }
        return written
    }

    private mutating func string(_ written: OrderedJSON.JSONValue?, of id: String, field: String, at place: Place) -> String? {
        switch value(written, of: id, field: field, at: place) {
        case .string(let text):
            return text
        case .integer(let number):
            return String(number)
        case .number(let number):
            return number.rounded() == number && abs(number) < 1e15 ? String(Int(number)) : String(number)
        case .boolean(let flag):
            return String(flag)
        case nil:
            return nil
        case .some:
            report(.binding, id, field, "Its value isn't text, so a placeholder stands in.")
            return nil
        }
    }

    private mutating func number(_ written: OrderedJSON.JSONValue?, of id: String, field: String, at place: Place) -> Double? {
        let found = value(written, of: id, field: field, at: place)
        return found?.doubleValue ?? found?.stringValue.flatMap { Double($0) }
    }

    private mutating func bool(_ written: OrderedJSON.JSONValue?, of id: String, field: String, at place: Place) -> Bool? {
        value(written, of: id, field: field, at: place)?.boolValue
    }

    private mutating func strings(_ written: OrderedJSON.JSONValue?, of id: String, field: String, at place: Place) -> [String]? {
        let found = value(written, of: id, field: field, at: place)
        return found?.arrayValue?.compactMap(\.stringValue) ?? found?.stringValue.map { [$0] }
    }

    private static func pointer(_ path: String, in scope: String) -> String {
        path.hasPrefix("/") ? path : "\(scope)/\(path)"
    }

    private static func nonEmpty(_ text: String?) -> String? {
        text?.isEmpty == false ? text : nil
    }

    private mutating func look(of id: String, _ component: Component) -> LayerLook {
        guard trustsLayerLook else { return LayerLook() }
        guard let written = component["@metadata"]?.objectValue?["extensions"]?.objectValue?["layer"] else { return LayerLook() }
        guard let fields = written.objectValue else {
            report(.invalidComponent, id, "@metadata.extensions.layer", "Layer's look here isn't an object, so it's ignored.")
            return LayerLook()
        }
        var look = LayerLook()
        func read<Value: Decodable>(_ key: String, as type: Value.Type) -> Value? {
            guard let raw = fields[key] else { return nil }
            if let value = LayerLook.decode(type, from: raw) { return value }
            report(.invalidComponent, id, "@metadata.extensions.layer.\(key)", "Layer's \(key) here can't be read, so it's left as imported.")
            return nil
        }
        look.kind = read("kind", as: ElementKind.self)
        look.frame = read("frame", as: LayerLook.Frame.self)?.rect
        look.rotation = read("rotation", as: Double.self)
        look.width = read("width", as: LayerNode.Sizing.self)
        look.height = read("height", as: LayerNode.Sizing.self)
        look.style = read("style", as: LayerNode.Style.self)
        look.content = read("content", as: LayerLook.Properties.self)?.content
        look.name = read("name", as: String.self)
        look.padding = read("padding", as: LayerNode.Padding.self)
        look.layout = read("layout", as: LayerNode.Layout.self)
        look.pin = read("pin", as: LayerNode.Pin.self)
        look.block = read("block", as: String.self).flatMap(Catalogue.block(id:))
        return look
    }

    private func screenRoot(_ mapped: [LayerNode], isScreen: Bool) -> LayerNode {
        var root = mapped[0]
        if !isScreen {
            root = LayerNode(kind: .group)
            (root.width, root.height) = NaturalSize.defaultSizing(for: .group)
            root.layout = .stack(LayerNode.Stack(axis: .vertical, spacing: rhythm.screen, alignment: .fill))
            root.source = LayerNode.Source(origin: .imported, key: nil)
            root.children = mapped
        }
        root.kind = .group
        root.padding = LayerNode.Padding()
        return root
    }

    private mutating func fix(_ root: inout LayerNode) {
        for issue in TreeValidator.fixGenerated(&root, keepingAtMost: budget.nodes) {
            let id = issue.node.flatMap { componentOfNode[$0] }
            switch issue.kind {
            case .tooDeep:
                report(.tooDeep, id, nil, "It's at the deepest level a design can have, \(TreeRules.maximumDepth), so what it holds is moved up beside it.")
            case .tooMany:
                report(.invalidComponent, id, nil, "The import passes \(TreeRules.maximumNodes) nodes here, so this one and the rest aren't imported.")
            case .notAllowedHere:
                report(.invalidComponent, id, nil, "It can't be where it is, so it isn't imported.")
            case .badGeometry:
                report(.invalidComponent, id, nil, "A number in it that a design can't hold (not a number, negative where a size is meant, or far too large) is brought into range.")
            case .smallText:
                report(.nearestKind, id, nil, "Its text is raised to 11 points, the smallest Layer uses.")
            case .smallControl:
                report(.nearestKind, id, nil, "It's raised to 44 points high, the least a control can be.")
            case .clipped:
                report(.nearestKind, id, nil, "It goes past its screen.")
            case .tabBarsMerged(let dropped):
                report(.nearestKind, id, nil, TabBars.mergedReport(dropped: dropped))
            }
        }
    }
}

private struct LayerLook {
    var kind: ElementKind?
    var frame: CGRect?
    var rotation: Double?
    var width: LayerNode.Sizing?
    var height: LayerNode.Sizing?
    var style: LayerNode.Style?
    var content: LayerNode.Content?
    var name: String?
    var padding: LayerNode.Padding?
    var layout: LayerNode.Layout?
    var pin: LayerNode.Pin?
    var block: BlockSpec?

    func apply(to node: inout LayerNode) {
        if let width { node.width = width }
        if let height { node.height = height }
        if let frame { node.frame = frame }
        if let rotation { node.rotation = rotation }
        if let style { node.style = style }
        if let content { node.content = content }
        if let name { node.name = name }
        if let padding { node.padding = padding }
        if let layout { node.layout = layout }
        if let pin { node.pin = pin }
        if let block, node.isContainer {
            let key = node.source?.key.map { $0 + "/" } ?? ""
            node.source = LayerNode.Source(origin: .template, key: key + block.mark)
        }
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from json: OrderedJSON.JSONValue) -> Value? {
        guard let data = try? JSONEncoder().encode(json) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    struct Frame: Decodable {
        var rect: CGRect

        init(from decoder: any Decoder) throws {
            if let numbers = try? [CGFloat](from: decoder), numbers.count == 4 {
                rect = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
            } else {
                rect = try CGRect(from: decoder)
            }
        }
    }

    struct Properties: Decodable {
        var content: LayerNode.Content

        init(from decoder: any Decoder) throws {
            content = try LayerNode.Content(properties: decoder)
        }
    }
}

private struct Markdown {
    var words: String
    var isHeading: Bool

    init(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        isHeading = !trimmed.contains(where: \.isNewline) && (trimmed.hasPrefix("# ") || trimmed.hasPrefix("## "))
        words = trimmed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { Self.plain(String($0)) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func plain(_ line: String) -> String {
        line.replacing(#/^\s{0,3}#{1,6}\s+/#, with: "")
            .replacing(#/^\s{0,3}>\s?/#, with: "")
            .replacing(#/\[([^\]]*)\]\([^)]*\)/#) { $0.output.1 }
            .replacing(#/\*\*|__|~~|`/#, with: "")
            .replacing(#/\*(\S[^*]*?)\*/#) { $0.output.1 }
            .replacing(#/(^|[^\p{L}\p{N}_])_(\S[^_]*?)_(?=$|[^\p{L}\p{N}_])/#) { $0.output.1 + $0.output.2 }
    }
}

private extension LayerNode.Layout {
    var stackAxis: LayerNode.Axis? {
        if case .stack(let stack) = self { return stack.axis }
        return nil
    }
}
