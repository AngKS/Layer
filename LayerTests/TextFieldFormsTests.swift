import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite @MainActor struct TextFieldFormsTests {
    @Test func eachFieldIsReadFromItsWords() throws {
        let table: [(line: String, kind: ElementKind, words: String)] = [
            ("search field: Search recipes", .searchField, "Search recipes"),
            ("search bar", .searchField, "Search"),
            ("secure field: PIN", .secureField, "PIN"),
            ("password field: Password", .secureField, "Password"),
            ("text area: Add a note", .textArea, "Add a note"),
            ("email field: Email", .textField, "Email"),
        ]
        for row in table {
            let read = try #require(KindRoundTrip.read(row.line), Comment(rawValue: row.line))
            #expect(read.kind == row.kind, Comment(rawValue: row.line))
            #expect(read.writtenWords == row.words, Comment(rawValue: row.line))
            #expect(read.width.mode == .fill(weight: 1), Comment(rawValue: row.line))
        }
    }

    @Test func eachFieldIsWrittenAsItsSwiftUIControl() throws {
        let secure = KindRoundTrip.code(try KindRoundTrip.showcase(.secureField))
        #expect(secure.first == #"SecureField("Passcode", text: .constant(""))"#)
        #expect(secure.contains(".background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 12))"))

        let area = KindRoundTrip.code(try KindRoundTrip.showcase(.textArea))
        #expect(Array(area.prefix(2)) == [#"TextField("Add a note for the courier", text: .constant(""), axis: .vertical)"#,
                                          ".lineLimit(4, reservesSpace: true)"])
        #expect(area.contains(".frame(width: 353, height: 96)"), "\(area)")

        let search = KindRoundTrip.code(try KindRoundTrip.showcase(.searchField))
        #expect(Array(search.prefix(5)) == ["HStack {", #"Image(systemName: "magnifyingglass")"#, ".foregroundStyle(.secondary)",
                                            #"TextField("Search recipes", text: .constant(""))"#, "}"])
        #expect(search.contains(".background(Color(.secondarySystemBackground), in: .capsule)"))

        var squared = try KindRoundTrip.showcase(.searchField)
        squared.style.cornerRadius = 6
        #expect(KindRoundTrip.code(squared).contains(".background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 6))"))

        let plain = KindRoundTrip.code(LayerNode.standard(.textField))
        #expect(plain.first == #"TextField("Placeholder", text: .constant(""))"#)
    }

    @Test func eachFieldGoesThroughA2UI() throws {
        let table: [(kind: ElementKind, component: String, variant: String?)] = [
            (.secureField, "TextField", "obscured"),
            (.textArea, "TextField", "longText"),
            (.searchField, "LayerSearchField", nil),
        ]
        for row in table {
            let leaf = try KindRoundTrip.showcase(row.kind)
            let (lines, components) = try KindRoundTrip.exported(leaf)
            let written = try #require(components.first { $0["component"] as? String == row.component }, "\(row.kind)")
            #expect(written["variant"] as? String == row.variant, "\(row.kind)")
            #expect(written["label"] as? String == leaf.content.text, "\(row.kind)")

            for trusting in [true, false] {
                let (imported, diagnostics) = try KindRoundTrip.imported(lines, trusting: trusting)
                #expect(imported.kind == row.kind, "\(row.kind) trusting \(trusting)")
                #expect(imported.content.text == leaf.content.text, "\(row.kind) trusting \(trusting)")
                #expect(!diagnostics.contains { [.invalidComponent, .unknownComponent].contains($0.reason) },
                        "\(row.kind) trusting \(trusting): \(diagnostics)")
            }
        }
    }

    @Test func aForeignTextFieldIsReadByItsVariant() throws {
        let table: [(variant: String?, kind: ElementKind)] = [
            (nil, .textField), ("shortText", .textField), ("number", .textField), ("obscured", .secureField), ("longText", .textArea),
        ]
        for row in table {
            let variant = row.variant.map { #","variant":"\#($0)""# } ?? ""
            let lines = KindRoundTrip.foreign(#"{"id":"it","component":"TextField","value":""\#(variant),"label":"Your words"}"#)
            let (imported, diagnostics) = try KindRoundTrip.imported(lines, trusting: false)
            #expect(imported.kind == row.kind, "\(row.variant ?? "none")")
            #expect(imported.content.text == "Your words", "\(row.variant ?? "none")")
            #expect(diagnostics.isEmpty, "\(diagnostics)")
        }
    }

    @Test func theLibraryAndSiriMakeEachField() throws {
        let search = try #require(AssetLibrary.element(forComponent: "searchField"))
        #expect(search.kind == .searchField)
        #expect(search.content.text == "Search")
        #expect(search.style.cornerRadius == nil)

        for kind in [ElementKind.searchField, .secureField, .textArea] {
            let node = AddElementIntent.node(ElementKindChoice(kind), text: "Words", symbol: nil, colour: nil, look: nil, in: nil)
            #expect(node.kind == kind)
            #expect(node.content.text == "Words")
            #expect(kind.spec.exposure == [.screenPrompt, .hostedVoice, .siri])
        }
    }
}
