@_weakLinked import AppIntents
import CoreGraphics
import Foundation

struct AddElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Add Element"
    static let description = IntentDescription(
        """
        Adds an element to a screen in a Layer design and selects it: below what is already there, or at the \
        position and size given, in points from the screen's top-left corner. With On Canvas, or for a sticky \
        note, it goes on the open canvas instead, at canvas points. Look takes the same words as Build Screen, \
        such as “blue, bold, 18pt, radius 12, off, 40%, bordered, centre, shadow”.
        """,
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Kind", description: "What to add: title, body text, button, text field, image, symbol, divider, text, toggle, avatar, checkbox, radio button, progress bar, segmented control, slider, stepper, picker menu, list row, tab bar, search field, secure field, text area, date picker, chips, video or sticky note.")
    var kind: ElementKindChoice

    @Parameter(title: "Text", description: "The words it shows, such as Sign in for a button or Email for a text field. The kind's usual words if not given. For a list, the words separated by /, such as Day / Week / Month. A tab's symbol goes in brackets: Home (house).")
    var text: String?

    @Parameter(title: "Symbol", description: "For a symbol or a list row: the SF Symbol's name, such as heart.fill.")
    var symbol: String?

    @Parameter(title: "Colour", description: "Its fill colour, such as blue. Layer's own colour if not given.")
    var colour: ColourOption?

    @Parameter(title: "Look", description: "Comma-separated look words: a colour name or hex, regular/medium/semibold/bold, a size such as 18pt, radius 12, text white, on/off, a percentage for a progress bar, filled/bordered/plain, square, 4:3, 16:9, 3:4 or any aspect for an image or a video, date, time or date and time for a date picker, left/centre/right, shadow, border red, opacity 50%, value 3, from 1 to 10, step 5, selected Week, options A / B, detail On, symbol bell, chevron/no chevron.")
    var look: String?

    @Parameter(title: "X", description: "Distance of its left edge from the screen's left edge, in points; on the open canvas, from the canvas's left edge in canvas points. Centred if not given.")
    var x: Double?

    @Parameter(title: "Y", description: "Distance of its top edge from the screen's top edge, in points; on the open canvas, from the canvas's top edge in canvas points. Below what is there if not given.")
    var y: Double?

    @Parameter(title: "Width", description: "Its width in points. The kind's usual width if not given.", inclusiveRange: (1, 4000))
    var width: Double?

    @Parameter(title: "Height", description: "Its height in points. The kind's usual height if not given.", inclusiveRange: (1, 4000))
    var height: Double?

    @Parameter(title: "On Canvas", description: "Put it on the open canvas, outside every screen, as loose text or a note beside the screens.", default: false)
    var onCanvas: Bool

    @Parameter(title: "Screen", description: "The screen to add it to. The selected or newest screen if not given. Sticky notes go on the open canvas.")
    var screen: ScreenEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$kind) saying \(\.$text)") {
            \.$screen
            \.$look
            \.$x
            \.$y
            \.$width
            \.$height
            \.$onCanvas
            \.$symbol
            \.$colour
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ElementEntity> & ProvidesDialog {
        guard kind != .drawing else { throw LayerIntentError.drawingsAreDrawn }
        let model: AppModel
        let host: TreeIndex.Host
        var parent: LayerNode?
        if kind == .stickyNote || onCanvas {
            model = try await DesignActions.model(for: screen?.designID)
            host = .canvas
        } else {
            let (found, target) = try await DesignActions.screenOrCurrent(screen)
            model = found
            host = .screen(target.id)
            parent = target.root
            if let refused = Self.refusal(adding: kind, to: target.id, in: model) {
                DesignActions.reveal(.element(refused.ref), in: model)
                guard let entity = DesignActions.entity(for: refused.ref, in: model) else { throw LayerIntentError.elementNotFound }
                return .result(value: entity, dialog: "\(refused.words)")
            }
        }
        let node = Self.node(kind, text: text, symbol: symbol, colour: colour?.colour, look: look, in: parent)
        let ref = try Self.add(node, to: host, in: model, x: x, y: y, width: width, height: height, undoManager: undoManager)
        DesignActions.reveal(.element(ref), in: model)
        guard let entity = DesignActions.entity(for: ref, in: model) else { throw LayerIntentError.elementNotFound }
        return .result(value: entity, dialog: "Added a \(kind.name.lowercased()) to \(entity.screenName).")
    }

    @MainActor
    static func refusal(adding kind: ElementKindChoice, to screenID: TreeScreen.ID, in model: AppModel) -> (ref: NodeRef, words: String)? {
        guard kind.element == .tabBar, let screen = model.store.treeScreen(screenID), let bar = model.store.tabBar(on: screenID) else {
            return nil
        }
        return (NodeRef(host: .screen(screenID), node: bar.id), TabBars.refusal(screen: screen.name, bar: nil))
    }

    @MainActor
    static func node(_ kind: ElementKindChoice, text: String?, symbol: String?, colour: RGBColor?, look: String?,
                     in parent: LayerNode?) -> LayerNode {
        let named = kind == .symbol ? (symbol ?? "star") : kind.element.spec.property(.symbol) != nil ? symbol : nil
        var node = LayerNode.standard(kind.element, in: parent, symbol: named)
        if let text {
            if kind.element.hasText {
                node.content.text = text
            } else if kind != .symbol {
                node.setWords(text)
            }
        }
        if let colour { node.style.tint = colour }
        if let look {
            LookWords.look(from: look.components(separatedBy: ",")).apply(to: &node)
        }
        return node
    }

    @MainActor
    static func add(_ node: LayerNode, to host: TreeIndex.Host, in model: AppModel, x: Double?, y: Double?,
                    width: Double?, height: Double?, undoManager: UndoManager?) throws -> NodeRef {
        let store = model.store
        var node = node
        let parent: NodeParent
        switch host {
        case .canvas:
            let scale = store.tree.screens.last.map(\.scale).flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 0.66
            if let width { node.frame.size.width = CGFloat(width) / scale }
            if let height { node.frame.size.height = CGFloat(height) / scale }
            let middle = model.viewport.canvasPoint(for: CGPoint(x: model.canvasSize.width / 2, y: model.canvasSize.height / 2))
            let size = CGSize(width: node.frame.width * scale, height: node.frame.height * scale)
            let corner = CGPoint(
                x: x.map { CGFloat($0) } ?? (middle.x - size.width / 2).rounded(),
                y: y.map { CGFloat($0) } ?? (middle.y - size.height / 2).rounded()
            )
            node.frame.origin = CGPoint(x: corner.x / scale, y: corner.y / scale)
            node.scale = scale
            parent = .canvas
        case .screen(let screenID):
            guard let screen = store.treeScreen(screenID) else { throw LayerIntentError.screenNotFound }
            guard node.kind.belongsOnScreens else { throw LayerIntentError.cantGoOnScreens }
            if let width {
                node.frame.size.width = CGFloat(width)
                node.width.mode = .fixed
            }
            if let height {
                node.frame.size.height = CGFloat(height)
                node.height.mode = .fixed
            }
            if screen.root.resolvedLayout == .free {
                guard var frame = store.newElementFrame(node.kind, on: screenID) else { throw LayerIntentError.screenNotFound }
                let centre = frame.midX
                if let width {
                    frame.size.width = CGFloat(width)
                    frame.origin.x = (centre - CGFloat(width) / 2).rounded()
                }
                if let height { frame.size.height = CGFloat(height) }
                if let x { frame.origin.x = CGFloat(x) }
                if let y { frame.origin.y = CGFloat(y) }
                node.frame = frame
            }
            parent = .screen(screenID)
        }
        let made = node
        let added = DesignActions.edit(model, undoManager: undoManager, actionName: "Add \(made.kind.layerName)") {
            store.add(made, to: parent)
        }
        guard added else { throw LayerIntentError.designTooLarge }
        return NodeRef(host: host, node: made.id)
    }
}

struct EditElementTextIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Change Element Text"
    static let description = IntentDescription(
        "Changes the words an element shows: a title's text, a button's label, a text field's placeholder, or a segmented control's segments or a tab bar's tabs, separated by /.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to change. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Text", description: "The new words.")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Change the text of \(\.$element) to \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (model, ref, _) = try await DesignActions.nodeOrSelected(element)
        try Self.setText(text, of: ref, in: model, undoManager: undoManager)
        return .result(dialog: "Changed it to “\(text)”.")
    }

    @MainActor
    static func setText(_ text: String, of ref: NodeRef, in model: AppModel, undoManager: UndoManager?) throws {
        guard let node = model.store.placed(ref)?.node else { throw LayerIntentError.elementNotFound }
        let spec = node.kind.spec
        let kind = node.kind.layerName.lowercased()
        guard spec.hasWords, spec.wordsKey != .symbol, let words = spec.property(spec.wordsKey) else {
            throw LayerIntentError.noWords(kind: kind, list: nil)
        }
        let isList = words.type.storage == .texts || words.type.storage == .items
        var reworded = node
        guard !isList || reworded.setWords(text) else { throw LayerIntentError.noWords(kind: kind, list: words.spokenName) }
        DesignActions.edit(model, undoManager: undoManager, actionName: "Change Text") {
            model.store.update(ref.node) { node in
                if isList { node.setWords(text) } else { node.content.text = text }
            }
        }
    }
}

struct StyleElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Style Element"
    static let description = IntentDescription(
        """
        Changes how an element in a Layer design looks: its colour, text colour, font size and weight, text \
        alignment, corner radius, opacity, outline and shadow; whether a toggle, checkbox or radio button is on; \
        how full a progress bar is; a button's style; and a symbol's SF Symbol. Look takes the same words as \
        Build Screen, applied before the other settings. Anything left out stays as it is.
        """,
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to change. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Look", description: "Comma-separated look words, such as “blue, bold, 18pt, radius 12, text white, off, 40%, bordered, centre, shadow, border red, opacity 50%”.")
    var look: String?

    @Parameter(title: "Colour", description: "The fill colour: a button's background, a symbol's ink, a sticky note's paper.")
    var colour: ColourOption?

    @Parameter(title: "Colour Hex", description: "The fill colour as a hex code such as #0A84FF, when no named colour fits.")
    var colourHex: String?

    @Parameter(title: "Text Colour", description: "The colour of the element's words.")
    var textColour: ColourOption?

    @Parameter(title: "Text Colour Hex", description: "The words' colour as a hex code such as #FFFFFF.")
    var textColourHex: String?

    @Parameter(title: "Font Size", description: "Text size in points, from 6 to 400.", inclusiveRange: (6, 400))
    var fontSize: Double?

    @Parameter(title: "Font Weight", description: "Regular, medium, semibold or bold.")
    var weight: FontWeightOption?

    @Parameter(title: "Text Alignment", description: "Left, centre or right.")
    var alignment: TextAlignmentOption?

    @Parameter(title: "Corner Radius", description: "How round the corners are, in points from 0 to 999.", inclusiveRange: (0, 999))
    var cornerRadius: Double?

    @Parameter(title: "Opacity", description: "How solid it is, from 0 (invisible) to 1 (fully solid).", inclusiveRange: (0, 1))
    var opacity: Double?

    @Parameter(title: "Outline Width", description: "Width of an outline round the element in points, 0 for none.", inclusiveRange: (0, 40))
    var borderWidth: Double?

    @Parameter(title: "Outline Colour", description: "The outline's colour.")
    var borderColour: ColourOption?

    @Parameter(title: "Outline Colour Hex", description: "The outline's colour as a hex code such as #D1D1D6.")
    var borderColourHex: String?

    @Parameter(title: "Shadow", description: "Whether the element casts a soft shadow.")
    var shadow: Bool?

    @Parameter(title: "On", description: "For toggles, checkboxes and radio buttons: whether it is on, checked or selected.")
    var isOn: Bool?

    @Parameter(title: "Progress", description: "For progress bars: how full, from 0 to 1.", inclusiveRange: (0, 1))
    var progress: Double?

    @Parameter(title: "Button Style", description: "For buttons: filled, outlined or plain text.")
    var buttonStyle: ButtonLookOption?

    @Parameter(title: "Symbol", description: "For symbols: the SF Symbol's name, such as heart.fill.")
    var symbol: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Style \(\.$element)") {
            \.$look
            \.$colour
            \.$colourHex
            \.$textColour
            \.$textColourHex
            \.$fontSize
            \.$weight
            \.$alignment
            \.$cornerRadius
            \.$opacity
            \.$borderWidth
            \.$borderColour
            \.$borderColourHex
            \.$shadow
            \.$isOn
            \.$progress
            \.$buttonStyle
            \.$symbol
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (model, ref, found) = try await DesignActions.nodeOrSelected(element)
        try style(ref, in: model, undoManager: undoManager)
        return .result(dialog: "Updated the \(found.kind.layerName.lowercased()).")
    }

    @MainActor
    func style(_ ref: NodeRef, in model: AppModel, undoManager: UndoManager?) throws {
        let fill = try ColourOption.resolve(colour, hex: colourHex)
        let ink = try ColourOption.resolve(textColour, hex: textColourHex)
        let outline = try ColourOption.resolve(borderColour, hex: borderColourHex)
        guard let kind = model.store.placed(ref)?.node.kind else { throw LayerIntentError.elementNotFound }
        let words = look.map { LookWords.look(from: $0.components(separatedBy: ",")) }
        let symbolName = symbol?.trimmingCharacters(in: .whitespaces)
        let (fontSize, weight, alignment, cornerRadius, opacity) = (fontSize, weight, alignment, cornerRadius, opacity)
        let (borderWidth, shadow, isOn, progress, buttonStyle) = (borderWidth, shadow, isOn, progress, buttonStyle)
        DesignActions.edit(model, undoManager: undoManager, actionName: "Style \(kind.layerName)") {
            model.store.update(ref.node) { node in
                words?.apply(to: &node)
                if let fill { node.style.tint = fill }
                if let ink { node.style.textColor = ink }
                if let fontSize { node.style.fontSize = CGFloat(fontSize) }
                if let weight { node.style.fontWeight = weight.choice }
                if let alignment { node.style.textAlignment = alignment.choice }
                if let cornerRadius { node.style.cornerRadius = CGFloat(cornerRadius) }
                if let opacity { node.style.opacity = opacity >= 0.995 ? nil : opacity }
                if let borderWidth { node.style.borderWidth = borderWidth > 0 ? CGFloat(borderWidth) : nil }
                if let outline {
                    node.style.borderColor = outline
                    if (node.style.borderWidth ?? 0) == 0 { node.style.borderWidth = 1 }
                }
                if let shadow { node.style.hasShadow = shadow }
                if let isOn { node.set(.isOn, to: .bool(isOn)) }
                if let progress, node.kind.spec.property(.value)?.type == .fraction { node.set(.value, to: .number(progress)) }
                if let buttonStyle { node.set(.buttonLook, to: .text(buttonStyle.look.rawValue)) }
                if let symbolName, !symbolName.isEmpty, node.kind == .symbol { node.content.symbol = symbolName }
            }
        }
    }
}

struct MoveElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Move or Resize Element"
    static let description = IntentDescription(
        """
        Moves or resizes an element. On a screen, positions and sizes are in points from the screen's top-left \
        corner; on the open canvas, in canvas points: the numbers Get Design Layout gives. Anything left out stays as \
        it is. An element in a row, column or grid moves to another place in it, or out of it onto its screen.
        """,
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to move. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "X", description: "Distance of its left edge from the screen's left edge, in points.")
    var x: Double?

    @Parameter(title: "Y", description: "Distance of its top edge from the screen's top edge, in points.")
    var y: Double?

    @Parameter(title: "Width", description: "Its width in points.", inclusiveRange: (1, 4000))
    var width: Double?

    @Parameter(title: "Height", description: "Its height in points.", inclusiveRange: (1, 4000))
    var height: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Move \(\.$element)") {
            \.$x
            \.$y
            \.$width
            \.$height
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (model, ref, found) = try await DesignActions.nodeOrSelected(element)
        try Self.move(ref, in: model, x: x, y: y, width: width, height: height, undoManager: undoManager)
        return .result(dialog: "Moved the \(found.kind.layerName.lowercased()).")
    }

    @MainActor
    static func move(_ ref: NodeRef, in model: AppModel, x: Double?, y: Double?, width: Double?, height: Double?, undoManager: UndoManager?) throws {
        let store = model.store
        guard let placed = store.placed(ref), let shown = store.index[ref.node]?.hostShape.rect else {
            throw LayerIntentError.elementNotFound
        }
        try DesignActions.requireUnlocked(ref, in: model)
        func changed(_ given: Double?, from now: CGFloat) -> CGFloat? {
            guard let given else { return nil }
            let said = (Double(now) * 10).rounded() / 10
            return abs(given - said) <= 0.05 ? nil : CGFloat(given)
        }
        let newX = changed(x, from: shown.minX), newY = changed(y, from: shown.minY)
        let newWidth = changed(width, from: shown.width), newHeight = changed(height, from: shown.height)
        guard newX != nil || newY != nil || newWidth != nil || newHeight != nil else { return }
        var asked = shown
        if let newX { asked.origin.x = newX }
        if let newY { asked.origin.y = newY }
        if let newWidth { asked.size.width = newWidth }
        if let newHeight { asked.size.height = newHeight }
        let frame = ref.host == .canvas ? placed.placement.localRect(for: asked) : asked
        let isPositioned = newX != nil || newY != nil
        let before = store.content
        let outcome = DesignActions.edit(model, undoManager: undoManager, actionName: "Move \(placed.node.kind.layerName)") {
            let outcome = store.move(ref.node, toHostFrame: frame, size: !isPositioned)
            if placed.isLaidOut, isPositioned, outcome == .resized { store.restore(before) }
            return outcome
        }
        if outcome == .refused || (placed.isLaidOut && isPositioned && [.unchanged, .resized].contains(outcome)) {
            throw LayerIntentError.laidOut
        }
    }
}

struct MoveElementToScreenIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Move Element to Screen"
    static let description = IntentDescription(
        """
        Moves an element onto another screen, or off its screen onto the open canvas. X and Y place its top-left \
        corner, in the new screen's points or in canvas points; without them it keeps its place on the canvas.
        """,
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to move. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Screen", description: "The screen to move it onto. Leave out to put it on the open canvas.")
    var screen: ScreenEntity?

    @Parameter(title: "X", description: "Where its left edge goes: points from the screen's left edge, or canvas points on the open canvas.")
    var x: Double?

    @Parameter(title: "Y", description: "Where its top edge goes: points from the screen's top edge, or canvas points on the open canvas.")
    var y: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Move \(\.$element) to \(\.$screen)") {
            \.$x
            \.$y
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ElementEntity> & ProvidesDialog {
        let (model, ref, found) = try await DesignActions.nodeOrSelected(element)
        var targetID: TreeScreen.ID?
        if let screen {
            guard let id = screen.screenID else { throw LayerIntentError.screenNotFound }
            targetID = id
        }
        let moved = try Self.move(ref, toScreen: targetID, x: x, y: y, in: model, undoManager: undoManager)
        guard let entity = DesignActions.entity(for: moved, in: model) else { throw LayerIntentError.elementNotFound }
        DesignActions.reveal(.element(moved), in: model)
        return .result(value: entity, dialog: "Moved the \(found.kind.layerName.lowercased()) to \(entity.screenName).")
    }

    @MainActor
    static func move(_ ref: NodeRef, toScreen screenID: TreeScreen.ID?, x: Double?, y: Double?, in model: AppModel,
                     undoManager: UndoManager?) throws -> NodeRef {
        let store = model.store
        guard let placed = store.placed(ref) else { throw LayerIntentError.elementNotFound }
        try DesignActions.requireUnlocked(ref, in: model)
        let target: TreeIndex.Host
        let points: Placement
        if let screenID {
            guard let screen = store.treeScreen(screenID) else { throw LayerIntentError.screenNotFound }
            guard placed.node.kind.belongsOnScreens else { throw LayerIntentError.cantGoOnScreens }
            target = .screen(screenID)
            points = screen.placement
        } else {
            target = .canvas
            points = Placement(origin: .zero, scale: 1)
        }
        guard target != ref.host else {
            if x != nil || y != nil {
                try MoveElementIntent.move(ref, in: model, x: x, y: y, width: nil, height: nil, undoManager: undoManager)
            }
            return ref
        }
        let drawn = target == .canvas ? placed.placement.scale : 1
        let size = CGSize(width: placed.frame.width * drawn, height: placed.frame.height * drawn)
        let kept = points.localPoint(for: placed.canvasShape.centre)
        let middle = CGPoint(x: x.map { CGFloat($0) + size.width / 2 } ?? kept.x, y: y.map { CGFloat($0) + size.height / 2 } ?? kept.y)
        let isMoved = DesignActions.edit(model, undoManager: undoManager, actionName: "Move \(placed.node.kind.layerName)") {
            store.takeOut(ref.node, to: target, centredAt: points.canvasPoint(for: middle))
        }
        guard isMoved, let moved = store.ref(of: ref.node) else { throw LayerIntentError.elementNotFound }
        return moved
    }
}

struct AlignElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Align Element"
    static let description = IntentDescription(
        "Lines an element up with an edge or the middle of its screen. One that a row, column, grid or overlay places is lined up by that container's alignment instead, as Align in the Format panel does.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to align. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Alignment", description: "Which edge or middle to line it up with: its screen's, or in a row, column, grid or overlay, that container's.")
    var alignment: AlignmentOption

    static var parameterSummary: some ParameterSummary {
        Summary("Align \(\.$element) to the \(\.$alignment)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let (model, ref, _) = try await DesignActions.nodeOrSelected(element)
        try Self.align(ref, in: model, alignment.alignment, undoManager: undoManager)
        return .result()
    }

    @MainActor
    static func align(_ ref: NodeRef, in model: AppModel, _ alignment: ElementLayout.Alignment, undoManager: UndoManager?) throws {
        let store = model.store
        guard store.placed(ref) != nil else { throw LayerIntentError.elementNotFound }
        let thing = CanvasSelection.element(ref)
        switch store.aligning(thing, alignment) {
        case .nothing(.locked):
            throw LayerIntentError.locked
        case .nothing(.offScreen):
            throw LayerIntentError.screenNotFound
        case .nothing(.notTaken(let parent, let takes)):
            throw LayerIntentError.alignmentNotTaken(container: containerName(parent, of: ref, in: store), takes: takes)
        case .nothing(.allPlaced):
            throw LayerIntentError.laidOut
        case .nothing(.gone), .nothing(.screen):
            throw LayerIntentError.elementNotFound
        case .setsLayout, .withItsScreen, .withEachOther:
            _ = DesignActions.edit(model, undoManager: undoManager, actionName: "Align") {
                store.lineUp(thing, alignment)
            }
        }
    }

    @MainActor
    private static func containerName(_ parent: UUID, of ref: NodeRef, in store: DesignStore) -> String {
        let word = switch store.node(parent)?.resolvedLayout {
        case .stack(let stack): stack.axis == .horizontal ? "row" : "column"
        case .grid: "grid"
        case .overlay: "overlay"
        case .free, nil: "container"
        }
        if case .screen? = store.parent(of: ref.node) { return "its screen's \(word)" }
        return word == "overlay" ? "an overlay" : "a \(word)"
    }
}

struct ArrangeElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Change Element Order"
    static let description = IntentDescription(
        "Brings an element to the front, or forward past the next element, or sends it backward past the next element, or to the back, among the elements on its screen or on the open canvas. An element in a group moves among the others in its group, and stays in it. One in a row, column or grid keeps the order it has there. Drawings stay on top.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to move. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Order", description: "Bring to front, bring forward, send backward or send to back.")
    var order: ArrangementOption

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$order) \(\.$element)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let (model, ref, _) = try await DesignActions.nodeOrSelected(element)
        try Self.arrange(ref, in: model, order.arrangement, undoManager: undoManager)
        return .result()
    }

    @MainActor
    static func arrange(_ ref: NodeRef, in model: AppModel, _ arrangement: DesignStore.Arrangement, undoManager: UndoManager?) throws {
        let store = model.store
        guard let placed = store.placed(ref) else { throw LayerIntentError.elementNotFound }
        guard placed.node.kind != .drawing else { throw LayerIntentError.drawingsStayOnTop }
        guard !store.isLocked(.element(ref)) else { throw LayerIntentError.locked }
        switch placed.parentLayout {
        case .stack, .grid: throw LayerIntentError.laidOut
        case .free, .overlay: break
        }
        guard store.canArrange(ref, arrangement) else {
            let isInAContainer = if case .node = store.parent(of: ref.node) { true } else { false }
            throw LayerIntentError.cantGoFurther(withinGroup: isInAContainer)
        }
        DesignActions.edit(model, undoManager: undoManager, actionName: arrangement.name) {
            store.arrange(ref, arrangement)
        }
    }
}

struct DuplicateElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Duplicate Element"
    static let description = IntentDescription("Copies an element, placing the copy a little below and to the right of it.", categoryName: "Elements")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to copy. The selected element if not given.")
    var element: ElementEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Duplicate \(\.$element)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ElementEntity> {
        let (model, ref, _) = try await DesignActions.nodeOrSelected(element)
        let copy = try Self.duplicate(ref, in: model, undoManager: undoManager)
        guard let entity = DesignActions.entity(for: copy, in: model) else { throw LayerIntentError.elementNotFound }
        DesignActions.reveal(.element(copy), in: model)
        return .result(value: entity)
    }

    @MainActor
    static func duplicate(_ ref: NodeRef, in model: AppModel, undoManager: UndoManager?) throws -> NodeRef {
        guard model.store.placed(ref) != nil else { throw LayerIntentError.elementNotFound }
        if let screen = model.store.screenWhoseTabBar(is: ref) {
            throw LayerIntentError.refused(TabBars.refusal(screen: screen.name, bar: nil))
        }
        let copy = DesignActions.edit(model, undoManager: undoManager, actionName: "Duplicate") {
            model.store.duplicate(node: ref.node)
        }
        guard let copy else { throw LayerIntentError.designTooLarge }
        return NodeRef(host: ref.host, node: copy)
    }
}

struct DeleteElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Delete Element"
    static let description = IntentDescription("Deletes an element from a Layer design. It can be undone.", categoryName: "Elements")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to delete. The selected element if not given.")
    var element: ElementEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Delete \(\.$element)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let (model, ref, found) = try await DesignActions.nodeOrSelected(element)
        try DesignActions.requireUnlocked(ref, in: model)
        let name = DesignDescriber.describe(found)
        try await requestConfirmation(dialog: "Delete the \(name)?")
        try Self.delete(ref, in: model, undoManager: undoManager)
        return .result(dialog: "Deleted the \(name).")
    }

    @MainActor
    static func delete(_ ref: NodeRef, in model: AppModel, undoManager: UndoManager?) throws {
        guard model.store.placed(ref) != nil else { throw LayerIntentError.elementNotFound }
        try DesignActions.requireUnlocked(ref, in: model)
        DesignActions.edit(model, undoManager: undoManager, actionName: "Delete") {
            model.store.delete(nodes: [ref.node])
        }
    }
}

struct SetElementHiddenIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Hide or Show Element"
    static let description = IntentDescription(
        "Hides an element or shows it again. Hidden elements aren't drawn and are left out of the generated code.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to hide or show. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Hidden", description: "On to hide it, off to show it.", default: true)
    var hidden: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$element) hidden to \(\.$hidden)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let (model, ref, _) = try await DesignActions.nodeOrSelected(element)
        try Self.setHidden(hidden, ref, in: model, undoManager: undoManager)
        return .result()
    }

    @MainActor
    static func setHidden(_ hidden: Bool, _ ref: NodeRef, in model: AppModel, undoManager: UndoManager?) throws {
        let store = model.store
        guard store.placed(ref) != nil else { throw LayerIntentError.elementNotFound }
        let containers = hidden ? [] : store.index.ancestors(of: ref.node).filter { store.node($0)?.isHidden == true }
        DesignActions.edit(model, undoManager: undoManager, actionName: hidden ? "Hide" : "Show") {
            store.update(ref.node) { $0.isHidden = hidden }
            for id in containers { store.update(id) { $0.isHidden = false } }
        }
        if hidden { model.deselect(.element(ref)) }
    }
}

struct SetElementLockedIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Lock or Unlock Element"
    static let description = IntentDescription(
        "Locks an element so it can't be moved, resized or deleted by accident, or unlocks it. Unlocking an element in a locked group unlocks the group too.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to lock or unlock. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Locked", description: "On to lock it, off to unlock it.", default: true)
    var locked: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$element) locked to \(\.$locked)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let (model, ref, _) = try await DesignActions.nodeOrSelected(element)
        try Self.setLocked(locked, ref, in: model, undoManager: undoManager)
        return .result()
    }

    @MainActor
    static func setLocked(_ locked: Bool, _ ref: NodeRef, in model: AppModel, undoManager: UndoManager?) throws {
        guard model.store.placed(ref) != nil else { throw LayerIntentError.elementNotFound }
        DesignActions.edit(model, undoManager: undoManager, actionName: locked ? "Lock" : "Unlock") {
            if locked {
                model.store.setLocked(true, .element(ref))
            } else {
                model.store.unlock(.element(ref))
            }
        }
    }
}

struct RenameElementIntent: AppIntent, UndoableIntent {
    static let title: LocalizedStringResource = "Rename Element"
    static let description = IntentDescription(
        "Names an element in the Layers list, such as Sign In Button. The name is also used in the generated code.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to name. The selected element if not given.")
    var element: ElementEntity?

    @Parameter(title: "Name", description: "The new name.")
    var name: String

    static var parameterSummary: some ParameterSummary {
        Summary("Rename \(\.$element) to \(\.$name)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let (model, ref, _) = try await DesignActions.nodeOrSelected(element)
        try Self.rename(ref, to: name, in: model, undoManager: undoManager)
        return .result()
    }

    @MainActor
    static func rename(_ ref: NodeRef, to name: String, in model: AppModel, undoManager: UndoManager?) throws {
        guard model.store.placed(ref) != nil else { throw LayerIntentError.elementNotFound }
        let isBlank = name.trimmingCharacters(in: .whitespaces).isEmpty
        DesignActions.edit(model, undoManager: undoManager, actionName: "Rename") {
            model.store.update(ref.node) { $0.name = isBlank ? nil : name }
        }
    }
}

struct SelectElementIntent: AppIntent {
    static let title: LocalizedStringResource = "Select Element"
    static let description = IntentDescription(
        "Selects an element on the canvas and brings it into view, ready to be changed.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Element", description: "The element to select.")
    var element: ElementEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Select \(\.$element)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let (model, ref, _) = try await DesignActions.node(element)
        DesignActions.reveal(.element(ref), in: model)
        return .result()
    }
}

struct FindElementsIntent: AppIntent {
    static let title: LocalizedStringResource = "Find Elements"
    static let description = IntentDescription(
        "Finds elements in the open Layer designs whose words, name or kind match, such as sign in or button.",
        categoryName: "Elements"
    )
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Words", description: "Words on the element, its name, or its kind.")
    var words: String

    static var parameterSummary: some ParameterSummary {
        Summary("Find elements matching \(\.$words)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[ElementEntity]> {
        .result(value: try await ElementQuery().entities(matching: words))
    }
}
