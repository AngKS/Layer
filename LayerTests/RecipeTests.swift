import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite struct RecipeTests {
    private typealias View = Recipe.ViewType

    @Test func everyKindHasTheRecipeTheTableSays() {
        let table: [ElementKind: (View, Recipe.Frame)] = [
            .title: (.text(.property(.text), fit: .oneShrinkingLine), .init(inferred: .title, positioned: .alignedSize)),
            .body: (.text(.property(.text), fit: .centred), .init(inferred: .widthOrFill, positioned: .alignedSize)),
            .text: (.text(.property(.text), fit: .top), .init(inferred: .alignedWidth, positioned: .alignedSize)),
            .stickyNote: (.note(.property(.text)), .init(inferred: .none, positioned: .alignedSize)),
            .image: (.image(.asset(name: .name, picture: .property(.imageID), fallback: "photo",
                                   placeholder: .init(symbol: "photo", scale: 0.26))), .init(inferred: .size, positioned: .size)),
            .avatar: (.image(.asset(name: .name, picture: .property(.imageID), fallback: "avatar",
                                    placeholder: .init(symbol: "person.fill", scale: 0.45))), .init(inferred: .size, positioned: .size)),
            .button: (.button(label: .property(.text), look: .property(.buttonLook)), .init(inferred: .sizeOrFill, positioned: .size)),
            .textField: (.textField(prompt: .property(.text), form: .plain), .init(inferred: .sizeOrFill, positioned: .size)),
            .divider: (.divider, .init(inferred: .widthOrNone, positioned: .width)),
            .symbol: (.image(.systemName(.property(.symbol), fallback: "questionmark.square.dashed")), .init(inferred: .size, positioned: .size)),
            .toggle: (.toggle(isOn: .property(.isOn), label: .name), .init(inferred: .none, positioned: .size)),
            .checkbox: (.checkbox(isOn: .property(.isOn)), .init(inferred: .size, positioned: .size)),
            .radio: (.radio(isOn: .property(.isOn)), .init(inferred: .size, positioned: .size)),
            .progress: (.progress(.property(.value)), .init(inferred: .widthOrNone, positioned: .width)),
            .shape: (.shape(kind: .property(.shape), filled: .property(.isOn)), .init(inferred: .size, positioned: .size)),
            .drawing: (.ink, .unwritten),
            .group: (.empty, .unwritten),
            .card: (.panel(fill: .style(.fill)), .unwritten),
            .segmentedControl: (.picker(label: .name, options: .property(.segments), selection: .property(.selection),
                                        style: .segmented), .init(inferred: .sizeOrFill, positioned: .size)),
            .slider: (.slider(value: .property(.value), minimum: .property(.minimum), maximum: .property(.maximum),
                              step: .property(.step)), .init(inferred: .sizeOrFill, positioned: .size)),
            .stepper: (.stepper(label: .property(.text), value: .property(.value), minimum: .property(.minimum),
                                maximum: .property(.maximum), step: .property(.step)),
                       .init(inferred: .sizeOrFill, positioned: .size)),
            .pickerMenu: (.labeledContent(label: .property(.text), content: [
                .init(view: .picker(label: .property(.text), options: .property(.options), selection: .property(.selection),
                                    style: .menu), modifiers: [.init(.labelsHidden)]),
            ]), .init(inferred: .sizeOrFill, positioned: .size)),
            .listRow: (.hStack([
                .init(view: .label(title: .property(.text), symbol: .property(.symbol))),
                .init(view: .spacer),
                .init(view: .text(.property(.detail), fit: .top),
                      modifiers: [.init(.foregroundStyle(.role(.secondary))), .init(.lineLimit(1))], when: .has(.detail)),
                .init(view: .glyph(.literal(.text("chevron.right"))),
                      modifiers: [.init(.font(.textStyle(".footnote", at: 13))), .init(.foregroundStyle(.role(.tertiary)))],
                      when: .equals(.accessory, .text("chevron"))),
            ], spacing: 12), .init(inferred: .sizeOrFill, positioned: .size)),
            .tabBar: (.tabBar(items: .property(.items), selection: .property(.selection)),
                      .init(inferred: .sizeOrFill, positioned: .size)),
            .searchField: (.textField(prompt: .property(.text), form: .search), .init(inferred: .sizeOrFill, positioned: .size)),
            .secureField: (.textField(prompt: .property(.text), form: .secure), .init(inferred: .sizeOrFill, positioned: .size)),
            .textArea: (.textField(prompt: .property(.text), form: .multiline), .init(inferred: .sizeOrFill, positioned: .size)),
            .datePicker: (.datePicker(label: .property(.text), parts: .property(.parts)), .init(inferred: .sizeOrFill, positioned: .size)),
            .chips: (.chips(options: .property(.options), selection: .property(.selection)), .init(inferred: .sizeOrFill, positioned: .size)),
            .video: (.video, .init(inferred: .size, positioned: .size)),
        ]
        #expect(Set(table.keys) == Set(ElementKind.allCases))
        for kind in ElementKind.allCases {
            guard let (view, frame) = table[kind] else { continue }
            let recipe = kind.spec.recipe
            #expect(recipe.root.view == view, Comment(rawValue: kind.rawValue))
            #expect(recipe.frame == frame, Comment(rawValue: kind.rawValue))
        }
        #expect(Recipe.Frame.unwritten == Recipe.Frame(inferred: .none, positioned: .none))
    }

    @Test func aRecipeBindsOnlyWhatItsKindHolds() {
        for kind in ElementKind.allCases {
            let held = Set(kind.spec.properties.map(\.key))
            #expect(kind.spec.recipe.boundProperties.isSubset(of: held), Comment(rawValue: kind.rawValue))
        }
        #expect(ElementKind.title.spec.recipe.boundProperties == [.text])
        #expect(ElementKind.button.spec.recipe.boundProperties == [.text, .buttonLook])
        #expect(ElementKind.shape.spec.recipe.boundProperties == [.shape, .isOn])
    }

    @Test func everyWrittenRecipeHasOneFrame() {
        for kind in ElementKind.allCases {
            let recipe = kind.spec.recipe
            let frames = recipe.root.modifiers.filter { $0.modifier == .frame }.count
            switch recipe.root.view {
            case .ink, .panel, .empty:
                #expect(recipe.root.modifiers.isEmpty, Comment(rawValue: kind.rawValue))
            default:
                #expect(frames == 1, Comment(rawValue: kind.rawValue))
            }
        }
    }

    private static func leaves() -> [LayerNode] {
        var all = PropertyShowcase.leaves()
        var nan = all[13]
        nan.content.value = .nan
        all.append(nan)
        return all
    }

    @Test func aRecipeReadsWhatTheNodeHelpersRead() {
        for node in Self.leaves() {
            let reading = RecipeReading(node: node, tokens: .standard)
            let named = "\(node.kind.rawValue) \(node.id)"
            for key in node.kind.spec.recipe.boundProperties {
                switch key {
                case .text: #expect(reading.text(.property(.text)) == node.content.text, Comment(rawValue: named))
                case .isOn: #expect(reading.bool(.property(.isOn)) == node.content.isOn, Comment(rawValue: named))
                case .value:
                    let read = reading.number(.property(.value)), helper = node.resolvedValue
                    #expect(read == helper || (read.isNaN && helper.isNaN), Comment(rawValue: named))
                case .buttonLook:
                    #expect(reading.text(.property(.buttonLook)) == node.resolvedButtonLook.rawValue, Comment(rawValue: named))
                case .shape: #expect(reading.shape(.property(.shape)) == (node.content.shape ?? .rectangle), Comment(rawValue: named))
                case .symbol: #expect(reading.text(.property(.symbol)) == node.content.symbol, Comment(rawValue: named))
                case .imageID: #expect(reading.image(.property(.imageID)) == node.content.imageID, Comment(rawValue: named))
                default: Issue.record("\(named) binds \(key.rawValue), which this test doesn't read")
                }
            }
            let name = node.name.flatMap { $0.isEmpty ? nil : $0 }
            #expect(reading.text(.name) == name, Comment(rawValue: named))
            #expect(reading.colour(.style(.tint)) == node.resolvedTint, Comment(rawValue: named))
            #expect(reading.alignment(.style(.textAlignment)) == node.resolvedTextAlignment, Comment(rawValue: named))
            #expect(reading.colour(.style(.textColor)) == node.resolvedTextColor, Comment(rawValue: named))
            #expect(reading.points(.style(.fontSize)) == node.resolvedFontSize(tokens: .standard), Comment(rawValue: named))
            #expect(reading.points(.style(.cornerRadius)) == node.resolvedCornerRadius(tokens: .standard), Comment(rawValue: named))
            #expect(reading.weight(.style(.fontWeight)) == node.resolvedFontWeight, Comment(rawValue: named))
        }
        let bare = RecipeReading(node: LayerNode(kind: .symbol), tokens: .standard)
        #expect(bare.text(.property(.symbol)) == nil)
    }

    @Test func aConditionHoldsWhereItSays() {
        let frame = CGRect(x: 0, y: 0, width: 200, height: 40)
        func reading(_ node: LayerNode) -> RecipeReading { RecipeReading(node: node, tokens: .standard) }

        let trailing = reading(.leaf(.text, frame: frame, text: "Hi", textAlignment: .trailing))
        let leading = reading(.leaf(.text, frame: frame, text: "Hi", textAlignment: .leading))
        #expect(trailing.holds(.notLeading, at: .positioned))
        #expect(!leading.holds(.notLeading, at: .positioned))

        let coloured = reading(.leaf(.text, frame: frame, text: "Hi", textColor: RGBColor(hex: 0x112233)))
        #expect(coloured.holds(.hasOwn(.textColor), at: .laidOut))
        #expect(!leading.holds(.hasOwn(.textColor), at: .laidOut))

        let accent = reading(.leaf(.progress, frame: frame, tint: Theme.accent))
        let red = reading(.leaf(.progress, frame: frame, tint: RGBColor(hex: 0xFF0000)))
        #expect(!accent.holds(.differsFromKind(.tint), at: .inferred))
        #expect(red.holds(.differsFromKind(.tint), at: .inferred))

        #expect(leading.holds(.only([.positioned]), at: .positioned))
        #expect(!leading.holds(.only([.positioned]), at: .canvas))

        #expect(trailing.holds(.all([.notLeading, .only([.positioned])]), at: .positioned))
        #expect(!trailing.holds(.all([.notLeading, .only([.positioned])]), at: .laidOut))
        #expect(!leading.holds(.all([.notLeading, .only([.positioned])]), at: .positioned))
        #expect(leading.holds(.any([.notLeading, .only([.laidOut])]), at: .laidOut))
        #expect(!leading.holds(.any([.notLeading, .only([.laidOut])]), at: .inferred))
        #expect(trailing.holds(.any([.notLeading, .only([.laidOut])]), at: .inferred))
        #expect(leading.holds(.always, at: .canvas))
    }
}
