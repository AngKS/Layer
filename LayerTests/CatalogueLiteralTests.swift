import Foundation
@_weakLinked import FoundationModels
import Testing
@testable import Layer

/// Siri's enums and descriptions, and the on-device voice's `@Guide`, stay literals. These hold them to the catalogue
/// by reading what Siri and the model read: the app's App Intents metadata and the tool's JSON schema. When a test
/// here fails, the literal or the catalogue has drifted; which one to change is a decision, not a fix.
@Suite struct CatalogueLiteralTests {
    @Test func siriOffersTheKindsTheCatalogueGivesIt() throws {
        let siri = Catalogue.kinds(exposedTo: .siri)
        let cases = try IntentMetadata.enumCases("ElementKindChoice")
        #expect(Set(cases.map(\.identifier)) == Set(siri.map(\.rawValue)))
        for (identifier, title) in cases {
            let kind = try #require(ElementKind(rawValue: identifier), "\(identifier) isn't a kind")
            #expect(title == kind.spec.siriDisplayName, Comment(rawValue: identifier))
        }
        // The `.text` fallback is never taken for a kind Siri is told about.
        for choice in ElementKindChoice.allCases {
            #expect(choice.element.rawValue == choice.rawValue)
        }
        for kind in ElementKind.allCases where !siri.contains(kind) {
            #expect(ElementKindChoice(rawValue: kind.rawValue) == nil, Comment(rawValue: kind.rawValue))
        }
    }

    @Test func siriButtonStylesAreTheButtonLooks() throws {
        guard case .choice(let words) = PropertySpec.buttonLook.type else {
            Issue.record("a button's look isn't a choice")
            return
        }
        #expect(ButtonLookOption.allCases.map(\.rawValue) == words)
    }

    @Test func addElementNamesTheKindsSiriCanAdd() throws {
        let named = IntentMetadata.listedNames(
            in: try IntentMetadata.parameterDescription("AddElementIntent", "kind"), after: "What to add: ")
        let expected = Catalogue.kinds(exposedTo: .siri)
            .filter { !$0.spec.writtenNames.isEmpty }
            .map { $0.spec.siriDisplayName.lowercased() }
        #expect(expected.count == 20)
        #expect(Set(named) == Set(expected))
    }

    @Test func buildScreenNamesTheKindsAScreenIsWrittenWith() throws {
        let named = IntentMetadata.listedNames(in: try IntentMetadata.intentDescription("BuildScreenIntent"), after: "Kinds: ")
        let expected = Catalogue.kinds(exposedTo: .siri)
            .filter { $0.spec.belongsOnScreens }
            .compactMap { $0.spec.writtenNames.first }
        #expect(expected.count == 19)
        #expect(Set(named) == Set(expected))
    }

    @Test func siriNamesEveryPropertyLookWord() throws {
        let texts = [
            try IntentMetadata.parameterDescription("AddElementIntent", "look"),
            try IntentMetadata.intentDescription("BuildScreenIntent"),
        ]
        for text in texts {
            #expect(Self.lookWordsMissing(from: text, kinds: Catalogue.kinds(exposedTo: .siri)) == [], "\(text.prefix(40))…")
        }
    }

    /// The on-device model's styleElement look guide names every look word of the kinds told to it (Goal 7), as Siri's
    /// look parameters do, but for those cut on purpose to keep its profile within the 3,400 tokens allowed it (spec §12).
    @Test func onDeviceVoiceIsToldTheLookWordsOfItsKinds() throws {
        let schema = try HostedModelExecutor.jsonSchema(of: StyleElementTool.Arguments.generationSchema)
        let object = try #require(try JSONSerialization.jsonObject(with: schema) as? [String: Any])
        let properties = try #require(object["properties"] as? [String: Any])
        let look = try #require(properties["look"] as? [String: Any])
        let description = try #require(look["description"] as? String)
        // Cut on purpose for the token budget, each as the test says it: none. Naming every one, the profile with one
        // screen measured 3,395 tokens on 2026-12-01, 33 more than without plan 4's words: a word added past this
        // needs a cut here.
        let cut: [String] = []
        #expect(Self.lookWordsMissing(from: description, kinds: Catalogue.kinds(exposedTo: .onDeviceVoice)) == cut,
                "\(description)")
    }

    /// Each look word form of `kinds`' properties that `text` doesn't name, as "<kind>'s <key>: <form>": each value's
    /// first look word, a percentage, `selected`, a `.named` name, and `from … to`.
    private static func lookWordsMissing(from text: String, kinds: [ElementKind]) -> [String] {
        func isOneToken(_ word: String) -> Bool { word.allSatisfy { $0.isLetter || $0.isNumber || $0 == "%" } }
        let words = Set(text.split { !isOneToken(String($0)) }.map { $0.lowercased() })
        // A look word of more than one token, "any aspect", "16:9" or "no chevron", is looked for as it is written.
        let phrases = text.lowercased()
        var missing: [String] = []
        for kind in kinds {
            for property in kind.spec.properties {
                let unnamed: [String]
                switch property.outline {
                case .lookWords(let values):
                    unnamed = values.map { $0.words.first ?? "" }
                        .filter { isOneToken($0) ? !words.contains($0) : !phrases.contains($0) }
                case .percent:
                    unnamed = words.contains("percentage") || words.contains { $0.hasSuffix("%") } ? [] : ["a percentage"]
                case .selected:
                    unnamed = words.contains("selected") ? [] : ["selected"]
                case .named(let name):
                    unnamed = words.contains(name) ? [] : [name]
                case .from:
                    unnamed = words.contains("from") && words.contains("to") ? [] : ["from … to"]
                case .to, .words, .notWritten:
                    unnamed = []
                }
                missing += unnamed.map { "\(kind.rawValue)'s \(property.key.rawValue): \($0)" }
            }
        }
        return missing
    }

    @Test func onDeviceVoiceIsToldTheKindsTheCatalogueGivesIt() throws {
        let schema = try HostedModelExecutor.jsonSchema(of: AddElementTool.Arguments.generationSchema)
        let object = try #require(try JSONSerialization.jsonObject(with: schema) as? [String: Any])
        let properties = try #require(object["properties"] as? [String: Any])
        let kind = try #require(properties["kind"] as? [String: Any])
        let description = try #require(kind["description"] as? String)
        #expect(Set(IntentMetadata.listedNames(in: description, after: "One of: "))
            == Set(Catalogue.writtenKindNames(exposedTo: .onDeviceVoice) + Catalogue.writtenBlockNames(exposedTo: .onDeviceVoice)))
    }

    @Test func everyKindToldToVoiceCanBeAdded() {
        let hosted = Catalogue.kinds(exposedTo: .hostedVoice)
        #expect(Set(Catalogue.kinds(exposedTo: .onDeviceVoice)).isSubset(of: Set(hosted)))
        for kind in hosted {
            #expect(kind.spec.belongsOnScreens, Comment(rawValue: kind.rawValue))
            #expect(LookWords.kind(named: kind.spec.writtenNames.first ?? "") == kind, Comment(rawValue: kind.rawValue))
        }
    }

    /// Each screen prompt lists the kinds told to it (spec §10): the full one plan 4's kinds too, the tab bar among them,
    /// the compact one the kinds it has always listed.
    @Test func theScreenPromptsAreToldTheKindsTheyList() {
        for room in [ScreenPrompt.Room.compact, .full] {
            let listed = ScreenPrompt.kindNames(room).compactMap(LookWords.kind(named:))
            #expect(Catalogue.kinds(exposedTo: room.audience) == listed, "\(room)")
        }
        #expect(ScreenPrompt.kindNames(.compact) == ["title", "body", "image", "button", "text field", "divider", "symbol", "text",
                                                     "toggle", "avatar", "checkbox", "radio", "progress"])
        #expect(ScreenPrompt.kindNames(.full).last == "tab bar")
    }

    /// Call 15: the words are today's, in the catalogue's order.
    @MainActor @Test func voiceRefusesWithTheKindsItCanAdd() {
        #expect(VoiceToolbox.cantAdd("spaceship")
            == "I can't add “spaceship”. The kinds are title, body, image, button, text field, divider, symbol, text, toggle, avatar, checkbox, radio, progress, segmented control, slider, stepper, picker menu, list row and tab bar."
            + " The blocks are image gallery, profile header, list section, stat row, empty state and bottom action bar.")
    }

    @MainActor @Test func aFieldIsntCalledByWhatItIsFor() {
        let names = VoiceToolbox.kindNames(of: LayerNode.standard(.textField))
        for name in ["text field", "field", "Text Field"] {
            #expect(names.contains(name), Comment(rawValue: name))
        }
        for name in ["search field", "email field", "password field"] {
            #expect(!names.contains(name), Comment(rawValue: name))
        }
    }
}
