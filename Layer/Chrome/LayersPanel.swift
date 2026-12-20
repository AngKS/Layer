import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LayersPanel: View {
    @Environment(AppModel.self) private var model
    @State private var codeScreenID: TreeScreen.ID?
    var isSheet = false
    var maxHeight: CGFloat = 560

    var body: some View {
        let content = VStack(spacing: 0) {
            tabs
                .padding(12)
            switch model.panelTab {
            case .layers: LayersList()
            case .code: CodePane(screenID: $codeScreenID)
            }
        }
        if isSheet {
            content
                .padding(.top, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            content
                .frame(width: 300)
                .frame(maxHeight: min(560, maxHeight), alignment: .top)
                .background(.background, in: .rect(cornerRadius: 26, style: .continuous))
                .clipShape(.rect(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.10), radius: 22, y: 8)
                .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            tab("Layers", .layers)
            tab("Code", .code)
        }
        .padding(3)
        .background(Color(uiColor: .tertiarySystemFill), in: .capsule)
    }

    private func tab(_ title: String, _ tab: AppModel.PanelTab) -> some View {
        let isActive = model.panelTab == tab
        return Button {
            withAnimation(.snappy(duration: 0.2)) { model.panelTab = tab }
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(isActive ? Color(uiColor: .systemBackground) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private struct LayersList: View {
    @Environment(AppModel.self) private var model
    @State private var openContainers: Set<UUID> = []

    private struct Branch {
        var line: LayerLine
        var children: [Branch]
    }

    private static func branches(_ lines: [LayerLine]) -> [Branch] {
        var position = 0
        func level(_ depth: Int) -> [Branch] {
            var result: [Branch] = []
            while position < lines.count, lines[position].depth >= depth {
                let line = lines[position]
                position += 1
                result.append(Branch(line: line, children: line.depth == depth ? level(depth + 1) : []))
            }
            return result
        }
        return level(0)
    }

    var body: some View {
        let store = model.store
        let tree = store.tree, index = store.index
        let selection = model.selection
        let hovered = model.hovered
        let open = model.enteredGroups.union(openContainers)
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tree.screens) { screen in
                    let target = CanvasSelection.screen(screen.id)
                    LayerHeadingRow(
                        model: model, countedAs: screen.id, name: screen.name, symbol: tree.device(of: screen).size.width > 600 ? "ipad" : "iphone",
                        target: target, isSelected: selection?.contains(target) == true, isHovered: hovered == target
                    )
                    .equatable()
                    branch(Self.branches(LayerRows.lines(on: .screen(screen.id), in: tree, index: index, open: open)),
                           open: open, parent: nil, selection: selection, hovered: hovered)
                }
                let drawings = LayerRows.drawings(in: tree).compactMap { id in
                    index.node(id, in: tree).flatMap { LayerRows.line(for: $0, in: .canvas, index: index) }
                }
                let floating = Self.branches(LayerRows.lines(on: .canvas, in: tree, index: index, open: open))
                if let first = drawings.first?.id ?? floating.first?.line.id {
                    LayerHeadingRow(model: model, countedAs: first, name: "Canvas", symbol: "square.dashed", target: nil, isSelected: false, isHovered: false)
                        .equatable()
                    if !drawings.isEmpty {
                        LayerSubheading(name: "Drawings")
                        ForEach(drawings) { line in
                            plainRow(line, selection: selection, hovered: hovered)
                        }
                    }
                    if !drawings.isEmpty, !floating.isEmpty { LayerSubheading(name: "Elements") }
                    branch(floating, open: open, parent: nil, selection: selection, hovered: hovered)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 14)
        }
        .reorderContainer(for: LayerItem.self, in: LayerDropList.self) { difference in
            move(difference)
        }
        .dragContainer(for: LayerItem.self) { ids in ids.map(LayerItem.init) }
    }

    private func move(_ difference: ReorderDifference<UUID, LayerDropList>) {
        let list = difference.destination.collectionID
        let row: UUID? = switch difference.destination.position {
        case .before(let id): list.landing(before: id)
        case .end: list.landing(before: nil)
        }
        LayerRows.drop(difference.sources, in: list.list, above: row, layoutOrder: list.isLayoutOrder, store: model.store)
    }

    private func branch(
        _ nodes: [Branch], open: Set<UUID>, parent: (list: LayerList, container: LayerLine)?,
        selection: CanvasSelection?, hovered: CanvasSelection?
    ) -> AnyView {
        var runs: [[(index: Int, node: Branch)]] = [[]]
        for (index, node) in nodes.enumerated() {
            runs[runs.count - 1].append((index, node))
            if node.line.isOpen { runs.append([]) }
        }
        let lines = nodes.map(\.line)
        let isLayoutOrder = lines.first?.isLayoutOrder ?? false
        return AnyView(Group {
            ForEach(Array(runs.enumerated()), id: \.offset) { runIndex, run in
                if let list = lines.first?.list {
                    let dropList = LayerDropList(list: list, endsBefore: runs[(runIndex + 1)...].first?.first?.node.line.id, isLayoutOrder: isLayoutOrder)
                    ForEach(run, id: \.node.line.id) { index, node in
                        row(node.line, selection: selection, hovered: hovered)
                            .modifier(MoveActions(
                                model: model, id: node.line.id, list: list, siblings: lines, index: index,
                                intoContainerAbove: index > 0 && lines[index - 1].isContainer ? lines[index - 1] : nil,
                                outOf: parent
                            ))
                    }
                    .reorderable(collectionID: dropList)
                }
                if let last = run.last, last.node.line.isOpen {
                    branch(last.node.children, open: open, parent: (last.node.line.list, last.node.line), selection: selection, hovered: hovered)
                }
            }
        })
    }

    @ViewBuilder
    private func row(_ line: LayerLine, selection: CanvasSelection?, hovered: CanvasSelection?) -> some View {
        if line.isContainer {
            let target = CanvasSelection.element(line.ref)
            ContainerLayerRow(
                model: model, line: line,
                isHeldOpen: line.isOpen && !openContainers.contains(line.id),
                isSelected: selection?.contains(target) == true, isHovered: hovered == target,
                toggleOpen: { id in
                    if openContainers.contains(id) { openContainers.remove(id) } else { openContainers.insert(id) }
                }
            )
            .equatable()
            .modifier(DropIntoContainer(isClosed: !line.isOpen, model: model, container: line.id))
        } else {
            plainRow(line, selection: selection, hovered: hovered)
        }
    }

    private func plainRow(_ line: LayerLine, selection: CanvasSelection?, hovered: CanvasSelection?) -> some View {
        let target = CanvasSelection.element(line.ref)
        return LayerRow(model: model, line: line, isSelected: selection?.contains(target) == true, isHovered: hovered == target)
            .equatable()
    }
}

struct LayerDropList: Hashable, Sendable {
    var list: LayerList
    var endsBefore: UUID?
    var isLayoutOrder = false

    func landing(before id: UUID?) -> UUID? {
        id ?? endsBefore
    }
}

private struct MoveActions: ViewModifier {
    let model: AppModel
    let id: UUID
    let list: LayerList
    let siblings: [LayerLine]
    let index: Int
    let intoContainerAbove: LayerLine?
    let outOf: (list: LayerList, container: LayerLine)?

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if index > 0 { Button("Move Up") { run(above: siblings[index - 1].id) } }
            if index + 1 < siblings.count { Button("Move Down") { run(above: index + 2 < siblings.count ? siblings[index + 2].id : nil) } }
            if let container = intoContainerAbove {
                Button("Move Into \(container.name) Above") {
                    withAnimation(.snappy) { _ = model.store.moveLayerToTop(id, of: .node(container.id)) }
                }
            }
            if let outOf {
                Button("Move Out of \(outOf.container.name)") {
                    withAnimation(.snappy) {
                        _ = LayerRows.drop([id], in: outOf.list, above: outOf.container.id, layoutOrder: outOf.container.isLayoutOrder, store: model.store)
                    }
                }
            }
        }
    }

    private func run(above row: UUID?) {
        withAnimation(.snappy) {
            _ = LayerRows.drop([id], in: list, above: row, layoutOrder: siblings.first?.isLayoutOrder ?? false, store: model.store)
        }
    }
}

private struct DropIntoContainer: ViewModifier {
    let isClosed: Bool
    let model: AppModel
    let container: UUID

    func body(content: Content) -> some View {
        if isClosed {
            content.dropDestination(for: LayerItem.self) { items, _ in
                let store = model.store
                var moved = false
                store.asOneStep {
                    for item in items { moved = store.moveLayerToTop(item.id, of: .node(container)) || moved }
                }
                return moved
            }
        } else {
            content
        }
    }
}

struct LayerItem: Identifiable, Sendable, Codable, Transferable {
    var id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

@MainActor
private func pickLayer(_ selection: CanvasSelection, in model: AppModel) {
    model.pickInList(selection)
}

@MainActor
private func hoverLayer(_ target: CanvasSelection?, _ isInside: Bool, in model: AppModel) {
    guard let target else { return }
    if isInside {
        model.isHoveringList = true
        model.hovered = target
    } else if model.hovered == target {
        model.isHoveringList = false
        model.hovered = nil
    }
}

private func rowFill(isSelected: Bool, isHovered: Bool) -> Color {
    if isSelected { return Color(uiColor: .secondarySystemFill) }
    if isHovered { return Color.accentColor.opacity(0.10) }
    return .clear
}

private struct LayerSubheading: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 12)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct LayerHeadingRow: View, Equatable {
    let model: AppModel
    let countedAs: UUID
    let name: String
    let symbol: String
    let target: CanvasSelection?
    let isSelected: Bool
    let isHovered: Bool

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.countedAs == b.countedAs && a.name == b.name && a.symbol == b.symbol
            && a.target == b.target && a.isSelected == b.isSelected && a.isHovered == b.isHovered
    }

    var body: some View {
        #if DEBUG
        let _ = LayersPanelWork.rowBuilt(countedAs)
        #endif
        Button {
            if let target { pickLayer(target, in: model) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 20)
                Text(name)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(rowFill(isSelected: isSelected, isHovered: isHovered), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hoverLayer(target, $0, in: model) }
        .onDisappear { hoverLayer(target, false, in: model) }
        .disabled(target == nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private let layerIndent: CGFloat = 16

@MainActor
private func rowToggle(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
}

@MainActor
@ViewBuilder
private func rowToggles(
    model: AppModel, ref: NodeRef, name: String,
    isLocked: Bool, isHidden: Bool, isLockedByGroup: Bool, isSelected: Bool
) -> some View {
    let locked = isLocked || isLockedByGroup
    if isSelected || locked {
        rowToggle(locked ? "Unlock \(name)" : "Lock \(name)", symbol: locked ? "lock.fill" : "lock.open") { model.toggleLock(ref) }
    }
    if isSelected || isHidden {
        rowToggle(isHidden ? "Show \(name)" : "Hide \(name)", symbol: isHidden ? "eye.slash" : "eye") { model.toggleHidden(ref) }
    }
}

private struct LayerRow: View, Equatable {
    let model: AppModel
    let line: LayerLine
    let isSelected: Bool
    let isHovered: Bool

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.line == b.line && a.isSelected == b.isSelected && a.isHovered == b.isHovered
    }

    var body: some View {
        #if DEBUG
        let _ = LayersPanelWork.rowBuilt(line.id)
        #endif
        HStack(spacing: 0) {
            Button {
                pickLayer(.element(line.ref), in: model)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: line.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    Text(line.name)
                        .font(.system(size: 14))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .padding(.leading, 12 + CGFloat(line.depth) * layerIndent)
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(line.name)
            .accessibilityValue(rowValue(
                isGroup: false, isHidden: line.isHidden, isDimmed: line.isDimmed,
                isLocked: line.isLocked, isLockedByGroup: line.isLockedByAncestor
            ))
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            rowToggles(
                model: model, ref: line.ref, name: line.name, isLocked: line.isLocked,
                isHidden: line.isHidden, isLockedByGroup: line.isLockedByAncestor, isSelected: isSelected
            )
            Spacer().frame(width: 4)
        }
        .opacity(line.isDimmed ? 0.5 : 1)
        .background(rowFill(isSelected: isSelected, isHovered: isHovered), in: .rect(cornerRadius: 10))
        .onHover { hoverLayer(.element(line.ref), $0, in: model) }
        .onDisappear { hoverLayer(.element(line.ref), false, in: model) }
    }
}

private struct ContainerLayerRow: View, Equatable {
    let model: AppModel
    let line: LayerLine
    let isHeldOpen: Bool
    let isSelected: Bool
    let isHovered: Bool
    let toggleOpen: (UUID) -> Void

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.line == b.line && a.isHeldOpen == b.isHeldOpen && a.isSelected == b.isSelected && a.isHovered == b.isHovered
    }

    var body: some View {
        #if DEBUG
        let _ = LayersPanelWork.rowBuilt(line.id)
        #endif
        HStack(spacing: 0) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { toggleOpen(line.id) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(line.isOpen ? 90 : 0))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isHeldOpen)
            .accessibilityLabel("Contents")
            .accessibilityValue(line.isOpen ? "Expanded" : "Collapsed")
            .padding(.leading, 2 + CGFloat(line.depth) * layerIndent)

            Button {
                pickLayer(.element(line.ref), in: model)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: line.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                    Text(line.name)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(line.name)
            .accessibilityValue(rowValue(
                isGroup: true, isHidden: line.isHidden, isDimmed: line.isDimmed,
                isLocked: line.isLocked, isLockedByGroup: line.isLockedByAncestor
            ))
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            rowToggles(
                model: model, ref: line.ref, name: line.name, isLocked: line.isLocked,
                isHidden: line.isHidden, isLockedByGroup: line.isLockedByAncestor, isSelected: isSelected
            )
            Spacer().frame(width: 4)
        }
        .opacity(line.isDimmed ? 0.5 : 1)
        .background(rowFill(isSelected: isSelected, isHovered: isHovered), in: .rect(cornerRadius: 10))
        .onHover { hoverLayer(.element(line.ref), $0, in: model) }
        .onDisappear { hoverLayer(.element(line.ref), false, in: model) }
    }
}

func rowValue(isGroup: Bool, isHidden: Bool, isDimmed: Bool, isLocked: Bool, isLockedByGroup: Bool) -> String {
    var parts: [String] = []
    if isGroup { parts.append("Group") }
    if isHidden { parts.append("Hidden") } else if isDimmed { parts.append("Hidden by its group") }
    if isLocked { parts.append("Locked") } else if isLockedByGroup { parts.append("Locked by its group") }
    return parts.joined(separator: ", ")
}

struct CodePane: View {
    @Environment(AppModel.self) private var model
    @Binding var screenID: TreeScreen.ID?
    @State private var preview = CodePreview()

    var body: some View {
        let tree = model.store.tree
        if let screen = tree.screens.first(where: { $0.id == screenID }) ?? tree.screens.first {
            let context = SwiftUICodeGenerator.Context(tree)
            let shown = CodePreview.Shown(screen: screen, context: context, settings: tree.settings.code)
            HStack {
                Menu {
                    ForEach(tree.screens) { other in
                        Button(SwiftUICodeGenerator.fileName(for: other, in: context)) { screenID = other.id }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text")
                            .foregroundStyle(.secondary)
                        Text(SwiftUICodeGenerator.fileName(for: screen, in: context))
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
                Spacer()
                CodeOptionsMenu()
                CopyButton(text: preview.source)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            CodeView(lines: preview.lines)
                .task(id: shown) { await preview.show(shown) }
        }
    }
}

@MainActor @Observable
final class CodePreview {
    struct Shown: Equatable {
        var screen: TreeScreen
        var context: SwiftUICodeGenerator.Context
        var settings: CodeSettings

        var source: String {
            SwiftUICodeGenerator.code(for: screen, in: context, settings: settings)
        }
    }

    static let settle: Duration = .milliseconds(300)

    private(set) var source = ""
    private(set) var lines: [AttributedString] = []
    @ObservationIgnored private var shown: Shown?

    func show(_ wanted: Shown) async {
        guard wanted != shown else { return }
        if shown?.screen.id == wanted.screen.id {
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled else { return }
        }
        shown = wanted
        source = wanted.source
        lines = source.components(separatedBy: "\n").map(SwiftHighlighter.attributed)
        #if DEBUG
        LayersPanelWork.codeMade(source, for: wanted.screen.id)
        #endif
    }
}

private struct CodeOptionsMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.store.canvas.code
        Menu {
            Picker("Layout", selection: binding(\.layout, settings.layout)) {
                ForEach(CodeSettings.Layout.allCases, id: \.self) { layout in
                    Text(layout.name).tag(layout)
                }
            }
            Toggle("Include Preview", isOn: binding(\.includesPreview, settings.includesPreview))
            Toggle("Title as Navigation Title", isOn: binding(\.usesNavigationTitle, settings.usesNavigationTitle))
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Code Options")
        .padding(.trailing, 6)
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<CodeSettings, Value>, _ value: Value) -> Binding<Value> {
        Binding(get: { value }, set: { new in model.store.updateCanvas { $0.code[keyPath: keyPath] = new } })
    }
}

private struct CopyButton: View {
    let text: String
    @State private var didCopy = false

    var body: some View {
        Button {
            UIPasteboard.general.string = text
            didCopy = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                didCopy = false
            }
        } label: {
            Label(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc")
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.primary)
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }
}

private struct CodeView: View {
    let lines: [AttributedString]

    var body: some View {
        ScrollView([.vertical, .horizontal]) {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text("\(index + 1)")
                            .foregroundStyle(.secondary)
                            .frame(width: 22, alignment: .trailing)
                        Text(line)
                    }
                    .lineLimit(1)
                }
            }
            .font(.system(size: 12.5, design: .monospaced))
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
    }
}

#if DEBUG
@MainActor
enum LayersPanelWork {
    private static var rowCounts: [UUID: Int] = [:]
    private static var codeCounts: [UUID: Int] = [:]
    private static var codesMade: [UUID: String] = [:]

    static func rowBuilt(_ id: UUID) { rowCounts[id, default: 0] += 1 }

    static func rows(of id: UUID) -> Int { rowCounts[id] ?? 0 }

    static func codeMade(_ code: String, for screen: UUID) {
        codeCounts[screen, default: 0] += 1
        codesMade[screen] = code
    }

    static func codes(for screen: UUID) -> Int { codeCounts[screen] ?? 0 }

    static func lastCode(for screen: UUID) -> String { codesMade[screen] ?? "" }
}
#endif
