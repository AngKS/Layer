import Foundation
import Testing
@testable import Layer

// A node's content as a keyed store (plan 1, Task 3): the seven values a node has always held keep their fields and read
// by key as the file writes them, any other key is held in `others`, every property is written as a flat key with
// today's omissions, a value this build can't read keeps the node whole, and undo takes back one key at a time.

/// Reads and writes only the properties it is given the types of, through the store's own coding.
private struct Holder: Codable {
    static let types: [PropertyKey: PropertyType] = ["detail": .text, "amount": .fraction]

    var content: LayerNode.Content

    init(from decoder: any Decoder) throws {
        content = try LayerNode.Content(properties: decoder, types: Self.types)
    }

    func encode(to encoder: any Encoder) throws {
        try content.encodeProperties(to: encoder)
    }
}

@Suite struct PropertyStoreTests {
    private static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func node(_ json: String) throws -> LayerNode {
        try JSONDecoder().decode(LayerNode.self, from: Data(json.utf8))
    }

    @Test func theSlotsReadAsTheFileWritesThem() {
        var content = LayerNode.Content()
        #expect(content[.text] == nil)
        content.text = "Hi"
        #expect(content[.text] == .text("Hi"))

        #expect(content[.isOn] == nil)
        content.isOn = false
        #expect(content[.isOn] == .bool(false))

        #expect(content[.value] == nil)
        content.value = 0.3
        #expect(content[.value] == .number(0.3))

        content.buttonLook = .plain
        #expect(content[.buttonLook] == .text("plain"))
        content.shape = .star
        #expect(content[.shape] == .shape(.star))
        let u = UUID()
        content.imageID = u
        #expect(content[.imageID] == .image(u))
        content.symbol = ""
        #expect(content[.symbol] == .text(""))
    }

    @Test func settingASlotWritesItsField() {
        var content = LayerNode.Content()
        content[.isOn] = .bool(false)
        #expect(content.isOn == false)
        content[.isOn] = nil
        #expect(content.isOn == true)

        content[.buttonLook] = .text("bordered")
        #expect(content.buttonLook == .bordered)
        content[.buttonLook] = .text("glass")
        #expect(content.buttonLook == .bordered)

        content.text = "Kept"
        content[.text] = .bool(true)
        #expect(content.text == "Kept")
    }

    @Test func anyOtherKeyIsHeldInOthers() {
        var content = LayerNode.Content()
        content["detail"] = .text("Fri")
        #expect(content.others == ["detail": .text("Fri")])
        #expect(content.heldKeys == ["detail"])

        var node = LayerNode(kind: .text)
        node.content.text = "Hi"
        node.content.isOn = false
        node.content["detail"] = .text("Fri")
        #expect(node.content.heldKeys == [.text, .isOn, "detail"])
    }

    @Test func aPropertyBeyondTheSlotsIsAFlatKey() throws {
        let holder = try JSONDecoder().decode(Holder.self, from: Data(#"{"detail":"Fri","amount":2}"#.utf8))
        #expect(holder.content.others == ["detail": .text("Fri"), "amount": .number(2)])
        #expect(try Self.json(holder) == #"{"amount":2,"detail":"Fri"}"#)
    }

    @Test func noPropertyKeyIsANodesOwnKey() {
        #expect(Set(Catalogue.propertyTypes.keys.map(\.rawValue)).isDisjoint(with: LayerNode.ownKeys))
        #expect(Set(["id", "kind", "children", "frame", "style"]).isSubset(of: LayerNode.ownKeys))
    }

    @Test func aButtonLookThisBuildDoesntKnowKeepsTheNodeWhole() throws {
        let group = try Self.node("""
        {"id":"\(UUID())","kind":"group","children":[
            {"id":"\(UUID())","kind":"text","text":"Hi"},
            {"id":"\(UUID())","kind":"button","buttonLook":"glass"}
        ]}
        """)
        #expect(group.children.count == 1)
        #expect(group.unreadChildren.map(\.index) == [1])
        #expect(try Self.json(group).contains(#""buttonLook":"glass""#))
    }

    @Test func aKeyThisBuildDoesntKnowIsKeptAndWrittenBack() throws {
        // A key no kind declares: plan 4's segments are known now.
        let node = try Self.node(#"{"id":"\#(UUID())","kind":"text","badges":["Day"]}"#)
        #expect(node.unknownKeys["badges"] == .array([.string("Day")]))
        #expect(try Self.json(node).contains(#""badges":["Day"]"#))
    }

    @Test func valuesOnAKindWithoutThePropertyAreKeptAndWritten() throws {
        let stray = PropertyShowcase.leaves()[15]
        #expect(stray.kind == .text && stray.content.isOn == false && stray.content.value == 0.3)
        let json = try Self.json(stray)
        #expect(try JSONDecoder().decode(LayerNode.self, from: Data(json.utf8)) == stray)
        #expect(json.contains(#""isOn":false"#))
        #expect(json.contains(#""value":0.3"#))
    }

    @Test func undoTakesBackOnlyThePropertyItsStepChanged() {
        let before = LayerNode(kind: .text)
        var after = before
        after.content.others = ["detail": .text("A")]
        var current = after
        current.content.others = ["detail": .text("A"), "amount": .number(2)]

        let undone = LayerNode.reverting(current, after: after, to: before)

        #expect(undone.content.others == ["amount": .number(2)])
    }
}
