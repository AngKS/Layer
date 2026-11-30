import CoreGraphics
import Foundation
import Testing
@testable import Layer

// What a model is told to write a screen comes from the catalogue (spec §10, Goal 7): each screen prompt names the
// kinds and blocks told to it and no others, describes each one its entry describes with a line that reads back, gives
// the rule each one has for when it fits, and an outline a model writes with every new kind and block reads into
// their nodes.

@Suite struct GenerationCatalogueTests {
    /// Descriptions that between them show every example, and one that suits none.
    private static let briefs = ["a profile", "notification settings", "a product page", "a checkout form",
                                 "an empty inbox", "log in", "a weather dashboard"]

    /// The kinds a prompt lists on its `Kinds:` line.
    private static func listedKinds(in prompt: String) -> [String] {
        guard let line = prompt.split(separator: "\n").first(where: { $0.hasPrefix("Kinds: ") }),
              let end = line.range(of: ". Use only") else { return [] }
        return line[line.index(line.startIndex, offsetBy: 7)..<end.lowerBound].components(separatedBy: ", ")
    }

    private static func onScreens(_ audience: Exposure) -> [ElementKind] {
        Catalogue.kinds(exposedTo: audience).filter { $0.spec.belongsOnScreens }
    }

    /// Every container marked as a block, depth first.
    private static func blocks(in node: LayerNode) -> [LayerNode] {
        (node.block != nil ? [node] : []) + node.children.flatMap(blocks)
    }

    /// `text` read as a generated screen is read (`OutlineStream`): its look numbers passed over, then fixed.
    private static func generated(_ text: String) throws -> LayerNode {
        var stream = OutlineStream(tokens: .standard)
        let taken = stream.take(text, isComplete: true)
        return try #require(taken, "\(text)")
    }

    private static func value(_ node: LayerNode, _ key: PropertyKey) -> PropertyValue? {
        node.kind.spec.property(key).flatMap(node.content.value(of:))
    }

    // MARK: - What each prompt names

    @Test func theFullPromptNamesEveryKindAndBlockToldToIt() {
        // Plan 4's kinds and every block are told to it (spec §10).
        let told = Self.onScreens(.screenPrompt)
        for kind in [ElementKind.segmentedControl, .slider, .stepper, .pickerMenu, .listRow, .tabBar] {
            #expect(told.contains(kind), "\(kind)")
        }
        #expect(Catalogue.blocks(exposedTo: .screenPrompt).map(\.id) == Catalogue.blocks.map(\.id))

        for brief in Self.briefs {
            let prompt = ScreenPrompt.instructions(.full, for: brief)
            #expect(Self.listedKinds(in: prompt) == told.map { $0.spec.writtenNames[0] }, "\(brief)")
            for kind in told where kind.spec.modelDescription != nil {
                #expect(prompt.contains("\n- \(kind.spec.writtenNames[0]): "), "\(brief): \(kind)")
            }
            for block in Catalogue.blocks(exposedTo: .screenPrompt) {
                #expect(prompt.contains("\n- \(block.writtenNames[0]): "), "\(brief): \(block.id)")
            }
        }
    }

    @Test func theCompactPromptNamesOnlyWhatIsToldToIt() {
        let told = Self.onScreens(.compactScreenPrompt)
        // The user's case needs the gallery and the profile header (spec §10); the empty example writes an empty state.
        #expect(Catalogue.blocks(exposedTo: .compactScreenPrompt).map(\.id) == ["imageGallery", "profileHeader", "emptyState"])
        for brief in Self.briefs {
            let prompt = ScreenPrompt.instructions(.compact, for: brief)
            #expect(Self.listedKinds(in: prompt) == told.map { $0.spec.writtenNames[0] }, "\(brief)")
            #expect(ScreenPrompt.kindNames(.compact) == told.map { $0.spec.writtenNames[0] })
            for kind in Self.onScreens(.screenPrompt) where !told.contains(kind) {
                #expect(!prompt.contains(kind.spec.writtenNames[0]), "\(brief): \(kind)")
            }
            for block in Catalogue.blocks {
                let isTold = block.exposure.contains(.compactScreenPrompt)
                #expect(prompt.contains("\n- \(block.writtenNames[0]): ") == isTold, "\(brief): \(block.id)")
                if !isTold { #expect(!prompt.contains(block.writtenNames[0]), "\(brief): \(block.id)") }
            }
        }
    }

    /// About a quarter of the on-device model's 4,096-token context, at about four characters a token, whichever
    /// example it is shown.
    @Test func theCompactPromptStaysUnderItsBar() {
        for brief in Self.briefs {
            let count = ScreenPrompt.instructions(.compact, for: brief).count
            #expect(count < 4_000, "\(brief): \(count) characters")
        }
    }

    // MARK: - What each one is told

    /// The looks a prompt names are the words its kinds' properties are written with: a kind's own when only it has
    /// them, and none of a kind the prompt doesn't tell.
    @Test func theLooksComeFromTheKindsTold() {
        let full = ScreenPrompt.looks(.full)
        for words in ["filled, bordered or plain for a button", "on or off", "40% for a progress bar",
                      "chevron or no chevron for a list row", "bold or semibold", "text grey for quieter words"] {
            #expect(full.contains(words), "\(words)")
        }
        let compact = ScreenPrompt.looks(.compact)
        #expect(compact.contains("filled, bordered or plain for a button") && compact.contains("on or off"))
        #expect(!compact.contains("chevron"))
    }

    /// Each kind its entry describes, and each block, is told with a line made from its entry, which reads back as
    /// that kind holding the values the line shows, or as that block with its values.
    @Test func everyHintsLineReadsBackAsWhatItDescribes() throws {
        let described = Self.onScreens(.screenPrompt).filter { $0.spec.modelDescription != nil }
        #expect(described.count >= 5)
        for kind in described {
            let line = ScreenPrompt.sampleLine(kind)
            #expect(ScreenPrompt.hint(kind)?.hasSuffix(", such as \(line)") == true, "\(line)")
            let sample = ScreenPrompt.sample(kind)
            let read = try #require(Self.generated(line).leaves.first, "\(line)")
            #expect(read.kind == kind, "\(line)")
            for property in kind.spec.properties where property.outline != .notWritten {
                #expect(read.content.value(of: property) == sample.content.value(of: property), "\(line): \(property.key.rawValue)")
            }
        }
        for block in Catalogue.blocks {
            let line = ScreenPrompt.sampleLine(block)
            #expect(ScreenPrompt.hint(block).contains(line), "\(line)")
            let read = try #require(Self.blocks(in: Self.generated(line)).first, "\(line)")
            #expect(read.block?.id == block.id, "\(line)")
            for property in block.properties {
                #expect(block.value(property.spec.key, in: read.content) == block.value(property.spec.key, in: LayerNode.Content()),
                        "\(line): \(property.spec.key.rawValue)")
            }
        }
    }

    @Test func theHintsSayWhatEachIsInItsEntrysWords() {
        #expect(ScreenPrompt.hint(.segmentedControl)
            == "- segmented control: two to five segments, one chosen, such as segmented control: Day / Week / Month [selected Week]")
        #expect(ScreenPrompt.hint(.pickerMenu)
            == "- picker menu: its words, and one of its options chosen, such as picker menu: Sort by [options Newest / Oldest / Price, selected Oldest]")
        #expect(ScreenPrompt.hint(.title) == nil)
        #expect(ScreenPrompt.hint(Catalogue.imageGallery)
            == "- image gallery: a grid of square images filling the width: its columns (2 to 4) and how many images (1 to 24), such as image gallery [3 columns, 6 images]")
        // A block's parts that hold words are told as the lines under it, in order.
        #expect(ScreenPrompt.hint(Catalogue.profileHeader).hasSuffix("; under it: title, body, button, button"))
    }

    /// The rules move to the blocks and kinds where they fit (spec §10): each told one's rule is in its prompt, and
    /// none that isn't told.
    @Test func eachToldKindAndBlockGivesItsRule() {
        for room in [ScreenPrompt.Room.compact, .full] {
            let rules = ScreenPrompt.rules(room)
            for block in Catalogue.blocks {
                guard let rule = block.screenRule else { continue }
                #expect(rules.contains(rule) == block.exposure.contains(room.audience), "\(room): \(block.id)")
            }
            for kind in ElementKind.allCases {
                guard let rule = kind.spec.screenRule else { continue }
                #expect(rules.contains(rule) == kind.spec.exposure.contains(room.audience), "\(room): \(kind)")
            }
            #expect(!rules.contains("a profile starts with an avatar"), "\(room)")
        }
        let full = ScreenPrompt.rules(.full)
        for rule in ["a profile starts with a profile header", "a gallery is an image gallery", "an empty screen is an empty state",
                     "the main action of a long screen goes in a bottom action bar", "are a tab bar", "go in a list section"] {
            #expect(full.contains(rule), "\(rule)")
        }
        #expect(full.contains("settings are rows of text and a toggle") && full.contains("are list rows"))
        let compact = ScreenPrompt.rules(.compact)
        #expect(compact.contains("a profile starts with a profile header") && compact.contains("a gallery is an image gallery"))
        #expect(!compact.contains("tab bar") && !compact.contains("list section"))
    }

    /// One example now writes blocks (spec §10): the profile opens with a profile header and shows its work in an image
    /// gallery, each written as the prompts teach.
    @Test func theProfileExampleWritesItsBlocks() throws {
        let profile = try #require(ScreenPrompt.library.first { $0.name == "profile" })
        let root = try Self.generated(profile.lines)
        #expect(Self.blocks(in: root).map(\.block?.id) == ["profileHeader", "imageGallery"])
        let header = try #require(Self.blocks(in: root).first)
        #expect(header.leaves.map(\.writtenWords) == ["", "Maya Okafor", "Ceramicist in Lisbon. Small-batch tableware.", "Follow", "Message"])
        #expect(ScreenPrompt.instructions(.compact, for: "a profile").contains("\nprofile header:\n  title: Maya Okafor\n"))
        #expect(profile.lines.contains(ScreenPrompt.sampleLine(Catalogue.imageGallery)))
    }

    /// The empty example writes an empty state, as the rule says an empty screen is, and the compact prompt that may
    /// show it names the block and its rule.
    @Test func theEmptyExampleWritesAnEmptyState() throws {
        let empty = try #require(ScreenPrompt.library.first { $0.name == "empty" })
        let root = try Self.generated(empty.lines)
        let blocks = Self.blocks(in: root)
        #expect(blocks.map(\.block?.id) == ["emptyState"])
        #expect(blocks.first?.leaves.map(\.writtenWords)
            == ["tray", "No orders yet", "When you buy something, it shows up here with its tracking.", "Browse the shop"])
        #expect(root.leaves.count == blocks.first?.leaves.count)
        let compact = ScreenPrompt.instructions(.compact, for: "an empty inbox")
        #expect(compact.contains("\nempty state:\n  symbol: tray\n"))
        #expect(compact.contains("\n- empty state: ") && compact.contains("an empty screen is an empty state"))
    }

    // MARK: - The A2UI prompt

    /// The A2UI prompt names the components the catalogue writes the kinds told to the screen prompts as, where a
    /// model's own is read back as that kind (`A2UIMapping.readsForeign`), each with its fields and what it is in its
    /// entry's words; and the Basic ChoicePicker, which Layer reads as radio buttons or checkboxes. Blocks aren't A2UI:
    /// a model writes their parts.
    @Test func theA2UIPromptNamesTheNewComponents() throws {
        let prompt = A2UIPrompt.instructions(for: "a booking screen")
        let named = Catalogue.kinds(exposedTo: .screenPrompt).compactMap { kind -> String? in
            guard let mapping = kind.spec.a2ui, mapping.readsForeign, kind.spec.modelDescription != nil else { return nil }
            return mapping.component
        }
        #expect(named.contains("Slider") && named.contains("LayerStepper") && named.contains("LayerTabBar"))
        for component in named {
            #expect(prompt.contains("\n- \(component): "), "\(component)")
        }
        #expect(prompt.contains(
            "\n- Slider: label, min, max, value and steps, how many equal steps from min to max: a number set by dragging its knob"
                + " between a minimum and a maximum.\n"))
        #expect(prompt.contains(
            "\n- LayerStepper: label, value, min, max and step: its words and a number raised or lowered by its step, within a range.\n"))
        #expect(prompt.contains(
            #"\#n- LayerTabBar: items, each {"title":"…","symbol":"…"} and selection, the chosen one counted from 0: up to five tabs,"#))
        #expect(prompt.contains("\n- ChoicePicker: "))
        for block in Catalogue.blocks { #expect(!prompt.contains(block.writtenNames[0]), "\(block.id)") }
    }

    /// What the A2UI prompt names reads back as it says, from a model that writes no Layer look: a Slider, a
    /// LayerStepper and a LayerTabBar as their kinds, a ChoicePicker as radio buttons.
    @Test func whatTheA2UIPromptNamesReadsBackAsItSays() throws {
        let lines = [
            #"{"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["volume","guests","size","tabs"]}]}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"volume","component":"Slider","label":"Volume","min":0,"max":100,"value":30,"steps":20}]}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"guests","component":"LayerStepper","label":"Guests","value":2,"min":1,"max":8,"step":1}]}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"size","component":"ChoicePicker","label":"Size","variant":"mutuallyExclusive","options":[{"label":"Small","value":"small"},{"label":"Large","value":"large"}],"value":["large"]}]}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"tabs","component":"LayerTabBar","items":[{"title":"Home","symbol":"house"},{"title":"Trips","symbol":"suitcase"}],"selection":1}]}}"#,
        ]
        let imported = A2UIImporter.importJSON(Data(lines.joined(separator: "\n").utf8), tokens: .standard, trustsLayerLook: false)
        #expect(imported.diagnostics.isEmpty, "\(imported.diagnostics)")
        let leaves = try #require(imported.screens.first?.root.leaves)
        #expect(leaves.map(\.kind) == [.slider, .stepper, .text, .radio, .text, .radio, .text, .tabBar])
        #expect([.value, .minimum, .maximum, .step].map { Self.value(leaves[0], $0) } == [.number(30), .number(0), .number(100), .number(5)])
        #expect(leaves[1].writtenWords == "Guests")
        #expect([.value, .minimum, .maximum].map { Self.value(leaves[1], $0) } == [.number(2), .number(1), .number(8)])
        #expect(leaves.filter { $0.kind == .radio }.map(\.content.isOn) == [false, true])
        #expect(Self.value(leaves[7], .items) == .items([PropertyItem(title: "Home", symbol: "house"),
                                                         PropertyItem(title: "Trips", symbol: "suitcase")]))
        #expect(Self.value(leaves[7], .selection) == .number(1))
        #expect(leaves[7].pin == .bottom)
    }

    // MARK: - What a model writes

    /// An outline written as a model writes one from the full prompt, with each of plan 4's kinds and every block,
    /// reads into those kinds and blocks holding what it says.
    @Test func aModelsOutlineWithEveryNewKindAndBlockReadsIntoTheirNodes() throws {
        let root = try Self.generated("""
            title: Trip settings
            segmented control: Flights / Hotels / Cars [selected Hotels]
            slider [value 30, from 0 to 100, step 5]
            stepper: Travellers [value 2, from 1 to 9]
            picker menu: Currency [options Euro / Pound / Dollar, selected Pound]
            list row: Notifications [symbol bell, detail Daily]
            list row: Privacy [no chevron]

            list section [2 rows]:
              text: Documents
              list row: Passport
              list row: Insurance

            profile header:
              title: Ana Lima
              body: Travels light, writes slowly.
              button: Follow
              button: Message [bordered]
            stat row [2 stats]:
              text: 12
              body: Trips
              text: 31
              body: Countries
            image gallery [2 columns, 4 images]

            empty state [symbol suitcase, no action]:
              title: No trips yet
              body: Plan one to see it here.

            bottom action bar [secondary]:
              button: Book now
              button: Not now [plain]

            tab bar: Explore (map) / Trips (suitcase) / Profile (person) [selected Trips]
            """)
        let leaves = root.leaves

        let segments = try #require(leaves.first { $0.kind == .segmentedControl })
        #expect(Self.value(segments, .segments) == .texts(["Flights", "Hotels", "Cars"]))
        #expect(Self.value(segments, .selection) == .number(1))

        let slider = try #require(leaves.first { $0.kind == .slider })
        #expect([.value, .minimum, .maximum, .step].map { Self.value(slider, $0) } == [.number(30), .number(0), .number(100), .number(5)])

        let stepper = try #require(leaves.first { $0.kind == .stepper })
        #expect(stepper.writtenWords == "Travellers")
        #expect([.value, .minimum, .maximum, .step].map { Self.value(stepper, $0) } == [.number(2), .number(1), .number(9), .number(1)])

        let menu = try #require(leaves.first { $0.kind == .pickerMenu })
        #expect(menu.writtenWords == "Currency")
        #expect(Self.value(menu, .options) == .texts(["Euro", "Pound", "Dollar"]))
        #expect(Self.value(menu, .selection) == .number(1))

        let rows = Array(leaves.filter { $0.kind == .listRow }.prefix(2))
        #expect(rows.map(\.writtenWords) == ["Notifications", "Privacy"])
        #expect(rows.map { Self.value($0, .symbol) } == [.text("bell"), nil])
        #expect(rows.map { Self.value($0, .detail) } == [.text("Daily"), .text("")])
        #expect(rows.map { Self.value($0, .accessory) } == [.text("chevron"), .text("none")])

        let bar = try #require(leaves.first { $0.kind == .tabBar })
        #expect(Self.value(bar, .items) == .items([PropertyItem(title: "Explore", symbol: "map"),
                                                   PropertyItem(title: "Trips", symbol: "suitcase"),
                                                   PropertyItem(title: "Profile", symbol: "person")]))
        #expect(Self.value(bar, .selection) == .number(1))
        #expect(bar.pin == .bottom && root.children.contains { $0.kind == .tabBar })

        let blocks = Self.blocks(in: root)
        #expect(blocks.map(\.block?.id) == ["listSection", "profileHeader", "statRow", "imageGallery", "emptyState", "bottomActionBar"])
        #expect(blocks[0].leaves.filter { $0.kind != .divider }.map(\.writtenWords) == ["Documents", "Passport", "Insurance"])
        #expect(blocks[0].leaves.filter { $0.kind == .listRow }.count == 2)
        #expect(Catalogue.listSection.value(.count, in: blocks[0].content) == .number(2))
        #expect(blocks[1].leaves.map(\.writtenWords) == ["", "Ana Lima", "Travels light, writes slowly.", "Follow", "Message"])
        #expect(blocks[2].leaves.map(\.writtenWords) == ["12", "Trips", "31", "Countries"])
        guard case .grid(let grid)? = blocks[3].layout else { Issue.record("the gallery isn't a grid"); return }
        #expect(grid.columns == 2 && blocks[3].children.count == 4 && blocks[3].leaves.allSatisfy { $0.kind == .image })
        #expect(blocks[4].leaves.map(\.kind) == [.symbol, .title, .body])
        #expect(blocks[4].leaves.map(\.writtenWords) == ["suitcase", "No trips yet", "Plan one to see it here."])
        #expect(blocks[5].pin == .bottom)
        #expect(blocks[5].leaves.map(\.writtenWords) == ["Book now", "Not now"])
        // The bar's button is the screen's one primary action (spec §10).
        let filled = leaves.filter { $0.kind == .button && ($0.content.buttonLook ?? .filled) == .filled }
        #expect(filled.map(\.writtenWords) == ["Book now"])
        // The blocks that stand on the screen are its own children.
        #expect(root.children.contains { $0.block?.id == "emptyState" } && root.children.contains { $0.block?.id == "bottomActionBar" })
    }
}
