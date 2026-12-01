import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// Every property type on every surface (plan 4, Task 11; spec Verification 3): a Format panel control, an outline form
/// and a rule for each, the six kinds in the showcase and drawn by view types the hand-made recipes cover, told by Get
/// Design Layout and described by their words.
@Suite @MainActor struct ComponentCoverageTests {
    private static let newKinds: [ElementKind] = [.segmentedControl, .slider, .stepper, .pickerMenu, .listRow, .tabBar]

    @Test func everyPropertyTypeHasAControlAnOutlineFormAndARule() {
        for kind in ElementKind.allCases {
            for property in kind.spec.properties {
                let label = "\(kind.rawValue)'s \(property.key.rawValue)"
                let pictureOrShape: Bool = switch property.type {
                case .image, .shape: true
                default: false
                }
                if property.key != .text, !pictureOrShape {
                    #expect(property.formatControl != nil, Comment(rawValue: label))
                }
                if !pictureOrShape {
                    #expect(property.outline != .notWritten, Comment(rawValue: label))
                }
                let wrong: PropertyValue = property.type.storage == .text ? .bool(true) : .text("x")
                #expect(property.kept(wrong) == nil, Comment(rawValue: label))
            }
        }
    }

    /// A view type's case, without what it holds.
    private static func caseName(_ view: Recipe.ViewType) -> String {
        String(String(describing: view).prefix { $0 != "(" })
    }

    /// The view types of `step` and every part below it.
    private static func viewTypes(_ step: Recipe.Step) -> Set<String> {
        step.view.parts.reduce(into: [caseName(step.view)]) { $0.formUnion(viewTypes($1)) }
    }

    @Test func everyNewKindIsInTheShowcase() {
        #expect(ComponentShowcase.leaves().map(\.kind) == Self.newKinds)
        let handMade = (HandMadeRecipes.controls() + HandMadeRecipes.parts()).reduce(into: Set<String>()) {
            $0.formUnion(Self.viewTypes($1.step))
        }
        for kind in Self.newKinds {
            let used = Self.viewTypes(kind.spec.recipe.root)
            #expect(used.isSubset(of: handMade), "\(kind.rawValue): \(used.subtracting(handMade))")
        }
    }

    @Test func getDesignLayoutTellsEveryNewKind() throws {
        var content = TreeContent()
        content.screens = [TreeScreen(name: "Screen 1", origin: .zero, scale: 1, deviceID: nil,
                                      root: .container(children: ComponentShowcase.leaves()))]
        TreeRules.apply(to: &content, after: nil)
        let json = DesignLayoutWriter.json(for: DesignSnapshot(id: "design", name: "Design", content: content, modified: nil))
        let root = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let elements = try #require((root["screens"] as? [[String: Any]])?.first?["elements"] as? [[String: Any]])
        for kind in Self.newKinds {
            let entry = try #require(elements.first { $0["kind"] as? String == kind.rawValue }, "\(kind.rawValue)")
            for property in kind.spec.properties where !PropertyKey.slots.contains(property.key) {
                #expect(entry[property.key.rawValue] != nil, "\(kind.rawValue)'s \(property.key.rawValue)")
            }
        }
    }

    @Test func everyNewKindIsDescribedByItsWords() {
        for leaf in ComponentShowcase.leaves() {
            let words = leaf.writtenWords.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = leaf.kind.layerName.lowercased()
            #expect(DesignDescriber.describe(leaf) == (words.isEmpty ? name : "\(name) “\(words)”"), "\(leaf.kind.rawValue)")
        }
    }
}
