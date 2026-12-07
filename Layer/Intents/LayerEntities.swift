@_weakLinked import AppIntents
import CoreSpotlight
import Foundation

enum LayerIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noOpenDesign
    case designNotFound
    case screenNotFound
    case elementNotFound
    case couldNotOpen
    case locked
    case nothingToExport
    case invalidColour(String)
    case invalidScreenDescription
    case designTooLarge
    case imagePlaygroundUnavailable
    case notAnImage
    case canvasNotReady
    case invalidStrokes(String)
    case cantGoOnScreens
    case drawingsAreDrawn
    case drawingsStayOnTop
    case cantGoFurther(withinGroup: Bool)
    case invalidImage
    case laidOut
    case alignmentNotTaken(container: String, takes: [ElementLayout.Alignment])
    case deviceNotFound(String)
    case noWords(kind: String, list: String?)
    case refused(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .noOpenDesign: "No design is open in Layer. Open one first, or say which design to use."
        case .designNotFound: "Layer couldn't find that design. It may have been moved, renamed or deleted."
        case .screenNotFound: "Layer couldn't find that screen."
        case .elementNotFound: "Layer couldn't find that element."
        case .couldNotOpen: "Layer couldn't open the design in time. Try again once Layer is on screen."
        case .locked: "That's locked. Unlock it in Layer first."
        case .nothingToExport: "There's nothing on that design to export yet."
        case .invalidColour(let text): "“\(text)” isn't a colour Layer knows. Use a name such as blue, or a hex code such as #0A84FF."
        case .invalidScreenDescription: "Layer couldn't read that screen description. Write one element per line, such as “title: Welcome back”."
        case .designTooLarge: "That would make the design larger than Layer keeps: more than \(TreeRules.maximumNodes.formatted()) things, or nested more than \(TreeRules.maximumDepth) deep. Nothing was changed."
        case .imagePlaygroundUnavailable: "Image Playground isn't available. It needs Apple Intelligence turned on in Settings, and its models downloaded."
        case .notAnImage: "That element isn't an image. Choose an image element, or leave it out to add a new image."
        case .canvasNotReady: "The design's canvas isn't on screen yet. Try again once Layer is showing it."
        case .invalidStrokes(let reason): "Layer couldn't read those strokes. \(reason)"
        case .cantGoOnScreens: "Sticky notes and drawings stay on the open canvas; they can't go on a screen."
        case .drawingsAreDrawn: "A drawing is made by drawing it. Draw strokes on the canvas instead of adding an element."
        case .drawingsStayOnTop: "Drawings stay on top of everything else, so they can't be brought forward or sent back."
        case .cantGoFurther(withinGroup: true): "That element can't go any further that way within its group. To move it past things outside the group, ungroup it first, or arrange the group."
        case .cantGoFurther(withinGroup: false): "That element can't go any further that way."
        case .invalidImage: "Layer couldn't read that file as a picture."
        case .laidOut: "That element's place comes from the row, column or grid it's in. Change its order in the Layers panel, or move it out of the container first."
        case .alignmentNotTaken(let container, let takes): "That element is in \(container), which aligns what it holds only to \(Self.listed(takes)). Nothing was changed."
        case .deviceNotFound(let name): "This design has no device called “\(name)”. Make one with Custom Size… in the device picker."
        case .refused(let words): "\(words)"
        case .noWords(let kind, nil): "The \(kind) has no words to change."
        case .noWords(let kind, let list?): "The \(kind) needs at least one word. Separate its \(list) with /."
        }
    }

    private static func listed(_ alignments: [ElementLayout.Alignment]) -> String {
        let names = alignments.map { alignment in
            switch alignment {
            case .left: "left edge"
            case .centerX: "horizontal centre"
            case .right: "right edge"
            case .top: "top edge"
            case .centerY: "vertical middle"
            case .bottom: "bottom edge"
            }
        }
        guard let last = names.last else { return "nothing" }
        return "the " + (names.count > 1 ? names.dropLast().joined(separator: ", ") + " or " + last : last)
    }
}

enum EntityKey {
    static let separator: Character = "|"

    static func screen(design: String, screen: UUID) -> String {
        "\(design)\(separator)\(screen.uuidString)"
    }

    static func element(design: String, host: NodeRef.Host, element: UUID) -> String {
        let hostKey = switch host {
        case .screen(let id): id.uuidString
        case .canvas: "canvas"
        }
        return "\(design)\(separator)\(hostKey)\(separator)\(element.uuidString)"
    }

    static func parseScreen(_ id: String) -> (design: String, screen: UUID)? {
        guard let split = id.lastIndex(of: separator), let screen = UUID(uuidString: String(id[id.index(after: split)...])) else { return nil }
        return (String(id[..<split]), screen)
    }

    static func parseElement(_ id: String) -> (design: String, ref: NodeRef)? {
        let parts = id.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count >= 3, let element = UUID(uuidString: String(parts[parts.count - 1])) else { return nil }
        let hostKey = String(parts[parts.count - 2])
        let host: NodeRef.Host
        if hostKey == "canvas" {
            host = .canvas
        } else if let screen = UUID(uuidString: hostKey) {
            host = .screen(screen)
        } else {
            return nil
        }
        let design = parts.dropLast(2).joined(separator: String(separator))
        return (design, NodeRef(host: host, node: element))
    }
}

struct DesignEntity: IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Layer Design",
        numericFormat: "\(placeholder: .int) designs"
    )
    static let defaultQuery = DesignQuery()

    let id: String

    @Property(title: "Name", indexingKey: \.title)
    var name: String

    @Property(title: "Screens")
    var screenCount: Int

    @Property(title: "Screen Names", indexingKey: \.keywords)
    var screenNames: [String]

    @Property(title: "Last Modified")
    var modified: Date?

    init(summary: DesignSummary) {
        id = summary.id
        name = summary.title
        screenCount = summary.content.screens.count
        screenNames = summary.content.screens.map(\.name)
        modified = summary.modified
    }

    init(id: String, content: TreeContent, fallbackName: String, modified: Date? = nil) {
        self.id = id
        name = content.title ?? fallbackName
        screenCount = content.screens.count
        screenNames = content.screens.map(\.name)
        self.modified = modified
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: screenCount == 1 ? "1 screen" : "\(screenCount) screens",
            image: .init(systemName: "square.on.square.dashed")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.contentDescription = screenNames.isEmpty ? "A Layer design" : "Screens: \(screenNames.joined(separator: ", "))"
        attributes.contentModificationDate = modified
        return attributes
    }
}

struct ScreenEntity: IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Layer Screen",
        numericFormat: "\(placeholder: .int) screens"
    )
    static let defaultQuery = ScreenQuery()

    let id: String

    @Property(title: "Name", indexingKey: \.title)
    var name: String

    @Property(title: "Device")
    var device: DeviceChoice

    @Property(title: "Device Name")
    var deviceName: String

    @Property(title: "Design")
    var designName: String

    @Property(title: "Elements")
    var elementCount: Int

    @Property(title: "Contents", indexingKey: \.contentDescription)
    var summary: String

    var designID: String { EntityKey.parseScreen(id)?.design ?? "" }
    var screenID: UUID? { EntityKey.parseScreen(id)?.screen }

    init(design: String, designName: String, screen: TreeScreen, settings: CanvasSettings) {
        let frame = settings.device(named: screen.deviceID)
        id = EntityKey.screen(design: design, screen: screen.id)
        name = screen.name
        device = DeviceChoice(frame)
        deviceName = DeviceChoice.displayName(of: frame)
        self.designName = designName
        elementCount = screen.root.leaves.count
        summary = DesignDescriber.summary(of: screen, on: frame)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(deviceName) · \(designName)",
            image: .init(systemName: device == .iPad ? "ipad" : "iphone")
        )
    }
}

struct CustomDeviceOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        await MainActor.run { OpenDesigns.shared.current.map(Self.names(in:)) ?? [] }
    }

    @MainActor static func names(in model: AppModel) -> [String] {
        model.store.tree.settings.customDevices.map(\.name)
    }
}

struct ElementEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Layer Element",
        numericFormat: "\(placeholder: .int) elements"
    )
    static let defaultQuery = ElementQuery()

    let id: String

    @Property(title: "Kind")
    var kind: ElementKindChoice

    @Property(title: "Text")
    var text: String

    @Property(title: "Name")
    var name: String

    @Property(title: "Screen")
    var screenName: String

    @Property(title: "Colour")
    var colourHex: String

    @Property(title: "Hidden")
    var isHidden: Bool

    @Property(title: "Locked")
    var isLocked: Bool

    var designID: String { EntityKey.parseElement(id)?.design ?? "" }
    var ref: NodeRef? { EntityKey.parseElement(id)?.ref }

    init(design: String, host: TreeIndex.Host, hostName: String, node: LayerNode, isLocked: Bool, isHidden: Bool) {
        id = EntityKey.element(design: design, host: host, element: node.id)
        kind = ElementKindChoice(node.kind)
        text = node.writtenWords
        name = node.name ?? node.kind.layerName
        screenName = hostName
        colourHex = node.resolvedTint.hex
        self.isHidden = isHidden
        self.isLocked = isLocked
    }

    var displayRepresentation: DisplayRepresentation {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return DisplayRepresentation(
            title: words.isEmpty ? "\(name)" : "\(kind.name): \(words)",
            subtitle: "\(screenName)",
            image: .init(systemName: kind.element.symbol)
        )
    }
}

enum ElementKindChoice: String, AppEnum {
    case title, body, button, textField, image, symbol, divider, text, toggle, avatar, stickyNote, checkbox, radio, progress, shape, drawing
    case segmentedControl, slider, stepper, pickerMenu, listRow, tabBar
    case searchField, secureField, textArea, datePicker, chips, video

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Element Kind"
    static let caseDisplayRepresentations: [ElementKindChoice: DisplayRepresentation] = [
        .title: "Title",
        .body: "Body Text",
        .button: "Button",
        .textField: "Text Field",
        .image: "Image",
        .symbol: "Symbol",
        .divider: "Divider",
        .text: "Text",
        .toggle: "Toggle",
        .avatar: "Avatar",
        .stickyNote: "Sticky Note",
        .checkbox: "Checkbox",
        .radio: "Radio Button",
        .progress: "Progress Bar",
        .shape: "Shape",
        .drawing: "Drawing",
        .segmentedControl: "Segmented Control",
        .slider: "Slider",
        .stepper: "Stepper",
        .pickerMenu: "Picker Menu",
        .listRow: "List Row",
        .tabBar: "Tab Bar",
        .searchField: "Search Field",
        .secureField: "Secure Field",
        .textArea: "Text Area",
        .datePicker: "Date Picker",
        .chips: "Chips",
        .video: "Video",
    ]

    init(_ kind: ElementKind) {
        self = ElementKindChoice(rawValue: kind.rawValue) ?? .text
    }

    var element: ElementKind { ElementKind(rawValue: rawValue) ?? .text }
    var name: String { element.layerName }
}

enum DeviceChoice: String, AppEnum {
    case iPhone = "iphone"
    case iPhoneProMax = "iphone-pro-max"
    case iPhoneSE = "iphone-se"
    case iPad = "ipad"
    case iPadMini = "ipad-mini"
    case iPadPro13 = "ipad-pro-13"
    case macBookAir = "macbook-air"
    case macBookPro16 = "macbook-pro-16"
    case iMac = "imac"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device"
    static let caseDisplayRepresentations: [DeviceChoice: DisplayRepresentation] = [
        .iPhone: "Phone",
        .iPhoneProMax: "Large phone",
        .iPhoneSE: "Small phone",
        .iPad: "Tablet",
        .iPadMini: "Small tablet",
        .iPadPro13: "Large tablet",
        .macBookAir: "Laptop",
        .macBookPro16: "Large laptop",
        .iMac: "Desktop",
    ]

    init(_ device: DeviceFrame) {
        self = DeviceChoice(rawValue: device.id) ?? .iPhone
    }

    var frame: DeviceFrame { DeviceFrame.named(rawValue) }
    var name: String { frame.name }

    var displayName: String {
        Self.caseDisplayRepresentations[self].map { String(localized: $0.title) } ?? rawValue
    }

    static func displayName(of device: DeviceFrame) -> String {
        DeviceChoice(rawValue: device.id)?.displayName ?? device.name
    }
}

enum FontWeightOption: String, AppEnum {
    case regular, medium, semibold, bold

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Font Weight"
    static let caseDisplayRepresentations: [FontWeightOption: DisplayRepresentation] = [
        .regular: "Regular", .medium: "Medium", .semibold: "Semibold", .bold: "Bold",
    ]

    var choice: FontWeightChoice { FontWeightChoice(rawValue: rawValue) ?? .regular }
}

enum TextAlignmentOption: String, AppEnum {
    case leading, center, trailing

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Text Alignment"
    static let caseDisplayRepresentations: [TextAlignmentOption: DisplayRepresentation] = [
        .leading: "Left", .center: "Centre", .trailing: "Right",
    ]

    var choice: TextAlignmentChoice { TextAlignmentChoice(rawValue: rawValue) ?? .leading }
}

enum AlignmentOption: String, AppEnum {
    case left, center, right, top, middle, bottom

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Alignment on Screen"
    static let caseDisplayRepresentations: [AlignmentOption: DisplayRepresentation] = [
        .left: "Left Edge", .center: "Horizontal Centre", .right: "Right Edge",
        .top: "Top Edge", .middle: "Vertical Middle", .bottom: "Bottom Edge",
    ]

    var alignment: ElementLayout.Alignment {
        switch self {
        case .left: .left
        case .center: .centerX
        case .right: .right
        case .top: .top
        case .middle: .centerY
        case .bottom: .bottom
        }
    }
}

enum ArrangementOption: String, AppEnum {
    case front, forward, backward, back

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Layer Order"
    static let caseDisplayRepresentations: [ArrangementOption: DisplayRepresentation] = [
        .front: "Bring to Front", .forward: "Bring Forward", .backward: "Send Backward", .back: "Send to Back",
    ]

    var arrangement: DesignStore.Arrangement {
        switch self {
        case .front: .front
        case .forward: .forward
        case .backward: .backward
        case .back: .back
        }
    }
}

enum GridStyleOption: String, AppEnum {
    case dots, lines

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Grid Style"
    static let caseDisplayRepresentations: [GridStyleOption: DisplayRepresentation] = [.dots: "Dots", .lines: "Lines"]

    var style: CanvasSettings.GridStyle { CanvasSettings.GridStyle(rawValue: rawValue) ?? .dots }
}

enum ColourOption: String, AppEnum {
    case accent, black, white, gray, red, orange, yellow, green, mint, teal, blue, indigo, purple, pink, brown

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Colour"
    static let caseDisplayRepresentations: [ColourOption: DisplayRepresentation] = [
        .accent: "Layer Orange", .black: "Black", .white: "White", .gray: "Grey", .red: "Red",
        .orange: "Orange", .yellow: "Yellow", .green: "Green", .mint: "Mint", .teal: "Teal",
        .blue: "Blue", .indigo: "Indigo", .purple: "Purple", .pink: "Pink", .brown: "Brown",
    ]

    var colour: RGBColor { ColourWords.named[rawValue] ?? Theme.accent }

    static func resolve(_ option: ColourOption?, hex: String?) throws -> RGBColor? {
        if let option { return option.colour }
        guard let hex, !hex.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        guard let colour = ColourWords.parse(hex) else { throw LayerIntentError.invalidColour(hex) }
        return colour
    }
}

enum ButtonLookOption: String, AppEnum {
    case filled, bordered, plain

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Button Style"
    static let caseDisplayRepresentations: [ButtonLookOption: DisplayRepresentation] = [
        .filled: "Filled", .bordered: "Outlined", .plain: "Plain Text",
    ]

    var look: ButtonLook { ButtonLook(rawValue: rawValue) ?? .filled }
}

enum CodeLayoutOption: String, AppEnum {
    case stack, absolute

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Code Layout"
    static let caseDisplayRepresentations: [CodeLayoutOption: DisplayRepresentation] = [
        .stack: "Structure", .absolute: "Exact Positions",
    ]

    var layout: CodeSettings.Layout {
        switch self {
        case .stack: .structure
        case .absolute: .absolute
        }
    }

    init(_ layout: CodeSettings.Layout) {
        self = switch layout {
        case .structure: .stack
        case .absolute: .absolute
        }
    }
}

enum InkPenOption: String, AppEnum {
    case magicPen, pen, monoline, marker, pencil

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pen"
    static let caseDisplayRepresentations: [InkPenOption: DisplayRepresentation] = [
        .magicPen: "Magic Pen", .pen: "Pen", .monoline: "Monoline", .marker: "Marker", .pencil: "Pencil",
    ]
}

enum StrokeSpaceOption: String, AppEnum {
    case screen, canvas

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Coordinates"
    static let caseDisplayRepresentations: [StrokeSpaceOption: DisplayRepresentation] = [
        .screen: "Screen Points", .canvas: "Canvas Points",
    ]
}
