import Foundation
@_weakLinked import FoundationModels

protocol VoiceActing: AnyObject, Sendable {
    @MainActor func createScreen(name: String?, description: String, device: String?) async throws -> String
    @MainActor func addElement(screen: String?, kind: String, text: String?, look: String?, relation: String?, target: String?) -> String
    @MainActor func stackElements(elements: String, direction: String) -> String
    @MainActor func placeElement(element: String, relation: String, target: String) -> String
    @MainActor func setText(element: String, text: String) -> String
    @MainActor func styleElement(element: String, look: String) -> String
    @MainActor func moveElement(element: String, x: String?, y: String?, width: String?, height: String?, takeOut: String?) -> String
    @MainActor func rotateElement(element: String, angle: String?, by: String?) -> String
    @MainActor func alignElement(element: String, alignment: String) -> String
    @MainActor func duplicateElement(element: String) -> String
    @MainActor func deleteElement(element: String, named: String?) -> String
    @MainActor func renameScreen(screen: String, name: String) -> String
    @MainActor func deleteScreen(screen: String, named: String?) -> String
    @MainActor func tidyScreen(screen: String?) -> String
    @MainActor func changeScreenDevice(screen: String?, device: String) -> String
    @MainActor func groupElements(elements: String, as shape: String) -> String
    @MainActor func setLayout(target: String, layout: String?, spacing: String?) -> String
    @MainActor func ungroup(element: String) -> String
    @MainActor func reorder(element: String, position: String, target: String) -> String
    @MainActor func show(target: String) -> String
    @MainActor func pan(direction: String) -> String
    @MainActor func zoom(to level: String) -> String
    @MainActor func undo() -> String
    @MainActor func redo() -> String
    @MainActor func endCall() -> String
    @MainActor func batchEdit(operations: [BatchEditOperation]) -> String
}

struct BatchEditOperation: Equatable, Sendable {
    var op: String
    var screen: String?
    var element: String?
    var kind: String?
    var text: String?
    var look: String?
    var x: String?
    var y: String?
    var width: String?
    var height: String?
    var takeOut: String?
    var name: String?
    var named: String?
    var relation: String?
    var target: String?
}

extension VoiceActing {
    @MainActor func createScreen(name: String?, description: String) async throws -> String {
        try await createScreen(name: name, description: description, device: nil)
    }

    @MainActor func addElement(screen: String?, kind: String, text: String?, look: String?) -> String {
        addElement(screen: screen, kind: kind, text: text, look: look, relation: nil, target: nil)
    }

    @MainActor func moveElement(element: String, x: String?, y: String?, width: String?, height: String?) -> String {
        moveElement(element: element, x: x, y: y, width: width, height: height, takeOut: nil)
    }
}

enum VoiceNaming {
    private static let notNaming: Set<String> = [
        "the", "a", "an", "my", "our", "this", "that", "these", "those", "it", "its", "one", "thing", "element", "item",
        "selected", "selection", "current", "screen", "page", "view", "other", "new", "old", "newest", "latest", "last",
        "on", "in", "of", "at", "to", "here", "there", "please", "whole", "entire", "all",
        "top", "bottom", "left", "right", "middle", "centre", "center", "upper", "lower", "above", "below", "under", "next",
        "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth", "number",
        "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
        "big", "bigger", "biggest", "large", "larger", "largest", "small", "smaller", "smallest", "little", "tiny", "huge",
        "wide", "narrow", "tall", "short", "long", "bold", "dark", "light", "bright",
        "black", "white", "gray", "grey", "red", "orange", "yellow", "green", "blue", "purple", "pink", "teal", "brown",
        "mint", "indigo", "cyan", "accent",
    ]

    static func fits(_ named: String, names: [String], words: String) -> Bool {
        let said = tokens(named)
        let phrases = (names + [words]).map(tokens)
        var own = Set(phrases.joined().map(singular))
        for phrase in phrases {
            for (one, next) in zip(phrase, phrase.dropFirst()) { own.insert(one + next) }
        }
        var isOwn = said.map { own.contains($0) || own.contains(singular($0)) }
        for index in said.indices.dropLast() where own.contains(said[index] + said[index + 1]) {
            isOwn[index] = true
            isOwn[index + 1] = true
        }
        return said.indices.allSatisfy { isOwn[$0] || namesNothing(said[$0]) }
    }

    private static func namesNothing(_ word: String) -> Bool {
        notNaming.contains(word) || notNaming.contains(singular(word)) || word.allSatisfy(\.isNumber)
    }

    private static func tokens(_ text: String) -> [String] {
        text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    private static func singular(_ word: String) -> String {
        word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
    }
}

enum VoiceTools {
    static func all(_ actor: any VoiceActing, canEndCall: Bool = true, blocks: [String] = []) -> [any Tool] {
        let tools: [any Tool] = [
            CreateScreenTool(actor: actor), AddElementTool(actor: actor, blocks: blocks), SetTextTool(actor: actor),
            StyleElementTool(actor: actor), MoveElementTool(actor: actor), RotateElementTool(actor: actor), AlignElementTool(actor: actor),
            StackElementsTool(actor: actor), PlaceElementTool(actor: actor), DuplicateElementTool(actor: actor), DeleteElementTool(actor: actor),
            GroupElementsTool(actor: actor), SetLayoutTool(actor: actor), UngroupTool(actor: actor), ReorderTool(actor: actor),
            RenameScreenTool(actor: actor), DeleteScreenTool(actor: actor), TidyScreenTool(actor: actor), ChangeScreenDeviceTool(actor: actor),
            ShowTool(actor: actor), PanTool(actor: actor), ZoomTool(actor: actor),
            UndoTool(actor: actor), RedoTool(actor: actor), BatchEditTool(actor: actor),
        ]
        return canEndCall ? tools + [EndCallTool(actor: actor)] : tools
    }

    static func compact(_ actor: any VoiceActing, canEndCall: Bool = true) -> [any Tool] {
        all(actor, canEndCall: canEndCall).filter { !($0 is SetLayoutTool) && !($0 is ReorderTool) }
    }

    static func forEmptyCanvas(_ actor: any VoiceActing, canEndCall: Bool = true) -> [any Tool] {
        let tools: [any Tool] = [
            CreateScreenTool(actor: actor), ShowTool(actor: actor), ZoomTool(actor: actor),
            UndoTool(actor: actor), RedoTool(actor: actor),
        ]
        return canEndCall ? tools + [EndCallTool(actor: actor)] : tools
    }

    static func step(for tool: String) -> String {
        switch tool {
        case "createScreen": "Writing a screen…"
        case "addElement": "Adding…"
        case "setText": "Rewording…"
        case "styleElement": "Restyling…"
        case "moveElement": "Resizing…"
        case "rotateElement": "Turning…"
        case "alignElement": "Aligning…"
        case "stackElements": "Stacking…"
        case "placeElement": "Placing…"
        case "duplicateElement": "Duplicating…"
        case "deleteElement", "deleteScreen": "Deleting…"
        case "renameScreen": "Renaming…"
        case "tidyScreen": "Tidying…"
        case "changeScreenDevice": "Changing the device…"
        case "groupElements": "Grouping…"
        case "setLayout": "Changing the layout…"
        case "ungroup": "Ungrouping…"
        case "reorder": "Reordering…"
        case "show": "Showing…"
        case "pan": "Moving the view…"
        case "zoom": "Zooming…"
        case "undo": "Undoing…"
        case "redo": "Redoing…"
        case "batchEdit": "Changing several things…"
        case "endCall": "Hanging up…"
        default: "Working…"
        }
    }
}

struct CreateScreenTool: Tool {
    let actor: any VoiceActing
    let name = "createScreen"
    let description = "Adds a new screen and designs it from a description, such as “a simple login screen”. Use it for any request for a new screen or page, on any device."

    @Generable
    struct Arguments {
        @Guide(description: "A short name for the screen, such as Login or Checkout.")
        var name: String?
        @Guide(description: "What the screen is for and what should be on it, in the person's own words.")
        var description: String
        @Guide(description: "Only if the person names one: iPhone, iPad, Mac, or webpage for a web page or website, or one of this design's own devices by name.")
        var device: String?
    }

    func call(arguments: Arguments) async throws -> String {
        try await actor.createScreen(name: arguments.name, description: arguments.description, device: arguments.device)
    }
}

struct AddElementTool: Tool {
    let actor: any VoiceActing
    var blocks: [String] = []
    let name = "addElement"
    var description: String {
        let one = "Adds one element to a screen, below what is already there."
        guard !blocks.isEmpty else { return one }
        return one + " Or one block, placed whole in one call: \(blocks.joined(separator: ", ")). "
            + "A block's settings go in look, such as 2 columns, 8 for a gallery."
    }

    @Generable
    struct Arguments {
        @Guide(description: "The screen's handle, such as S1. Leave out for the screen being looked at.")
        var screen: String?
        @Guide(description: "One of: title, body, button, text field, image, symbol, divider, toggle, checkbox, radio, progress, avatar, text, segmented control, slider, stepper, picker menu, list row, tab bar, image gallery.")
        var kind: String
        @Guide(description: "The words on it, such as Sign in. For a symbol, the SF Symbol's name.")
        var text: String?
        @Guide(description: "Optional look words, comma separated, such as: blue, bold, 18pt, radius 12, text white, bordered.")
        var look: String?
        @Guide(description: "Where to put it, if the person said it goes next to another element: below, above, left of or right of.")
        var relation: String?
        @Guide(description: "The handle of that other element, such as E1.")
        var target: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.addElement(
            screen: arguments.screen, kind: arguments.kind, text: arguments.text, look: arguments.look,
            relation: arguments.relation, target: arguments.target
        )
    }
}

struct SetTextTool: Tool {
    let actor: any VoiceActing
    let name = "setText"
    let description = "Replaces the words an element shows with different words, such as changing Sign in to Continue. To rewrite words in a style, write the new words yourself. Not for text colour, bold or size: those are styleElement."

    @Generable
    struct Arguments {
        @Guide(description: "The element's handle, such as E2.")
        var element: String
        @Guide(description: "The new words, exactly as they should appear. For a list, words separated by /.")
        var text: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.setText(element: arguments.element, text: arguments.text)
    }
}

struct StyleElementTool: Tool {
    let actor: any VoiceActing
    let name = "styleElement"
    let description = "Changes how an element looks: its colour, its text colour, bold, text size, corners, border, shadow, a toggle's state, a design token such as token accent or text token label, a Dynamic Type style such as text style title, or a radius token such as radius token medium."

    @Generable
    struct Arguments {
        @Guide(description: "The element's handle, such as E2.")
        var element: String
        @Guide(description: "The text colour: the colour of its words, such as blue. Leave out to keep it.")
        var textColour: String?
        @Guide(description: "Other look words, comma separated. A colour name or hex sets the fill; also bold, 18pt, radius 12, border red, shadow, opacity 50%, on, off, filled, bordered, plain, value 3, from 1 to 10, step 5, selected Week, options A / B (a control's value, range and choice), symbol bell, detail On, no chevron, left, centre, right (text alignment), square, 4:3, 16:9, 3:4, any aspect (an image's shape), pin bottom, unpin, disabled, error, selected state, normal, dismiss.")
        var look: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.styleElement(element: arguments.element, look: Self.look(arguments.look, textColour: arguments.textColour))
    }

    static func look(_ look: String?, textColour: String?) -> String {
        let colour = textColour?.trimmingCharacters(in: .whitespaces) ?? ""
        return [look ?? "", colour.isEmpty ? "" : "text \(colour)"]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: ", ")
    }
}

struct MoveElementTool: Tool {
    let actor: any VoiceActing
    let name = "moveElement"
    let description = "Moves or resizes an element. Each value is in points, or a share of the screen such as 50%. Leave out what should stay as it is. “Half width” is width 50%."

    @Generable
    struct Arguments {
        @Guide(description: "The element's handle, such as E2.")
        var element: String
        @Guide(description: "Left edge, from the screen's left edge.")
        var x: String?
        @Guide(description: "Top edge, from the screen's top edge.")
        var y: String?
        @Guide(description: "Width, such as 180 or 50%.")
        var width: String?
        @Guide(description: "Height, such as 44 or 10%.")
        var height: String?
        @Guide(description: "Only to take it out of the row, column or grid it is in: yes. Give x and y for where it goes.")
        var takeOut: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.moveElement(element: arguments.element, x: arguments.x, y: arguments.y, width: arguments.width, height: arguments.height,
                                takeOut: arguments.takeOut)
    }
}

struct RotateElementTool: Tool {
    let actor: any VoiceActing
    let name = "rotateElement"
    let description = "Turns an element to an angle, or by an amount, in degrees clockwise. A negative amount turns it anticlockwise. “Straighten” is angle 0."

    @Generable
    struct Arguments {
        @Guide(description: "The element's handle, such as E2.")
        var element: String
        @Guide(description: "The angle to turn it to, such as 45. 0 is upright.")
        var angle: String?
        @Guide(description: "How far to turn it from where it is, such as 15 or -15.")
        var by: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.rotateElement(element: arguments.element, angle: arguments.angle, by: arguments.by)
    }
}

struct AlignElementTool: Tool {
    let actor: any VoiceActing
    let name = "alignElement"
    let description = "Lines up specific elements: one with an edge or the centre of its screen, or several with one another. “Centre” and “middle” mean side to side. Not for tidying a whole screen."

    @Generable
    struct Arguments {
        @Guide(description: "The element's handle, such as E3. Two or more, comma separated, are lined up with one another.")
        var element: String
        @Guide(description: "One of: left, centre, right, top, bottom, or vertical centre for centred from top to bottom.")
        var alignment: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.alignElement(element: arguments.element, alignment: arguments.alignment)
    }
}

struct StackElementsTool: Tool {
    let actor: any VoiceActing
    let name = "stackElements"
    let description = "Puts several elements one after another so that none overlap: in a column, one under another, or in a row, side by side."

    @Generable
    struct Arguments {
        @Guide(description: "The handles of the elements, comma separated, such as E3, E4, E5.")
        var elements: String
        @Guide(description: "column or row.")
        var direction: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.stackElements(elements: arguments.elements, direction: arguments.direction)
    }
}

struct PlaceElementTool: Tool {
    let actor: any VoiceActing
    let name = "placeElement"
    let description = "Puts an element next to another element: below, above, left of or right of it. Use it for “below the title”, “beside the image” and “under the button”. For an edge of the screen, use alignElement."

    @Generable
    struct Arguments {
        @Guide(description: "The handle of the element to move, such as E3.")
        var element: String
        @Guide(description: "below, above, left of or right of.")
        var relation: String
        @Guide(description: "The handle of the element it goes next to, such as E1.")
        var target: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.placeElement(element: arguments.element, relation: arguments.relation, target: arguments.target)
    }
}

struct DuplicateElementTool: Tool {
    let actor: any VoiceActing
    let name = "duplicateElement"
    let description = "Makes a copy of an element on the same screen."

    @Generable
    struct Arguments {
        @Guide(description: "The element's handle, such as E2.")
        var element: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.duplicateElement(element: arguments.element)
    }
}

struct DeleteElementTool: Tool {
    let actor: any VoiceActing
    let name = "deleteElement"
    let description = "Removes an element from its screen."

    @Generable
    struct Arguments {
        @Guide(description: "The element's handle, such as E2.")
        var element: String
        @Guide(description: "The person's own word for what to delete, such as image or sign in button.")
        var named: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.deleteElement(element: arguments.element, named: arguments.named)
    }
}

struct RenameScreenTool: Tool {
    let actor: any VoiceActing
    let name = "renameScreen"
    let description = "Gives a screen a new name."

    @Generable
    struct Arguments {
        @Guide(description: "The screen's handle, such as S1.")
        var screen: String
        @Guide(description: "The new name.")
        var name: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.renameScreen(screen: arguments.screen, name: arguments.name)
    }
}

struct DeleteScreenTool: Tool {
    let actor: any VoiceActing
    let name = "deleteScreen"
    let description = "Removes a whole screen and everything on it."

    @Generable
    struct Arguments {
        @Guide(description: "The screen's handle, such as S2.")
        var screen: String
        @Guide(description: "The person's own words for the screen to delete, such as settings screen or this screen.")
        var named: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.deleteScreen(screen: arguments.screen, named: arguments.named)
    }
}

struct TidyScreenTool: Tool {
    let actor: any VoiceActing
    let name = "tidyScreen"
    let description = "Tidies a whole screen's layout: consistent margins, spacing and alignment, keeping the order. Use for “align everything”, “tidy up”, “space things out”, “make it look nice” and “clean up the layout”, even with one element pointed at."

    @Generable
    struct Arguments {
        @Guide(description: "The screen's handle, such as S1. Leave out for this screen.")
        var screen: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.tidyScreen(screen: arguments.screen)
    }
}

struct ChangeScreenDeviceTool: Tool {
    let actor: any VoiceActing
    let name = "changeScreenDevice"
    let description = "Makes a screen another device's, such as an iPad screen, and lays it out for that size."

    @Generable
    struct Arguments {
        @Guide(description: "The screen's handle, such as S1. Leave out for this screen.")
        var screen: String?
        @Guide(description: "iPhone, iPad, Mac or webpage, or one of this design's own devices by name.")
        var device: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.changeScreenDevice(screen: arguments.screen, device: arguments.device)
    }
}

struct GroupElementsTool: Tool {
    let actor: any VoiceActing
    let name = "groupElements"
    let description = "Puts elements in a new group, row, column, grid or card."

    @Generable
    struct Arguments {
        @Guide(description: "The handles, comma separated, such as E3, E4. They must be in the same place.")
        var elements: String
        @Guide(description: "group, row, column, grid or card.")
        var `as`: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.groupElements(elements: arguments.elements, as: arguments.as)
    }
}

struct SetLayoutTool: Tool {
    let actor: any VoiceActing
    let name = "setLayout"
    let description = "Changes how a row, column, grid, card, group or screen lays out what it holds. For \"space it out more\" or \"tighter\", call it once, with a spacing one step from the one it had when the person spoke, such as \"24\" for 12. For \"a grid of two\", the layout is \"grid of 2\": a grid always says how many columns."

    @Generable
    struct Arguments {
        @Guide(description: "A row, column, grid, card or group, such as E5, or a screen, such as S1.")
        var target: String
        @Guide(description: "free, row, column, grid of 2 (any number), or overlay; may add left, centred, right, top, bottom or stretched. Leave out to keep it.")
        var layout: String?
        @Guide(description: "The gap between the things in it, in points, as text, such as \"16\". Leave out to keep it.")
        var spacing: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.setLayout(target: arguments.target, layout: arguments.layout, spacing: arguments.spacing)
    }
}

struct UngroupTool: Tool {
    let actor: any VoiceActing
    let name = "ungroup"
    let description = "Takes a row, column, grid, card or group apart, leaving what it held in place."

    @Generable
    struct Arguments {
        @Guide(description: "The row, column, grid, card or group to take apart, such as E5.")
        var element: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.ungroup(element: arguments.element)
    }
}

struct ReorderTool: Tool {
    let actor: any VoiceActing
    let name = "reorder"
    let description = "Moves an element before or after another in the row, column, grid or group they share."

    @Generable
    struct Arguments {
        @Guide(description: "The element to move, such as E7.")
        var element: String
        @Guide(description: "before or after.")
        var position: String
        @Guide(description: "The element it goes before or after, such as E6.")
        var target: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.reorder(element: arguments.element, position: arguments.position, target: arguments.target)
    }
}

struct ShowTool: Tool {
    let actor: any VoiceActing
    let name = "show"
    let description = "Moves the canvas to show a screen or an element, or everything. Use it for “show me”, “go to” and “pan to”."

    @Generable
    struct Arguments {
        @Guide(description: "A handle, such as S2 or E7, or the word all.")
        var target: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.show(target: arguments.target)
    }
}

struct PanTool: Tool {
    let actor: any VoiceActing
    let name = "pan"
    let description = "Moves the view of the canvas up, down, left or right, when no screen or element is named. Use it for “move down a bit”, “scroll up” and “go left”."

    @Generable
    struct Arguments {
        @Guide(description: "up, down, left or right. Add “a bit” for a small move.")
        var direction: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.pan(direction: arguments.direction)
    }
}

struct ZoomTool: Tool {
    let actor: any VoiceActing
    let name = "zoom"
    let description = "Zooms the canvas."

    @Generable
    struct Arguments {
        @Guide(description: "One of: in, out, fit, or a percentage such as 150.")
        var level: String
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.zoom(to: arguments.level)
    }
}

struct UndoTool: Tool {
    let actor: any VoiceActing
    let name = "undo"
    let description = "Undoes the last change to the design. Use it for “undo that” and “put it back”."

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await actor.undo()
    }
}

struct RedoTool: Tool {
    let actor: any VoiceActing
    let name = "redo"
    let description = "Redoes the change that was last undone."

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await actor.redo()
    }
}

struct EndCallTool: Tool {
    let actor: any VoiceActing
    let name = "endCall"
    let description = "Ends voice mode. Use it only when the person says they are finished, such as “that's all” or “we're done”."

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await actor.endCall()
    }
}

struct BatchEditTool: Tool {
    let actor: any VoiceActing
    let name = "batchEdit"
    let description = "Makes several changes in one step: add, update, move, delete, restyle or rename. If one change can't be done, none of them are kept."

    @Generable
    struct Operation {
        @Guide(description: "One of: add, update, move, delete, restyle, rename.")
        var op: String
        @Guide(description: "The screen's handle, such as S1, when the change is to a screen or adds to one.")
        var screen: String?
        @Guide(description: "The element's handle, such as E2, when the change is to an element.")
        var element: String?
        @Guide(description: "For add: the kind, such as button or title.")
        var kind: String?
        @Guide(description: "For add or update: the words on it.")
        var text: String?
        @Guide(description: "For add or restyle: look words, comma separated, such as blue, bold.")
        var look: String?
        @Guide(description: "For move: left edge.")
        var x: String?
        @Guide(description: "For move: top edge.")
        var y: String?
        @Guide(description: "For move: width.")
        var width: String?
        @Guide(description: "For move: height.")
        var height: String?
        @Guide(description: "For move: yes to take it out of its row, column or grid.")
        var takeOut: String?
        @Guide(description: "For rename: the new name.")
        var name: String?
        @Guide(description: "For delete: the person's word for what to delete.")
        var named: String?
        @Guide(description: "For add: below, above, left of or right of another element.")
        var relation: String?
        @Guide(description: "For add: the handle of that other element.")
        var target: String?
    }

    @Generable
    struct Arguments {
        @Guide(description: "The changes to make, in order.")
        var operations: [Operation]
    }

    func call(arguments: Arguments) async throws -> String {
        await actor.batchEdit(operations: arguments.operations.map {
            BatchEditOperation(
                op: $0.op, screen: $0.screen, element: $0.element, kind: $0.kind, text: $0.text, look: $0.look,
                x: $0.x, y: $0.y, width: $0.width, height: $0.height, takeOut: $0.takeOut, name: $0.name,
                named: $0.named, relation: $0.relation, target: $0.target
            )
        })
    }
}

enum BatchEditArguments {
    struct Refusal: Error {
        var line: String
    }

    static func operations(fromJSON json: String) -> Result<[BatchEditOperation], Refusal> {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return .failure(Refusal(line: "The tool arguments weren't a JSON object.")) }
        return operations(from: object)
    }

    static func operations(from object: [String: Any]) -> Result<[BatchEditOperation], Refusal> {
        guard let raw = object["operations"] else { return .failure(Refusal(line: "batchEdit needs an operations array.")) }
        guard let items = raw as? [Any] else { return .failure(Refusal(line: "batchEdit needs an operations array.")) }
        var operations: [BatchEditOperation] = []
        for item in items {
            guard let fields = item as? [String: Any] else { return .failure(Refusal(line: "Each operation must be a JSON object.")) }
            guard let op = text(fields["op"]), !op.isEmpty else { return .failure(Refusal(line: "Each operation needs an op.")) }
            operations.append(BatchEditOperation(
                op: op, screen: text(fields["screen"]), element: text(fields["element"]), kind: text(fields["kind"]),
                text: text(fields["text"]), look: text(fields["look"]), x: text(fields["x"]), y: text(fields["y"]),
                width: text(fields["width"]), height: text(fields["height"]), takeOut: text(fields["takeOut"]),
                name: text(fields["name"]), named: text(fields["named"]), relation: text(fields["relation"]),
                target: text(fields["target"])
            ))
        }
        return .success(operations)
    }

    private static func text(_ value: Any?) -> String? {
        switch value {
        case let text as String: text
        case let number as NSNumber: number.stringValue
        default: nil
        }
    }
}
