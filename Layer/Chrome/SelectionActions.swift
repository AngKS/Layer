import ImagePlayground
import SwiftUI
import UIKit

struct SelectionActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @State private var size = CGSize(width: 220, height: 50)
    @State private var prompt = ""
    @FocusState private var isTypingPrompt: Bool
    @State private var keyboardTop: CGFloat?
    @State private var lastIconEnd: CGFloat = 0
    @State private var trailingGroupEnd: CGFloat?

    var body: some View {
        if !model.isAdjusting, let rect = model.selectionViewRect {
            bar
                .coordinateSpace(.named(Self.barSpace))
                .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
                .reportsChromeFrame("selection actions", to: model)
                .frame(maxWidth: room)
                .position(position(above: rect))
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                .animation(.smooth(duration: 0.25), value: keyboardTop)
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                    keyboardTop = Self.keyboardTop(note)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                    keyboardTop = nil
                }
        }
    }

    private static func keyboardTop(_ note: Notification) -> CGFloat? {
        guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let window = UIApplication.shared.connectedScenes
                  .compactMap({ $0 as? UIWindowScene })
                  .flatMap(\.windows)
                  .first(where: \.isKeyWindow)
        else { return nil }
        let local = window.convert(frame, from: window.screen.coordinateSpace)
        guard local.minY < window.bounds.maxY, local.width >= window.bounds.width * 0.5 else { return nil }
        return local.minY
    }

    private var bar: some View {
        @Bindable var model = model
        let isLocked = model.isSelectionLocked
        let selected = model.selectedNode
        return ToolbarPill {
            if isLocked {
                ToolButton(symbol: "lock.open", label: "Unlock") { model.setSelectionLocked(false) }
                    .keyboardShortcut("l", modifiers: .command)
            } else if selected?.node.kind == .drawing {
                drawingActions
            } else if model.selection?.isSeveral == true {
                severalActions
            } else {
                if selected?.node.isContainer == true {
                    ToolButton(symbol: "rectangle.3.group.dashed", label: "Ungroup") {
                        withAnimation(.smooth(duration: 0.25)) { model.ungroupSelection() }
                    }
                    .keyboardShortcut("g", modifiers: [.command, .option, .shift])
                }
                if let selected, selected.node.kind.hasText {
                    ToolButton(symbol: "character.cursor.ibeam", label: "Edit text", isActive: model.isEditingText) {
                        model.isEditingText = true
                    }
                    .popover(isPresented: $model.isEditingText, arrowEdge: .bottom) {
                        TextEditor(id: selected.node.id)
                    }
                }
                if supportsImagePlayground, let selected, selected.node.kind == .image {
                    ToolButton(symbol: "apple.image.playground", label: "Make a new picture in Image Playground") {
                        model.remakeImageWithPlayground(selected.ref)
                    }
                }
                if let id = model.selectedScreenID {
                    ScreenEditField(screen: id).id(id)
                }
                ToolButton(symbol: "paintbrush", label: "Format selection", isActive: model.isInspectorOpen) {
                    withAnimation(.smooth(duration: 0.3)) { model.isInspectorOpen.toggle() }
                }
                if model.canDuplicateSelection {
                    ToolButton(symbol: "plus.square.on.square", label: "Duplicate") {
                        withAnimation(.smooth(duration: 0.25)) { model.duplicateSelection() }
                    }
                    .keyboardShortcut("d", modifiers: .command)
                }
                if model.canLockSelection {
                    ToolButton(symbol: "lock", label: "Lock") { model.setSelectionLocked(true) }
                        .keyboardShortcut("l", modifiers: .command)
                }
                if case .element = model.selection {
                    arrangeMenu
                }
                ToolButton(symbol: "trash", label: "Delete selection") {
                    withAnimation(.smooth(duration: 0.3)) { model.deleteSelection() }
                }
                .keyboardShortcut(.delete, modifiers: .command)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.barSpace)).maxX } action: { lastIconEnd = $0 }
                let offered = model.groupShapesOffered
                if !offered.isEmpty {
                    groupButton(offered)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.barSpace)).maxX } action: {
                            trailingGroupEnd = $0
                        }
                        .onDisappear { trailingGroupEnd = nil }
                }
            }
        }
        .animation(.smooth(duration: 0.2), value: isLocked)
        .onChange(of: model.selection) { prompt = "" }
    }

    @ViewBuilder private var drawingActions: some View {
        TextField("What should this be?", text: $prompt)
            .font(.system(size: 15))
            .textFieldStyle(.plain)
            .submitLabel(.go)
            .focused($isTypingPrompt)
            .onSubmit(convert)
            .padding(.horizontal, 12)
            .frame(width: 240, height: 44)
            .accessibilityLabel("Prompt")
        ToolButton(symbol: "sparkles", label: "Convert drawing") { convert() }
        ToolButton(symbol: "plus.square.on.square", label: "Duplicate") {
            withAnimation(.smooth(duration: 0.25)) { model.duplicateSelection() }
        }
        .keyboardShortcut("d", modifiers: .command)
        ToolButton(symbol: "lock", label: "Lock") { model.setSelectionLocked(true) }
            .keyboardShortcut("l", modifiers: .command)
        ToolButton(symbol: "trash", label: "Delete selection") {
            withAnimation(.smooth(duration: 0.3)) { model.deleteSelection() }
        }
        .keyboardShortcut(.delete, modifiers: .command)
    }

    @ViewBuilder private var severalActions: some View {
        groupButton(model.groupShapesOffered)
        ToolButton(symbol: "paintbrush", label: "Format selection", isActive: model.isInspectorOpen) {
            withAnimation(.smooth(duration: 0.3)) { model.isInspectorOpen.toggle() }
        }
        Menu {
            ForEach(ElementLayout.Alignment.allCases, id: \.self) { alignment in
                Button(alignment.name, systemImage: alignment.symbol) {
                    withAnimation(.smooth(duration: 0.25)) { model.lineUpSelection(alignment) }
                }
                .disabled(!model.canLineUpSelection(alignment))
            }
            Divider()
            ForEach(ElementLayout.Distribution.allCases, id: \.self) { distribution in
                Button(distribution.name, systemImage: distribution.symbol) {
                    withAnimation(.smooth(duration: 0.25)) { model.lineUpSelection(distribution) }
                }
                .disabled(!model.canLineUpSelection(distribution))
            }
        } label: {
            ToolIcon(symbol: "align.horizontal.left")
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Align")
        ToolButton(symbol: "plus.square.on.square", label: "Duplicate") {
            withAnimation(.smooth(duration: 0.25)) { model.duplicateSelection() }
        }
        .keyboardShortcut("d", modifiers: .command)
        ToolButton(symbol: "lock", label: "Lock") { model.setSelectionLocked(true) }
            .keyboardShortcut("l", modifiers: .command)
        arrangeMenu
        ToolButton(symbol: "trash", label: "Delete selection") {
            withAnimation(.smooth(duration: 0.3)) { model.deleteSelection() }
        }
        .keyboardShortcut(.delete, modifiers: .command)
    }

    private func groupButton(_ offered: [GroupShape]) -> some View {
        let hint = groupHint
        return ZStack {
            Button("Group") { group() }
                .keyboardShortcut("g", modifiers: [.command, .option])
                .hidden()
                .frame(width: 0, height: 0)
            groupMenu(offered, hint: hint)
                .menuOrder(.fixed)
                .disabled(offered.isEmpty)
                .opacity(offered.isEmpty ? 0.35 : 1)
                .accessibilityLabel("Group")
                .accessibilityHint(offered.isEmpty ? hint : "")
        }
    }

    @ViewBuilder private func groupMenu(_ offered: [GroupShape], hint: String) -> some View {
        let items = ForEach(GroupShape.allCases, id: \.self) { shape in
            Button(shape.title, systemImage: shape.symbol) { group(as: shape) }
                .disabled(!offered.contains(shape))
                .accessibilityHint(offered.contains(shape) ? "" : hint)
        }
        if offered.contains(.group) {
            Menu { items } label: { ToolIcon(symbol: "rectangle.3.group") } primaryAction: { group() }
        } else {
            Menu { items } label: { ToolIcon(symbol: "rectangle.3.group") }
        }
    }

    private func group(as shape: GroupShape = .group) {
        withAnimation(.smooth(duration: 0.25)) { model.groupSelection(as: shape) }
    }

    private var groupHint: String {
        let hosts = Set(model.selectedThings.compactMap { thing -> NodeRef.Host? in
            if case .element(let ref) = thing { ref.host } else { nil }
        })
        return hosts.count > 1 ? "Things on different screens can't be grouped" : ""
    }

    private var arrangeMenu: some View {
        ZStack {
            ForEach(DesignStore.Arrangement.allCases, id: \.self) { arrangement in
                Button(arrangement.name) { arrange(arrangement) }
                    .keyboardShortcut(arrangement.shortcut)
            }
            .hidden()
            .frame(width: 0, height: 0)
            Menu {
                ForEach(DesignStore.Arrangement.allCases, id: \.self) { arrangement in
                    Button(arrangement.name, systemImage: arrangement.symbol) { arrange(arrangement) }
                        .disabled(!model.canArrangeSelection(arrangement))
                }
            } label: {
                ToolIcon(symbol: "square.3.layers.3d")
            }
            .menuOrder(.fixed)
            .accessibilityLabel("Arrange")
        }
    }

    private func arrange(_ arrangement: DesignStore.Arrangement) {
        withAnimation(.smooth(duration: 0.25)) { model.arrangeSelection(arrangement) }
    }

    private func convert() {
        isTypingPrompt = false
        model.convertSelection(prompt: prompt)
        prompt = ""
    }

    private var sides: (left: CGFloat, right: CGFloat) {
        let besideCanvas = !model.isCompactSizeClass
        let left: CGFloat = besideCanvas && model.isLayersOpen ? 20 + 300 + 12 : 12
        let right: CGFloat = model.canvasSize.width - (besideCanvas && model.isInspectorOpen ? 20 + 300 + 12 : 12)
        return (left, right)
    }

    private var room: CGFloat? {
        let (left, right) = sides
        return model.canvasSize.width > 0 ? max(0, right - left) : nil
    }

    private func position(above rect: CGRect) -> CGPoint {
        let view = model.canvasSize
        let gap: CGFloat = 16
        let top = model.topBarBottom + 8
        var y = rect.minY - gap - size.height / 2
        if y - size.height / 2 < top {
            y = rect.maxY + gap + size.height / 2
            if y + size.height / 2 > view.height - 100 { y = max(rect.minY, top) + gap + size.height / 2 }
        }
        let (left, right) = sides
        if let keyboardTop, y + size.height / 2 > keyboardTop - 12 {
            y = max(keyboardTop - 12 - size.height / 2, top + size.height / 2)
        }
        let trailing = trailingGroupEnd.map { max(0, $0 - lastIconEnd) } ?? 0
        let half = (size.width - trailing) / 2
        let x = min(max(rect.midX, left + half), max(right - half, left + half))
        let whole = size.width / 2
        return CGPoint(x: min(x + trailing / 2, max(right - whole, left + whole)), y: y)
    }

    nonisolated private static let barSpace = "SelectionActions.bar"
}

private struct TextEditor: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    @State private var edit: DesignStore.Edit?

    var body: some View {
        TextField(
            model.selectedNode?.node.kind.layerName ?? "Text",
            text: Binding(
                get: { model.selectedNode?.node.content.text ?? "" },
                set: { text in model.store.act(for: edit) { model.store.update(id) { $0.content.text = text } } }
            ),
            axis: .vertical
        )
        .lineLimit(1...6)
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 320)
        .onAppear {
            guard edit?.isOpen != true else { return }
            edit = model.store.beginEdit()
            model.store.name(edit, String(localized: "Typing"))
        }
        .onDisappear {
            if let edit { model.store.endEdit(edit) }
            edit = nil
        }
    }
}

extension GroupShape {
    var symbol: String {
        switch self {
        case .group: "rectangle.3.group"
        case .row: "rectangle.split.3x1"
        case .column: "rectangle.split.1x2"
        case .grid: "square.grid.2x2"
        case .card: ElementKind.card.symbol
        }
    }
}

private extension DesignStore.Arrangement {
    var shortcut: KeyboardShortcut {
        switch self {
        case .front: KeyboardShortcut("]", modifiers: [.command, .shift])
        case .forward: KeyboardShortcut("]", modifiers: .command)
        case .backward: KeyboardShortcut("[", modifiers: .command)
        case .back: KeyboardShortcut("[", modifiers: [.command, .shift])
        }
    }
}
