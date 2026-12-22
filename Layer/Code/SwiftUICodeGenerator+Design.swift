import Foundation

extension SwiftUICodeGenerator {
    static func componentTypeNames(for components: [UserComponent], screens: [TreeScreen]) -> [UUID: String] {
        var used = Set(typeNames(for: screens).values.map { $0.lowercased() })
        used.insert("components")
        used.insert("designtokens")
        var names: [UUID: String] = [:]
        for component in components {
            let base = component.typeName
            var name = base
            var number = 2
            while used.contains(name.lowercased()) {
                name = "\(base)\(number)"
                number += 1
            }
            used.insert(name.lowercased())
            names[component.id] = name
        }
        return names
    }

    static func referencedComponents(in root: LayerNode, context: Context) -> [UserComponent] {
        var ids: [UUID] = []
        func walk(_ node: LayerNode) {
            if let id = node.instance?.componentID, !ids.contains(id) { ids.append(id) }
            for child in node.children { walk(child) }
        }
        walk(root)
        return ids.compactMap { id in context.components.first { $0.id == id } }
    }

    static func controlStateModifiers(_ node: LayerNode) -> [String] {
        switch node.controlState {
        case .normal:
            return []
        case .disabled:
            return ["    .disabled(true)"]
        case .selected:
            return [
                "    .overlay {",
                "        RoundedRectangle(cornerRadius: 8)",
                "            .strokeBorder(Color.accentColor, lineWidth: 2)",
                "    }",
            ]
        case .error:
            return [
                "    .overlay {",
                "        RoundedRectangle(cornerRadius: 8)",
                "            .strokeBorder(Color.red, lineWidth: 2)",
                "    }",
                "    .tint(.red)",
            ]
        }
    }

    static func decorate(_ lines: [String], node: LayerNode, typeNames: [UUID: String]) -> [String] {
        guard !lines.isEmpty else { return lines }
        guard let interaction = node.interaction else { return lines }
        let destination = interaction.screenID.flatMap { typeNames[$0] }
        guard destination != nil || interaction.isDismiss else { return lines }
        let isButton = Array(lines.prefix(2)) == ["Button {", "} label: {"]
        func button(_ action: String) -> [String] {
            if isButton { return ["Button { \(action) } label: {"] + lines.dropFirst(2) }
            return ["Button { \(action) } label: {"] + indented(lines) + ["}", ".buttonStyle(.plain)"]
        }
        switch interaction {
        case .push:
            let link = ["NavigationLink {"] + (destination.map { ["    \($0)()"] } ?? []) + ["} label: {"]
            return isButton ? link + lines.dropFirst(2) : link + indented(lines) + ["}", ".buttonStyle(.plain)"]
        case .presentSheet(let screenID, _):
            return button("showsSheet\(sheetToken(screenID)) = true")
        case .fullScreenCover(let screenID, _):
            return button("showsCover\(sheetToken(screenID)) = true")
        case .switchTab(let screenID, _):
            return button("showsTab\(sheetToken(screenID)) = true")
        case .dismiss:
            return button("dismiss()")
        }
    }

    static func pushedScreens(in content: TreeContent) -> Set<UUID> {
        var ids: Set<UUID> = []
        func walk(_ node: LayerNode) {
            if case .push(let id, _) = node.interaction { ids.insert(id) }
            node.children.forEach(walk)
        }
        content.screens.forEach { walk($0.root) }
        content.components.forEach { walk($0.root) }
        if let start = content.resolvedStartScreenID { ids.remove(start) }
        return ids
    }

    static func sheetToken(_ id: UUID) -> String {
        String(id.uuidString.filter(\.isHexDigit).prefix(8))
    }

    static func screenStorage(for screen: TreeScreen, in context: Context, isComponent: Bool = false) -> [String] {
        var lines: [String] = []
        if holdsDismiss(in: screen.root) {
            lines.append("    @Environment(\\.dismiss) private var dismiss")
        }
        for id in sheetIDs(in: screen.root) {
            lines.append("    @State private var showsSheet\(sheetToken(id)) = false")
        }
        for id in coverIDs(in: screen.root) {
            lines.append("    @State private var showsCover\(sheetToken(id)) = false")
        }
        for id in tabIDs(in: screen.root, components: context.components) {
            lines.append(isComponent
                ? "    var showsTab\(sheetToken(id)): Binding<Bool> = .constant(false)"
                : "    @State private var showsTab\(sheetToken(id)) = false")
        }
        return lines
    }

    static func holdsDismiss(in node: LayerNode) -> Bool {
        if node.interaction?.isDismiss == true { return true }
        return node.children.contains(where: holdsDismiss(in:))
    }

    static func holdsPush(in node: LayerNode, components: [UserComponent]) -> Bool {
        if case .push = node.interaction { return true }
        if let instance = node.instance, let component = ComponentResolver.component(instance.componentID, in: components) {
            return holdsPush(in: component.root, components: components)
        }
        return node.children.contains { holdsPush(in: $0, components: components) }
    }

    static func sheetIDs(in node: LayerNode) -> [UUID] {
        ids(in: node) { interaction in
            if case .presentSheet(let id, _) = interaction { id } else { nil }
        }
    }

    static func coverIDs(in node: LayerNode) -> [UUID] {
        ids(in: node) { interaction in
            if case .fullScreenCover(let id, _) = interaction { id } else { nil }
        }
    }

    static func tabIDs(in node: LayerNode, components: [UserComponent]) -> [UUID] {
        ids(in: node, components: components) { interaction in
            if case .switchTab(let id, _) = interaction { id } else { nil }
        }
    }

    private static func ids(in node: LayerNode, components: [UserComponent] = [], of screenID: (LayerInteraction) -> UUID?) -> [UUID] {
        var found: [UUID] = []
        func walk(_ node: LayerNode) {
            if let interaction = node.interaction, let id = screenID(interaction), !found.contains(id) { found.append(id) }
            if let component = node.instance.flatMap({ ComponentResolver.component($0.componentID, in: components) }) { walk(component.root) }
            for child in node.children { walk(child) }
        }
        walk(node)
        return found
    }

    static func destinationStubs(for screen: TreeScreen, in context: Context) -> [String] {
        var ids: [UUID] = []
        func walk(_ node: LayerNode) {
            if let id = node.interaction?.screenID, id != screen.id, !ids.contains(id) { ids.append(id) }
            if let component = node.instance.flatMap({ ComponentResolver.component($0.componentID, in: context.components) }) { walk(component.root) }
            for child in node.children { walk(child) }
        }
        walk(screen.root)
        return ids.flatMap { id -> [String] in
            guard let name = context.typeNames[id] else { return [] }
            return ["", "struct \(name): View {", "    var body: some View { EmptyView() }", "}"]
        }
    }

    static func componentSource(_ component: UserComponent, in context: Context, settings: CodeSettings) -> [String] {
        let typeName = context.componentTypeNames[component.id] ?? component.typeName
        let slots = ComponentResolver.overridableNodes(in: component.root)
        var used: Set<String> = []
        let parameters = slots.map { node -> (node: LayerNode, name: String) in
            (node, ComponentResolver.parameterName(for: node, used: &used))
        }
        var root = marked(component.root, parameters: parameters)
        if !root.isContainer {
            let leaf = root
            root = LayerNode(kind: .group)
            root.frame = CGRect(origin: .zero, size: leaf.frame.size)
            root.children = [leaf]
        }
        var screen = TreeScreen(name: typeName, origin: .zero, scale: 1, deviceID: nil, root: root)
        screen.root.layout = component.root.resolvedLayout == .free ? .stack(LayerNode.Stack(axis: .vertical, spacing: 8)) : component.root.layout
        var inside = context
        inside.pushedScreens.insert(screen.id)
        var writer = ScreenWriter(
            screen: screen,
            context: inside,
            settings: CodeSettings(layout: .structure, includesPreview: false, usesNavigationTitle: false),
            isComponent: true
        )
        var body = writer.body()
        for id in tabIDs(in: component.root, components: []) {
            let name = "showsTab\(sheetToken(id))"
            body = body.map { $0.replacingOccurrences(of: "\(name) = true", with: "\(name).wrappedValue = true") }
        }
        for parameter in parameters {
            body = body.map { replacePlaceholders(in: $0, node: parameter.node, name: parameter.name) }
        }
        var lines = ["struct \(typeName): View {"]
        for parameter in parameters {
            lines += defaultLines(for: parameter.node, name: parameter.name)
        }
        lines += screenStorage(for: screen, in: context, isComponent: true)
        lines += ["    var body: some View {"]
        lines += body.map { "        " + $0 }
        lines += ["    }", "}"]
        return lines
    }

    private static func marked(_ root: LayerNode, parameters: [(node: LayerNode, name: String)]) -> LayerNode {
        var node = root
        if let parameter = parameters.first(where: { $0.node.id == node.id }) {
            if node.kind.hasText { node.content.text = "⟨\(parameter.name)⟩" }
            if node.content.symbol != nil { node.content.symbol = "⟨\(parameter.name)⟩" }
            if node.kind == .toggle || node.kind == .checkbox || node.kind == .radio {
                node.name = "⟨\(parameter.name)⟩"
            }
        }
        node.children = node.children.map { marked($0, parameters: parameters) }
        return node
    }

    private static func replacePlaceholders(in line: String, node: LayerNode, name: String) -> String {
        var written = line.replacingOccurrences(of: "\"⟨\(name)⟩\"", with: name)
        if node.kind == .toggle {
            written = written.replacingOccurrences(of: ".constant(true)", with: ".constant(\(name))")
            written = written.replacingOccurrences(of: ".constant(false)", with: ".constant(\(name))")
        }
        if node.kind == .image {
            written = written.replacingOccurrences(of: "Image(\(literal(assetName(node.name) ?? "photo")))", with: "Image(\(name))")
        }
        return written
    }

    private static func defaultLines(for node: LayerNode, name: String) -> [String] {
        if node.kind == .toggle || node.kind == .checkbox || node.kind == .radio {
            return ["    var \(name) = \(node.content.isOn)"]
        }
        if node.kind == .symbol {
            return ["    var \(name) = \(literal(node.content.symbol ?? "star"))"]
        }
        if node.kind == .image {
            return ["    var \(name) = \(literal(assetName(node.name) ?? "photo"))"]
        }
        return ["    var \(name) = \(literal(node.content.text))"]
    }
}

extension SwiftUICodeGenerator.ScreenWriter {
    func holdsPush(in node: LayerNode) -> Bool { Generator.holdsPush(in: node, components: context.components) }

    func sheetModifiers(in root: LayerNode) -> [String] {
        let sheets = Generator.sheetIDs(in: root).compactMap { id in
            presented(id).map { ".sheet(isPresented: $showsSheet\(Generator.sheetToken(id))) { \($0) }" }
        }
        let covers = Generator.coverIDs(in: root).compactMap { id in
            presented(id).map { ".fullScreenCover(isPresented: $showsCover\(Generator.sheetToken(id))) { \($0) }" }
        }
        return sheets + covers
    }

    func switchingTabs(in root: LayerNode, otherwise lines: [String]) -> [String] {
        let tabs = Generator.tabIDs(in: root, components: context.components).compactMap { id in presented(id).map { (id: id, view: $0) } }
        guard !isComponent, let first = tabs.first else { return lines }
        var written = ["if showsTab\(Generator.sheetToken(first.id)) {", "    \(first.view)"]
        for tab in tabs.dropFirst() {
            written += ["} else if showsTab\(Generator.sheetToken(tab.id)) {", "    \(tab.view)"]
        }
        return written + ["} else {"] + Generator.indented(lines) + ["}"]
    }

    private func presented(_ id: UUID) -> String? {
        guard let name = context.typeNames[id] else { return nil }
        let needsStack = context.pushedScreens.contains(id)
            && (settings.usesNavigationTitle || context.screens.first { $0.id == id }.map { holdsPush(in: $0.root) } == true)
        return needsStack ? "NavigationStack { \(name)() }" : "\(name)()"
    }

    func instanceCall(_ node: LayerNode) -> [String] {
        guard let instance = node.instance, let component = ComponentResolver.component(instance.componentID, in: context.components)
        else { return ["EmptyView()"] }
        let typeName = context.componentTypeNames[component.id] ?? component.typeName
        let slots = ComponentResolver.overridableNodes(in: component.root)
        var used: Set<String> = []
        let parameters = slots.map { slot -> (node: LayerNode, name: String) in
            (slot, ComponentResolver.parameterName(for: slot, used: &used))
        }
        let tabs = Generator.tabIDs(in: component.root, components: context.components).map { id in
            let name = "showsTab\(Generator.sheetToken(id))"
            return "\(name): \(isComponent ? "" : "$")\(name)"
        }
        let arguments = parameters.compactMap { parameter -> String? in
            guard let override = instance.override(for: parameter.node.id), !override.isEmpty else { return nil }
            if let isOn = override.isOn { return "\(parameter.name): \(isOn)" }
            if let symbol = override.symbol { return "\(parameter.name): \(SwiftUICodeGenerator.literal(symbol))" }
            if override.imageID != nil { return "\(parameter.name): \(SwiftUICodeGenerator.literal(parameter.name))" }
            if let text = override.text { return "\(parameter.name): \(SwiftUICodeGenerator.literal(text))" }
            return nil
        } + tabs
        if arguments.isEmpty { return ["\(typeName)()"] }
        return ["\(typeName)(\(arguments.joined(separator: ", ")))"]
    }
}
