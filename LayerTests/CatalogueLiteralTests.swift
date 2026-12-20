import Foundation
@_weakLinked import FoundationModels
@testable import Layer
import Testing

@Suite struct CatalogueLiteralTests {
    @Test func intentTextHasNoAppleTrademarks() throws {
        let banned = ["Siri", "iPhone", "iPad", "Apple"]
        let phrases = try IntentMetadata.userFacingText()
        #expect(!phrases.isEmpty)
        for (place, text) in phrases {
            for word in banned {
                #expect(!text.contains(word), "\(place) contains \(word): \(text)")
            }
        }
    }

    @Test func siriOffersTheKindsTheCatalogueGivesIt() throws {
        let siri = Catalogue.kinds(exposedTo: .siri)
        let cases = try IntentMetadata.enumCases("ElementKindChoice")
        #expect(Set(cases.map(\.identifier)) == Set(siri.map(\.rawValue)))
        for (identifier, title) in cases {
            let kind = try #require(ElementKind(rawValue: identifier), "\(identifier) isn't a kind")
            #expect(title == kind.spec.siriDisplayName, Comment(rawValue: identifier))
        }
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
        #expect(expected.count == 26)
        #expect(Set(named) == Set(expected))
    }

    @Test func buildScreenNamesTheKindsAScreenIsWrittenWith() throws {
        let named = IntentMetadata.listedNames(in: try IntentMetadata.intentDescription("BuildScreenIntent"), after: "Kinds: ")
        let expected = Catalogue.kinds(exposedTo: .siri)
            .filter(\.spec.belongsOnScreens)
            .compactMap(\.spec.writtenNames.first)
        #expect(expected.count == 25)
        #expect(Set(named) == Set(expected))
    }

    @Test func siriNamesEveryPropertyLookWord() throws {
        let texts = [
            try IntentMetadata.parameterDescription("AddElementIntent", "look"),
            try IntentMetadata.intentDescription("BuildScreenIntent"),
        ]
        for text in texts {
            #expect(Self.lookWordsMissing(from: text, kinds: Catalogue.kinds(exposedTo: .siri)).isEmpty, "\(text.prefix(40))…")
        }
    }

    @Test func onDeviceVoiceIsToldTheLookWordsOfItsKinds() throws {
        let schema = try HostedModelExecutor.jsonSchema(of: StyleElementTool.Arguments.generationSchema)
        let object = try #require(try JSONSerialization.jsonObject(with: schema) as? [String: Any])
        let properties = try #require(object["properties"] as? [String: Any])
        let look = try #require(properties["look"] as? [String: Any])
        let description = try #require(look["description"] as? String)
        let cut: [String] = []
        #expect(Self.lookWordsMissing(from: description, kinds: Catalogue.kinds(exposedTo: .onDeviceVoice)) == cut,
                "\(description)")
    }

    private static func lookWordsMissing(from text: String, kinds: [ElementKind]) -> [String] {
        func isOneToken(_ word: String) -> Bool { word.allSatisfy { $0.isLetter || $0.isNumber || $0 == "%" } }
        let words = Set(text.split { !isOneToken(String($0)) }.map { $0.lowercased() })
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

    @Test func theScreenPromptsAreToldTheKindsTheyList() {
        for room in [ScreenPrompt.Room.compact, .full] {
            let listed = ScreenPrompt.kindNames(room).compactMap(LookWords.kind(named:))
            #expect(Catalogue.kinds(exposedTo: room.audience) == listed, "\(room)")
        }
        #expect(ScreenPrompt.kindNames(.compact) == ["title", "body", "image", "button", "text field", "divider", "symbol", "text",
                                                     "toggle", "avatar", "checkbox", "radio", "progress"])
        #expect(ScreenPrompt.kindNames(.full).last == "video")
    }

    @MainActor @Test func voiceRefusesWithTheKindsItCanAdd() {
        #expect(VoiceToolbox.cantAdd("spaceship")
            == "I can't add “spaceship”. The kinds are title, body, image, button, text field, divider, symbol, text, toggle, avatar, checkbox, radio, progress, segmented control, slider, stepper, picker menu, list row, tab bar, search field, secure field, text area, date picker, chips and video."
            + " The blocks are image gallery, profile header, list section, stat row, empty state, bottom action bar, search header,"
            + " carousel, hero section and feature list.")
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
