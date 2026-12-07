import A2UICore
import CoreGraphics
import Foundation
@testable import Layer
import OrderedJSON
import Testing

@Suite struct BlockA2UITests {
    private static let blocks: [LayerNode] = [
        LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(2), .count: .number(5), .aspect: .text("16:9")]),
        LayerNode.block(Catalogue.profileHeader, setting: [.actions: .bool(false)]),
        LayerNode.block(Catalogue.statRow, setting: [.count: .number(4)]),
        LayerNode.block(Catalogue.emptyState, setting: [.symbol: .text("magnifyingglass")]),
        LayerNode.block(Catalogue.bottomActionBar, setting: [.secondary: .bool(true)]),
        LayerNode.block(Catalogue.searchHeader, setting: [.filters: .bool(false)]),
        LayerNode.block(Catalogue.carousel, setting: [.header: .text("Trending"), .count: .number(3), .aspect: .text("16:9")]),
        LayerNode.block(Catalogue.hero, setting: [.caption: .bool(false)]),
        LayerNode.block(Catalogue.featureList, setting: [.count: .number(5)]),
    ]

    private static func screen(_ children: [LayerNode]) -> LayerNode {
        var root = Outline.parse("title: Blocks", isComplete: true)
        root.children += children
        return root
    }

    private static func components(_ root: LayerNode) throws -> [[String: Any]] {
        let lines = A2UIExporter.jsonLines(for: root, surfaceID: "s").split(separator: "\n")
        let update = try #require(try JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any])
        return try #require((update["updateComponents"] as? [String: Any])?["components"] as? [[String: Any]])
    }

    private static func layerLook(_ component: [String: Any]) -> [String: Any]? {
        ((component["@metadata"] as? [String: Any])?["extensions"] as? [String: Any])?["layer"] as? [String: Any]
    }

    private static func imported(_ root: LayerNode) throws -> LayerNode {
        let data = Data(A2UIExporter.jsonLines(for: root, surfaceID: "s").utf8)
        return try #require(A2UIImporter.importJSON(data).screens.first?.root)
    }

    private static func marked(in node: LayerNode) -> [LayerNode] {
        (node.block != nil ? [node] : []) + node.children.flatMap(marked)
    }

    @Test func aBlockExportsAsItsComponentsWithTheBlockInItsContainersLook() throws {
        let gallery = Self.blocks[0]
        let components = try Self.components(Self.screen([gallery]))
        let container = try #require(components.first { $0["id"] as? String == "n_" + gallery.id.uuidString.replacingOccurrences(of: "-", with: "").lowercased() })
        #expect(container["component"] as? String == "LayerGrid")
        let look = try #require(Self.layerLook(container))
        #expect(look["block"] as? String == "imageGallery")
        let content = try #require(look["content"] as? [String: Any])
        #expect(content["columns"] as? Double == 2 && content["count"] as? Double == 5 && content["aspect"] as? String == "16:9")
        #expect(components.filter { $0["component"] as? String == "Image" }.count == 5)
        #expect(components.filter { Self.layerLook($0)?["block"] != nil }.count == 1)
    }

    @Test func eachBlockReadsBackAsTheSameBlock() throws {
        let root = try Self.imported(Self.screen(Self.blocks))
        let read = Self.marked(in: root)
        #expect(read.map(\.block?.id) == Self.blocks.map(\.block?.id))
        for (back, placed) in zip(read, Self.blocks) {
            #expect(back.content == placed.content, "\(placed.block?.id ?? "")")
            #expect(back.isUntouched(asMade: placed), "\(placed.block?.id ?? "")")
        }
        let avatar = try #require(read[1].leaves.first { $0.kind == .avatar })
        #expect(avatar.frame.size == CGSize(width: 88, height: 88))
        let symbol = try #require(read[3].leaves.first { $0.kind == .symbol })
        #expect(symbol.frame.size == CGSize(width: 56, height: 56))
        #expect(read[4].pin == .bottom)
        #expect(read[6].children[1].scrolls && read[6].children[1].children.allSatisfy { $0.frame.width == 220 })
        #expect(read[7].kind == .card && read[7].resolvedLayout == .overlay(LayerNode.Alignment(horizontal: .start, vertical: .end)))
        #expect(read[7].leaves.filter { $0.kind == .title }.allSatisfy { $0.style.textColor == RGBColor(hex: 0xFFFFFF) })
        #expect(read[8].leaves.filter { $0.kind == .symbol }.allSatisfy { $0.frame.size == CGSize(width: 28, height: 28) })
        var keys: [String] = []
        func gather(_ node: LayerNode) {
            if let key = node.source?.key { keys.append(key) }
            node.children.forEach(gather)
        }
        gather(root)
        #expect(Set(keys).count == keys.count)
    }

    @Test func withoutTheMarkTheComponentsArePlain() throws {
        var lines = A2UIExporter.jsonLines(for: Self.screen([Self.blocks[0]]), surfaceID: "s")
        lines = lines.replacingOccurrences(of: "\"block\":\"imageGallery\",", with: "")
            .replacingOccurrences(of: ",\"block\":\"imageGallery\"", with: "")
        #expect(!lines.contains("imageGallery"))
        let root = try #require(A2UIImporter.importJSON(Data(lines.utf8)).screens.first?.root)
        #expect(Self.marked(in: root).isEmpty)
        #expect(root.leaves.filter { $0.kind == .image }.count == 5)

        let unknown = A2UIExporter.jsonLines(for: Self.screen([Self.blocks[0]]), surfaceID: "s")
            .replacingOccurrences(of: "\"imageGallery\"", with: "\"spaceship\"")
        let read = try #require(A2UIImporter.importJSON(Data(unknown.utf8)).screens.first?.root)
        #expect(Self.marked(in: read).isEmpty)
        #expect(read.leaves.filter { $0.kind == .image }.count == 5)
    }

    private static func surface(_ components: [String]) -> Data {
        let create = #"{"version":"1.0","createSurface":{"surfaceId":"s","catalogId":"urn:layer:a2ui:catalog:1"}}"#
        let updates = components.map { #"{"version":"1.0","updateComponents":{"surfaceId":"s","components":["# + $0 + "]}}" }
        return Data(([create] + updates).joined(separator: "\n").utf8)
    }

    private static func object(_ json: String) throws -> OrderedJSON.JSONValue {
        try JSONDecoder().decode(OrderedJSON.JSONValue.self, from: Data(json.utf8))
    }

    private static func settings(of block: BlockSpec) -> (fields: String, values: [PropertyKey: PropertyValue]) {
        var fields: [String] = []
        var values: [PropertyKey: PropertyValue] = [:]
        for property in block.propertySpecs {
            let name = property.key.rawValue
            switch property.type {
            case .number(let range, _):
                fields.append(#""\#(name)":\#(Int(range.upperBound))"#)
                values[property.key] = .number(range.upperBound)
            case .bool:
                let on = property.defaultValue != .bool(true)
                fields.append(#""\#(name)":\#(on)"#)
                values[property.key] = .bool(on)
            case .choice(let words):
                fields.append(#""\#(name)":"\#(words[words.count - 1])""#)
                values[property.key] = .text(words[words.count - 1])
            case .symbol:
                fields.append(#""\#(name)":"star""#)
                values[property.key] = .text("star")
            default:
                fields.append(#""\#(name)":"Saved places""#)
                values[property.key] = .text("Saved places")
            }
        }
        return (fields.map { "," + $0 }.joined(), values)
    }

    private static func screen(holding component: String, _ rest: [String] = []) throws -> (root: LayerNode, diagnostics: [A2UIDiagnostic]) {
        let lines = [#"{"id":"root","component":"Column","children":["part"]}"#, component] + rest
        let imported = A2UIImporter.importJSON(surface(lines), tokens: .standard, trustsLayerLook: false)
        return (try #require(imported.screens.first?.root), imported.diagnostics)
    }

    @Test func everyBlockOnTheScreenPromptIsAComponentInLayersCatalogue() throws {
        let validator = PayloadValidator(catalog: LayerCatalog.catalog, config: ValidationConfig(protocolVersion: .v10))
        #expect(LayerCatalog.blocks.map(\.a2uiComponent) == ["LayerImageGallery", "LayerProfileHeader", "LayerListSection",
                                                              "LayerStatRow", "LayerEmptyState", "LayerBottomActionBar",
                                                              "LayerSearchHeader", "LayerCarousel", "LayerHero", "LayerFeatureList"])
        for block in LayerCatalog.blocks {
            let written = #"{"id":"part","component":"\#(block.a2uiComponent)","children":["a"],"weight":1"#
                + Self.settings(of: block).fields
            try validator.validateComponent(try Self.object(written + "}"))
            let error = #expect(throws: A2UIValidationError.self, "\(block.id)") {
                try validator.validateComponent(try Self.object(written + #","colour":"red"}"#))
            }
            #expect(error?.details.map(\.path) == ["colour"], "\(block.id)")
        }
    }

    @Test func eachBlockComponentImportsAsItsLiveBlock() throws {
        for block in LayerCatalog.blocks {
            let (fields, values) = Self.settings(of: block)
            let (root, diagnostics) = try Self.screen(holding: #"{"id":"part","component":"\#(block.a2uiComponent)""# + fields + "}")
            #expect(diagnostics.isEmpty, "\(block.id): \(diagnostics)")
            let read = try #require(Self.marked(in: root).first, "\(block.id)")
            let made = LayerNode.block(block, setting: values)
            #expect(read.block?.id == block.id)
            #expect(read.content == made.content, "\(block.id)")
            #expect(read.isUntouched(asMade: made), "\(block.id)")
            #expect(read.liveBlockProperties().count == block.liveProperties.count, "\(block.id)")
            var keys: [String] = []
            func gather(_ node: LayerNode) {
                if let key = node.source?.key { keys.append(key) }
                node.children.forEach(gather)
            }
            gather(root)
            #expect(Set(keys).count == keys.count, "\(block.id): \(keys)")
        }
    }

    @Test func aSettingOutOfRangeOrOfTheWrongTypeIsSaidAndTheDefaultKept() throws {
        let cases = [
            (#"{"id":"part","component":"LayerListSection","count":12}"#, Catalogue.listSection),
            (#"{"id":"part","component":"LayerListSection","count":2.5}"#, Catalogue.listSection),
            (#"{"id":"part","component":"LayerProfileHeader","actions":"no"}"#, Catalogue.profileHeader),
            (#"{"id":"part","component":"LayerImageGallery","aspect":"wide"}"#, Catalogue.imageGallery),
        ]
        for (written, block) in cases {
            let (root, diagnostics) = try Self.screen(holding: written)
            #expect(diagnostics.contains { $0.componentID == "part" && $0.reason == .invalidComponent }, "\(written)")
            let read = try #require(Self.marked(in: root).first)
            #expect(read.isUntouched(asMade: LayerNode.block(block)), "\(written)")
        }
    }

    @Test func childrenFillTheSlotsAndWhatHasNoSlotFollowsTheBlock() throws {
        let (root, diagnostics) = try Self.screen(holding: #"{"id":"part","component":"LayerProfileHeader","children":["follow","name","bio","joined","links","message"]}"#, [
            #"{"id":"follow","component":"Button","child":"follow_label","variant":"primary","action":{"event":{"name":"follow"}}}"#,
            #"{"id":"follow_label","component":"Text","text":"Follow"}"#,
            ###"{"id":"name","component":"Text","text":"## Maya Okafor"}"###,
            #"{"id":"bio","component":"Text","text":"Ceramicist in Lisbon."}"#,
            #"{"id":"joined","component":"Text","text":"Joined 2024"}"#,
            #"{"id":"links","component":"Row","children":["site"]}"#,
            #"{"id":"site","component":"Text","text":"maya.studio"}"#,
            #"{"id":"message","component":"Button","child":"message_label","variant":"default","action":{"event":{"name":"write"}}}"#,
            #"{"id":"message_label","component":"Text","text":"Write"}"#,
        ])
        #expect(diagnostics.allSatisfy { $0.reason == .actionNotRun }, "\(diagnostics)")
        let header = try #require(Self.marked(in: root).first)
        let made = LayerNode.block(Catalogue.profileHeader)
        #expect(header.leaves.map(\.kind) == made.leaves.map(\.kind))
        #expect(header.leaves.map(\.writtenWords) == ["", "Maya Okafor", "Ceramicist in Lisbon.", "Follow", "Write"])
        #expect(header.leaves.map(\.style) == made.leaves.map(\.style))
        #expect(header.leaves.map(\.frame.size) == made.leaves.map(\.frame.size))
        #expect(header.leaves[4].content.buttonLook == .bordered)
        let place = try #require(root.children.firstIndex { $0.block != nil })
        let after = root.children[(place + 1)...]
        #expect(after.map { $0.leaves.map(\.writtenWords) } == [["Joined 2024"], ["maya.studio"]])
    }

    @Test func plainTextsFillWordsInOrderWhateverTheirSlotsKind() throws {
        let (root, diagnostics) = try Self.screen(holding: #"{"id":"part","component":"LayerCarousel","count":2,"children":["picks","orzo","orzo_time","galette","galette_time"]}"#, [
            #"{"id":"picks","component":"Text","text":"This week"}"#,
            #"{"id":"orzo","component":"Text","text":"Lemon orzo"}"#,
            #"{"id":"orzo_time","component":"Text","text":"20 minutes","variant":"caption"}"#,
            #"{"id":"galette","component":"Text","text":"Plum galette"}"#,
            #"{"id":"galette_time","component":"Text","text":"For the weekend","variant":"caption"}"#,
        ])
        #expect(diagnostics.isEmpty, "\(diagnostics)")
        let carousel = try #require(Self.marked(in: root).first)
        let words = carousel.leaves.filter(\.kind.spec.hasWords)
        #expect(words.map(\.writtenWords) == ["This week", "Lemon orzo", "20 minutes", "Plum galette", "For the weekend"])
        #expect(words.map(\.kind) == [.text, .text, .body, .text, .body])
        #expect(carousel.leaves.map(\.style) == LayerNode.block(Catalogue.carousel, setting: [.count: .number(2)]).leaves.map(\.style))

        let (stats, _) = try Self.screen(holding: #"{"id":"part","component":"LayerStatRow","count":2,"children":["a","b","c","d"]}"#, [
            #"{"id":"a","component":"Text","text":"12"}"#, #"{"id":"b","component":"Text","text":"Trips"}"#,
            #"{"id":"c","component":"Text","text":"31"}"#, #"{"id":"d","component":"Text","text":"Countries"}"#,
        ])
        #expect(try #require(Self.marked(in: stats).first).leaves.map(\.writtenWords) == ["12", "Trips", "31", "Countries"])
    }

    @Test func aPlainTextFillsTheNextWordsSlotEvenWhenItIsATitle() throws {
        let cases = [
            ("LayerHero", "Walks along the Douro", "Six routes from the old town to the coast."),
            ("LayerProfileHeader", "Maya Okafor", "Ceramicist in Lisbon."),
            ("LayerEmptyState", "No trips yet", "Plan one and it shows up here."),
        ]
        for (component, first, second) in cases {
            let (root, diagnostics) = try Self.screen(holding: #"{"id":"part","component":"\#(component)","children":["first","second"]}"#, [
                #"{"id":"first","component":"Text","text":"\#(first)"}"#,
                #"{"id":"second","component":"Text","text":"\#(second)","variant":"caption"}"#,
            ])
            #expect(diagnostics.isEmpty, "\(component): \(diagnostics)")
            let block = try #require(Self.marked(in: root).first, "\(component)")
            let words = block.leaves.filter { [.title, .text, .body].contains($0.kind) }
            #expect(words.map(\.kind) == [.title, .body], "\(component)")
            #expect(words.map(\.writtenWords) == [first, second], "\(component)")
            #expect(root.children.count == 1, "\(component)")
        }
    }

    @Test func aSlotAWrittenSettingGaveWordsIsAlreadyFilled() throws {
        let cards = ["orzo", "orzo_time", "galette", "galette_time", "tart", "tart_time"]
        let words = ["Lemon orzo", "20 minutes", "Plum galette", "For the weekend", "Pear tart", "An hour"]
        let (root, diagnostics) = try Self.screen(
            holding: #"{"id":"part","component":"LayerCarousel","header":"Trending","count":3,"children":["# + cards.map { "\"\($0)\"" }.joined(separator: ",") + "]}",
            zip(cards, words).map { #"{"id":"\#($0)","component":"Text","text":"\#($1)"}"# })
        #expect(diagnostics.isEmpty, "\(diagnostics)")
        let carousel = try #require(Self.marked(in: root).first)
        #expect(carousel.leaves.filter(\.kind.spec.hasWords).map(\.writtenWords) == ["Trending"] + words)
        #expect(root.children.count == 1)

        let (list, _) = try Self.screen(holding: #"{"id":"part","component":"LayerListSection","header":"Schedule","children":["note"]}"#, [
            #"{"id":"note","component":"Text","text":"Changes apply tonight."}"#,
        ])
        let section = try #require(Self.marked(in: list).first)
        #expect(section.leaves.first?.writtenWords == "Schedule")
        #expect(list.children.dropFirst().map { $0.leaves.map(\.writtenWords) } == [["Changes apply tonight."]])
    }

    @Test func listRowsFillAListSectionsRows() throws {
        let (root, diagnostics) = try Self.screen(holding: #"{"id":"part","component":"LayerListSection","header":"Schedule","children":["quiet","sound"]}"#, [
            #"{"id":"quiet","component":"LayerListRow","text":"Quiet hours","symbol":"moon","detail":"22:00 – 07:00"}"#,
            #"{"id":"sound","component":"LayerListRow","text":"Sound","accessory":"none"}"#,
        ])
        #expect(diagnostics.isEmpty, "\(diagnostics)")
        var section = try #require(Self.marked(in: root).first)
        let rows = section.leaves.filter { $0.kind == .listRow }
        #expect(section.leaves.first?.writtenWords == "Schedule")
        #expect(rows.map(\.writtenWords) == ["Quiet hours", "Sound", "Sounds"])
        #expect(rows.map(\.content.symbol) == ["moon", "hand.raised", "speaker.wave.2"])
        #expect(rows[0].content[.detail] == .text("22:00 – 07:00"))
        #expect(rows[1].content[.accessory] == .text("none"))
        let changed = section.setBlockProperty(.count, to: .number(2))
        #expect(changed)
        #expect(section.leaves.filter { $0.kind == .listRow }.map(\.writtenWords) == ["Quiet hours", "Sound"])
    }

    @Test func aListRowIsWrittenAsOneComponentAndReadBack() throws {
        let validator = PayloadValidator(catalog: LayerCatalog.catalog, config: ValidationConfig(protocolVersion: .v10))
        let written = #"{"id":"part","component":"LayerListRow","text":"Wi-Fi","symbol":"wifi","detail":"Home","accessory":"none"}"#
        try validator.validateComponent(try Self.object(written))
        #expect(throws: A2UIValidationError.self) {
            try validator.validateComponent(try Self.object(#"{"id":"part","component":"LayerListRow","accessory":"arrow"}"#))
        }
        let (root, diagnostics) = try Self.screen(holding: written)
        #expect(diagnostics.isEmpty, "\(diagnostics)")
        let row = try #require(root.leaves.first)
        #expect(row.kind == .listRow)
        #expect(row.writtenWords == "Wi-Fi")
        #expect([.symbol, .detail, .accessory].map { row.content[$0] } == [.text("wifi"), .text("Home"), .text("none")])
        let exported = A2UIExporter.jsonLines(for: root, surfaceID: "s")
        #expect(!exported.contains("LayerListRow"))
        #expect(exported.contains(#""component":"Row""#))
    }

    @Test func aStreamedBlockShowsItsSampleThenFillsAsItsChildrenArrive() throws {
        let lines = [
            #"{"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["person"]}]}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"person","component":"LayerProfileHeader","children":["name","bio"]}]}}"#,
            ###"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"name","component":"Text","text":"## Maya Okafor"}]}}"###,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"bio","component":"Text","text":"Ceramicist in Lisbon."}]}}"#,
        ]
        var stream = A2UIStream(tokens: .standard)
        var text = ""
        var shown: [[String]] = []
        for line in lines {
            text += line + "\n"
            if let root = stream.take(text, isComplete: false) {
                let header = try #require(Self.marked(in: root).first)
                shown.append(header.leaves.map(\.writtenWords).filter { !$0.isEmpty }.prefix(2).map(\.self))
            }
        }
        #expect(shown == [["Alex Morgan", "Designer and photographer, sharing work in progress."],
                          ["Maya Okafor", "Designer and photographer, sharing work in progress."],
                          ["Maya Okafor", "Ceramicist in Lisbon."]])
        #expect(stream.take(text, isComplete: true) == nil)
        #expect(stream.diagnostics.isEmpty, "\(stream.diagnostics)")
    }

    @Test func theA2UIPromptNamesEveryBlockAndTheListRow() {
        let form = A2UIPrompt.form
        for block in LayerCatalog.blocks {
            #expect(form.contains("\n- \(block.a2uiComponent): "), "\(block.id)")
        }
        #expect(form.contains("\n- LayerListRow: "))
        #expect(form.contains("- LayerListSection: header, words; count, 1 to 8; holds Text, LayerListRow ×3: "))
        #expect(form.contains("children: optional, components that replace its sample content in order"))
        #expect(form.contains("- LayerSearchHeader: filters, true or false; holds LayerSearchField, ChoicePicker with displayStyle chips: "))
        #expect(form.components(separatedBy: "set count to the number of items its children give").count == 2)
        let rules = A2UIPrompt.rules
        #expect(rules.contains("a profile starts with a LayerProfileHeader"))
        for block in LayerCatalog.blocks { #expect(!rules.contains(block.writtenNames[0]), "\(block.id)") }
    }
}
