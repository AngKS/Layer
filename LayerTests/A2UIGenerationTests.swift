import Foundation
@_weakLinked import FoundationModels
@testable import Layer
import Testing

@Suite("Screens written in A2UI")
struct A2UIGenerationTests {
    static let createSurface = #"{"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}"#

    static func update(_ components: String) -> String {
        #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":["# + components + "]}}"
    }

    static let signIn = [
        createSurface,
        update(###"{"id":"root","component":"Column","children":["title","email","go"]},{"id":"title","component":"Text","text":"## Sign in"}"###),
        update(#"{"id":"email","component":"TextField","label":"Email","value":""}"#),
        update(#"{"id":"go","component":"Button","child":"go_label","variant":"primary","action":{"event":{"name":"signIn"}}},{"id":"go_label","component":"Text","text":"Sign in"}"#),
    ]

    static let prettyLogin = """
        [
          {
            "version": "1.0",
            "createSurface": {
              "surfaceId": "screen",
              "catalogId": "urn:layer:a2ui:catalog:1"
            }
          },
          {
            "version": "1.0",
            "updateComponents": {
              "surfaceId": "screen",
              "components": [
                {
                  "id": "root",
                  "component": "Column",
                  "children": [
                    "title",
                    "email",
                    "password",
                    "go"
                  ]
                },
                {
                  "id": "title",
                  "component": "Text",
                  "text": "## Sign in"
                },
                {
                  "id": "email",
                  "component": "TextField",
                  "label": "Email",
                  "value": ""
                },
                {
                  "id": "password",
                  "component": "TextField",
                  "label": "Password",
                  "value": ""
                },
                {
                  "id": "go",
                  "component": "Button",
                  "child": "go_label",
                  "variant": "primary",
                  "action": {
                    "event": {
                      "name": "signIn"
                    }
                  }
                },
                {
                  "id": "go_label",
                  "component": "Text",
                  "text": "Sign in"
                }
              ]
            }
          }
        ]
        """

    @Test func aScreenGrowsMessageByMessage() throws {
        var stream = A2UIStream(tokens: .standard)
        var text = ""
        var roots: [LayerNode?] = []
        for line in Self.signIn {
            text += line + "\n"
            roots.append(stream.take(text, isComplete: false))
        }
        #expect(roots[0] == nil)
        #expect(roots.dropFirst().map { $0.map { leaves($0).map(\.kind) } } == [[.title], [.title, .textField], [.title, .textField, .button]])
        let last = try #require(roots.compactMap(\.self).last)
        #expect(leaves(last).map { $0.source?.key } == ["title", "email", "go"])
        let done = stream.take(text, isComplete: true)
        #expect(done == nil)
    }

    @Test func aHalfWrittenLastLineWaits() throws {
        let finished = Self.signIn[0] + "\n" + Self.signIn[1] + "\n"
        let half = finished + Self.signIn[2].prefix(40)
        var stream = A2UIStream(tokens: .standard)
        let first = stream.take(half, isComplete: false)
        #expect(first.map { leaves($0).map(\.kind) } == [.title])
        let more = stream.take(half + Self.signIn[2].dropFirst(40).prefix(10), isComplete: false)
        #expect(more == nil, "the line isn't finished yet")
        let next = stream.take(finished + Self.signIn[2] + "\n", isComplete: false)
        #expect(next.map { leaves($0).map(\.kind) } == [.title, .textField])
        let whole = stream.take(Self.signIn.joined(separator: "\n"), isComplete: true)
        #expect(whole.map { leaves($0).map(\.kind) } == [.title, .textField, .button])
        #expect(!stream.diagnostics.contains { $0.reason == .parseFailed })
    }

    @Test func aBrokenLineIsSkippedAndReported() throws {
        let lines = [Self.createSurface, #"{"version":"1.0","updateComponents":{"#, Self.signIn[1], Self.signIn[2]]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.title, .textField])
        let failed = stream.diagnostics.filter { $0.reason == .parseFailed }
        #expect(failed.count == 1)
        #expect(failed.first?.path == "line 2")
    }

    @Test func aPrettyPrintedAnswerStillMakesAScreenAtTheEnd() throws {
        let lines = Self.prettyLogin.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.contains { $0.trimmingCharacters(in: .whitespaces) == #""go""# }, "a bare string has a line of its own")
        var stream = A2UIStream(tokens: .standard)
        var text = ""
        for line in lines {
            text += line + "\n"
            let taken = stream.take(text, isComplete: false)
            #expect(taken == nil, "no line of it is a message: \(line)")
        }
        let taken = stream.take(Self.prettyLogin, isComplete: true)
        let root = try #require(taken)
        #expect(root.leafCount == 4)
        #expect(leaves(root).map(\.kind) == [.title, .textField, .textField, .button])
        #expect(!stream.diagnostics.contains { $0.reason == .parseFailed }, "\(stream.diagnostics)")
    }

    @Test(arguments: [#""go""#, "1", "null"])
    func aBareValueLineIsNotAMessage(_ line: String) throws {
        var alone = A2UIStream(tokens: .standard)
        let nothing = alone.take(line, isComplete: true)
        #expect(nothing == nil)
        #expect(alone.diagnostics.contains { $0.reason == .parseFailed })

        var among = A2UIStream(tokens: .standard)
        let taken = among.take([Self.signIn[0], Self.signIn[1], line, Self.signIn[2]].joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.title, .textField])
        #expect(among.diagnostics.filter { $0.reason == .parseFailed }.map(\.path) == ["line 3"])
    }

    @Test func fencesAroundTheLinesAreIgnored() throws {
        let fenced = "```json\n" + Self.signIn.joined(separator: "\n") + "\n```\n"
        var stream = A2UIStream(tokens: .standard)
        let soFar = stream.take("```json\n" + Self.signIn[0] + "\n" + Self.signIn[1] + "\n", isComplete: false)
        #expect(soFar.map { leaves($0).map(\.kind) } == [.title])
        let taken = stream.take(fenced, isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.title, .textField, .button])
        #expect(!stream.diagnostics.contains { $0.reason == .parseFailed }, "\(stream.diagnostics)")

        let spaced = ("```json\n" + Self.signIn.joined(separator: "\n\n") + "\n```\n").replacingOccurrences(of: "\n", with: "\r\n")
        var other = A2UIStream(tokens: .standard)
        let spacedTaken = other.take(spaced, isComplete: true)
        #expect(spacedTaken.map { leaves($0).map(\.kind) } == [.title, .textField, .button])
        #expect(!other.diagnostics.contains { $0.reason == .parseFailed }, "\(other.diagnostics)")
    }

    @Test func aGeneratedScreenHasOnePrimaryAction() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["pay","later"]},"# +
                        #"{"id":"pay","component":"Button","child":"pay_label","variant":"primary","action":{"event":{"name":"pay"}}},"# +
                        #"{"id":"pay_label","component":"Text","text":"Pay now"},"# +
                        #"{"id":"later","component":"Button","child":"later_label","variant":"primary","action":{"event":{"name":"later"}}},"# +
                        #"{"id":"later_label","component":"Text","text":"Pay later"}"#),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.content.buttonLook) == [.filled, .bordered])
    }

    @Test func aGeneratedScreensLayerLookIsIgnoredWhenStreamed() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["big"]},"# +
                        #"{"id":"big","component":"Text","text":"Hi","@metadata":{"extensions":{"layer":{"style":{"fontSize":60}}}}}"#),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        let text = try #require(leaves(root).first)
        #expect(text.content.text == "Hi")
        #expect(text.style.fontSize == nil)
    }

    @Test func actionsInAGeneratedScreenAreNeverRun() throws {
        let call = #"{"version":"1.0","callRendererFunction":{"functionCallId":"call_1","surfaceId":"screen","# +
            #""callFunction":{"@call":"openUrl","args":{"url":"https://example.com"},"catalogId":"urn:layer:a2ui:catalog:1"}}}"#
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take((Self.signIn + [call]).joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(root.leafCount == 3)
        #expect(stream.diagnostics.filter { $0.reason == .functionNotRun }.map(\.path) == ["callRendererFunction"])
        #expect(stream.diagnostics.filter { $0.reason == .actionNotRun }.map(\.componentID) == ["go"])
    }

    @Test func anIconNamedOutsideA2UIsSetIsTheSymbolItNames() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["sf","material","own","known"]}"#),
            Self.update(#"{"id":"sf","component":"Icon","name":"chevron.right"}"#),
            Self.update(#"{"id":"material","component":"Icon","name":"arrow_back"}"#),
            Self.update(#"{"id":"own","component":"Icon","name":"cloud-sun"}"#),
            Self.update(#"{"id":"known","component":"Icon","name":"search"}"#),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.symbol, .symbol, .symbol, .symbol])
        #expect(leaves(root).map(\.content.symbol) == ["chevron.right", "arrow.left", "cloud-sun", "magnifyingglass"])
        #expect(stream.diagnostics.isEmpty, "\(stream.diagnostics)")
    }

    @Test func anIconInAFileNamedOutsideA2UIsSetIsStillSaid() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["sf"]}"#),
            Self.update(#"{"id":"sf","component":"Icon","name":"chevron.right"}"#),
        ]
        let imported = A2UIImporter.importJSON(Data(lines.joined(separator: "\n").utf8))
        #expect(imported.diagnostics.contains { $0.reason == .invalidComponent && $0.componentID == "sf" }, "\(imported.diagnostics)")
    }

    @Test func aRawControlCharacterInAStringIsReadAsWritten() throws {
        let lines = [
            Self.createSurface,
            Self.update("{\"id\":\"root\",\"component\":\"Column\",\"children\":[\"hours\"]}"),
            Self.update("{\"id\":\"hours\",\"component\":\"Text\",\"text\":\"Quiet hours\t22:00\u{1}\"}"),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.content.text) == ["Quiet hours\t22:00\u{1}"])
        #expect(stream.diagnostics.isEmpty, "\(stream.diagnostics)")
        #expect(stream.mends == [A2UIStream.Mend(line: 3, kind: .controlCharacters)])
    }

    @Test func aComponentWrittenAgainDifferentlyIsSaid() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["row","go"]}"#),
            Self.update(#"{"id":"row","component":"Row","children":["label"]}"#),
            Self.update(#"{"id":"label","component":"Text","text":"Don't have an account?"}"#),
            Self.update(#"{"id":"go","component":"Button","child":"label","variant":"primary","action":{"event":{"name":"signUp"}}}"#),
            Self.update(#"{"id":"label","component":"Text","text":"Create account"}"#),
            Self.update(#"{"id":"row","component":"Row","children":["label"]}"#),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        #expect(taken != nil)
        let again = stream.diagnostics.filter { $0.reason == .duplicateID }
        #expect(again.map(\.componentID) == ["label"])
        #expect(again.map(\.path) == ["line 6"])
    }

    @Test(arguments: [
        #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"t","component":"Text""text":"Hi"}]}}"#,
        #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"t","component":"Text","text" "Hi"}]}}"#,
        "{\"version\":\"1.0\",\"updateComponents\":{\"surfaceId\":\"screen\",\"components\":[{\"id\":\"t\",\"component\":\"Text\",\u{1}\"text\":\"Hi\"}]}}",
        "{\"version\":\"1.0\",\"updateComponents\":{\"surfaceId\":\"screen\",\"components\":[{\"id\":\"t\",\"component\":\"Text\",\"text\":\"Hi\\\t\"}]}}",
        twoPairsTooMany,
        aPairTooManyMidLine,
    ])
    func anyOtherSlipInALineIsSkippedAndSaidOnce(_ broken: String) throws {
        let (taken, stream) = Self.reading(broken)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.title])
        #expect(stream.diagnostics.filter { $0.reason == .parseFailed }.map(\.path) == ["line 3"])
    }

    private static func reading(_ broken: String) -> (LayerNode?, A2UIStream) {
        let lines = [
            createSurface,
            update(###"{"id":"root","component":"Column","children":["title","t"]},{"id":"title","component":"Text","text":"## Hi"}"###),
            broken,
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        return (taken, stream)
    }

    static let lastThings: [[String]] = [
        [#"{"id":"skip_value","component":"Text","text":"30 seconds"}"#],
        [#"{"id":"profile_icon","component":"LayerSymbol","name":"chevron.right"}"#],
        [#"{"id":"wifi_toggle","component":"LayerToggle","label":"Download over Wi-Fi","value":true}"#],
        [#"{"id":"skip_row","component":"Row","justify":"spaceBetween","align":"center","children":["skip_label","skip_val"]},"#
            + #"{"id":"skip_label","component":"Text","text":"Skip interval"},{"id":"skip_val","component":"Text","text":"30 seconds"}"#],
        [#"{"id":"size_value","component":"Text","text":"11\" display"}"#],
        [#"{"id":"stats","component":"Row","children":["a","b"]}"#,
         #"{"id":"a","component":"Text","text":"5 km"}"#,
         #"{"id":"b","component":"Text","text":"28 min"}"#],
    ]

    static func slipped(_ components: String) -> String {
        #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":["# + components + "]}]}}"
    }

    static let twoPairsTooMany = #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"t","component":"Text","text":"Hi"}]}]}]}}"#

    static let aPairTooManyMidLine = #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"t","component":"Text","text":"Hi"}]},{"id":"t_row","component":"Row","children":["t"]}]}}"#

    private static func answer(_ thing: [String], _ write: (String) -> String) throws -> [String] {
        let id = try id(of: thing[0])
        return [createSurface, update(#"{"id":"root","component":"Column","children":[""# + id + #""]}"#), write(thing[0])]
            + thing.dropFirst().map(update)
    }

    private static func id(of components: String) throws -> String {
        let all = try #require(try JSONSerialization.jsonObject(with: Data(("[" + components + "]").utf8)) as? [[String: Any]])
        return try #require(all.first?["id"] as? String)
    }

    @Test(arguments: lastThings)
    func aClosingPairTooManyAfterAContainersLastChildIsMended(_ thing: [String]) throws {
        let slipped = try Self.answer(thing, Self.slipped)
        var mended = A2UIStream(tokens: .standard)
        let taken = mended.take(slipped.joined(separator: "\n"), isComplete: true)
        var right = A2UIStream(tokens: .standard)
        let expected = right.take(try Self.answer(thing, Self.update).joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        let rightRoot = try #require(expected)
        let id = try Self.id(of: thing[0])
        #expect(nodes(root).contains { $0.source?.key == id })
        #expect(withoutIDs(root) == withoutIDs(rightRoot))
        #expect(mended.diagnostics.isEmpty, "\(mended.diagnostics)")
        #expect(mended.mends == [A2UIStream.Mend(line: 3, kind: .closingPairTooMany)])

        var again = A2UIStream(tokens: .standard)
        _ = again.take((slipped + [Self.update(thing[0])]).joined(separator: "\n"), isComplete: true)
        #expect(again.diagnostics.isEmpty, "\(again.diagnostics)")
    }

    @Test func theClosingPairMendChangesNoText() throws {
        for thing in Self.lastThings {
            let line = Self.slipped(thing[0])
            let mended = try #require(A2UIStream.withoutAClosingPairTooMany(in: line), "\(line)")
            #expect(mended == Self.update(thing[0]))
            #expect(strings(in: mended) == strings(in: line))
            #expect(!strings(in: line).isEmpty)
        }

        for unended in [
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"t","component":"Text","text":"a]}]}}"#,
            #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"t","component":"Text","text":"a\"}]}]}}"#,
        ] {
            #expect(A2UIStream.withoutAClosingPairTooMany(in: unended) == nil, "\(unended)")
            let (_, stream) = Self.reading(unended)
            #expect(stream.diagnostics.filter { $0.reason == .parseFailed }.map(\.path) == ["line 3"])
            #expect(stream.mends.isEmpty)
        }
    }

    @Test func onlyOneClosingPairTooManyIsMended() throws {
        let (taken, stream) = Self.reading(Self.twoPairsTooMany)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.title])
        #expect(stream.diagnostics.filter { $0.reason == .parseFailed }.map(\.path) == ["line 3"])
        #expect(stream.mends.isEmpty)
    }

    @Test func aClosingPairTooManyElsewhereIsNotMended() throws {
        #expect(Self.aPairTooManyMidLine.hasSuffix("]}]}}"))
        let (taken, stream) = Self.reading(Self.aPairTooManyMidLine)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.title])
        #expect(stream.diagnostics.filter { $0.reason == .parseFailed }.map(\.path) == ["line 3"])
        #expect(stream.mends.isEmpty)
    }

    @Test(arguments: [
        #"{"version":"1.0","deleteSurface":{"surfaceId":"screen","x":[1]}]}}"#,
        #"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[]}]}}"#,
        #"{"version":"1.0","updateComponents":{"components":[{"id":"t","component":"Text","text":"Hi"}]}]}}"#,
        #"{"version":"1.0","updateComponents":{"surfaceId":1,"components":[{"id":"t","component":"Text","text":"Hi"}]}]}}"#,
        #"{"version":"1.0","components":{"id":"sub_label","component":"Text","text":"Subscription"}]}}"#,
        #"{"version":"1.0","updateComponents":{"text":"21°","id":"f3_temp","component":"Text","text":"16°"}]}}"#,
    ])
    func aMendIsOnlyForAComponentsLine(_ broken: String) throws {
        let (taken, stream) = Self.reading(broken)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.title])
        #expect(stream.diagnostics.filter { $0.reason == .parseFailed }.map(\.path) == ["line 3"])
        #expect(stream.mends.isEmpty)
    }

    @Test func aLineThatReadsIsNeverMended() throws {
        let thing = try #require(Self.lastThings.last)
        let lines = try Self.answer(thing, Self.update)
        #expect(lines[2].hasSuffix("]}]}}"))
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map { $0.source?.key } == ["a", "b"])
        #expect(stream.diagnostics.isEmpty, "\(stream.diagnostics)")
        #expect(stream.mends.isEmpty)
    }

    @Test func aMendedLineStreamsWhenItEnds() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["skip_label","skip_value","speed_label"]}"#),
            Self.update(#"{"id":"skip_label","component":"Text","text":"Skip forward"}"#),
            Self.slipped(#"{"id":"skip_value","component":"Text","text":"30 seconds"}"#),
            Self.update(#"{"id":"speed_label","component":"Text","text":"Playback speed"}"#),
        ]
        let before = lines[0...2].joined(separator: "\n") + "\n"
        var stream = A2UIStream(tokens: .standard)
        let first = stream.take(before, isComplete: false)
        #expect(first.map { leaves($0).map(\.source?.key) } == ["skip_label"])
        let half = stream.take(before + lines[3].dropLast(6), isComplete: false)
        #expect(half == nil)
        let waiting = stream.take(before + lines[3], isComplete: false)
        #expect(waiting == nil)
        let mended = stream.take(before + lines[3] + "\n", isComplete: false)
        #expect(mended.map { leaves($0).map(\.source?.key) } == ["skip_label", "skip_value"])
        let after = stream.take(lines.joined(separator: "\n") + "\n", isComplete: false)
        #expect(after.map { leaves($0).map(\.source?.key) } == ["skip_label", "skip_value", "speed_label"])
        let done = stream.take(lines.joined(separator: "\n") + "\n", isComplete: true)
        #expect(done == nil)
        #expect(stream.diagnostics.isEmpty, "\(stream.diagnostics)")
        #expect(stream.mends == [A2UIStream.Mend(line: 4, kind: .closingPairTooMany)])
    }

    @Test func aControlCharacterAndAClosingPairTooManyAreBothMended() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["hours"]}"#),
            Self.slipped("{\"id\":\"hours\",\"component\":\"Text\",\"text\":\"Quiet hours\t22:00\"}"),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.content.text) == ["Quiet hours\t22:00"])
        #expect(stream.diagnostics.isEmpty, "\(stream.diagnostics)")
        #expect(stream.mends == [A2UIStream.Mend(line: 3, kind: .controlCharacters), A2UIStream.Mend(line: 3, kind: .closingPairTooMany)])
    }

    @Test func aMendedComponentWrittenAgainDifferentlyIsSaid() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["skip_value"]}"#),
            Self.slipped(#"{"id":"skip_value","component":"Text","text":"30 seconds"}"#),
            Self.update(#"{"id":"skip_value","component":"Text","text":"45 seconds"}"#),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.content.text) == ["45 seconds"])
        let again = stream.diagnostics.filter { $0.reason == .duplicateID }
        #expect(again.map(\.componentID) == ["skip_value"])
        #expect(again.map(\.path) == ["line 4"])
    }

    @Test func anIconOnAMendedLineIsReadAsMeant() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["settings_icon"]}"#),
            Self.slipped(#"{"id":"settings_icon","component":"Icon","name":"gearshape"}"#),
        ]
        var stream = A2UIStream(tokens: .standard)
        let taken = stream.take(lines.joined(separator: "\n"), isComplete: true)
        let root = try #require(taken)
        #expect(leaves(root).map(\.kind) == [.symbol])
        #expect(leaves(root).map(\.content.symbol) == ["gearshape"])
        #expect(stream.diagnostics.isEmpty, "\(stream.diagnostics)")
        #expect(stream.mends == [A2UIStream.Mend(line: 3, kind: .closingPairTooMany)])
    }

    @Test func aClosingPairTooManyInAFileIsStillSaid() throws {
        let lines = [
            Self.createSurface,
            Self.update(#"{"id":"root","component":"Column","children":["skip_value"]}"#),
            Self.slipped(#"{"id":"skip_value","component":"Text","text":"30 seconds"}"#),
        ]
        let imported = A2UIImporter.importJSON(Data(lines.joined(separator: "\n").utf8))
        #expect(imported.diagnostics.filter { $0.reason == .parseFailed }.map(\.path) == ["line 3"], "\(imported.diagnostics)")
    }

    @Test func hostedModelsAndTheDeviceWriteTheOutline() {
        #expect(ScreenGenerator.hostedFormat == .outline)
        #expect(ScreenGenerator.format(for: .appleIntelligence) == .outline)
        let hosted = ModelChoice.hosted(.openAI, model: "m")
        #expect(ScreenGenerator.format(for: hosted) == .outline)
        #expect(ScreenGenerator.instructions(for: "a profile", using: .appleIntelligence) == ScreenPrompt.instructions(.compact, for: "a profile"))
        #expect(ScreenGenerator.instructions(for: "a profile", using: hosted)
            == ScreenPrompt.instructions(HostedLanguageModel.isSupported ? .full : .compact, for: "a profile"))
    }

    @Test func everyA2UIExampleImportsCleanlyAndMatchesItsOutline() throws {
        #expect(A2UIPrompt.library.map(\.name) == ScreenPrompt.library.map(\.name))
        for example in A2UIPrompt.library {
            let imported = A2UIImporter.importJSON(Data(example.lines.utf8), tokens: .standard, trustsLayerLook: false)
            #expect(imported.screens.count == 1, "\(example.name)")
            #expect(imported.diagnostics.allSatisfy { $0.reason == .actionNotRun }, "\(example.name): \(imported.diagnostics)")
            let root = try #require(imported.screens.first?.root, "\(example.name)")
            #expect(Outline.withOnePrimaryAction(root) == root, "\(example.name) should already have one primary action")
            #expect(example.lines.split(separator: "\n").allSatisfy { $0.hasPrefix(#"{"version":"1.0","#) }, "\(example.name)")
            guard example.name != "settings" else {
                #expect(nodes(root).contains { $0.block?.id == Catalogue.listSection.id }, "its list rows are a list section")
                continue
            }

            let outline = try #require(ScreenPrompt.library.first { $0.name == example.name })
            let expected = leaves(Outline.parse(outline.lines, isComplete: true)).map { Self.read($0.kind) }
            #expect(leaves(root).map { Self.read($0.kind) } == expected, "\(example.name)")
        }
    }

    @Test func theA2UIPromptNamesLayersCatalogue() {
        let prompt = A2UIPrompt.instructions(for: "a profile")
        for needed in ["urn:layer:a2ui:catalog:1", #""version":"1.0""#, "createSurface", "updateComponents", "LayerGrid", "LayerToggle",
                       #""surfaceId":"\#(A2UIPrompt.surfaceID)""#] {
            #expect(prompt.contains(needed), "\(needed)")
        }
        #expect(prompt.split(separator: "\n").contains { $0.contains("LayerGrid") && $0.contains("columns") && $0.contains("required") })
        #expect(!prompt.contains("columnSpacing"))
        #expect(!prompt.contains("rowSpacing"))
        let chosen = ScreenPrompt.examples(for: "a profile", count: 2).map(\.name)
        #expect(chosen.contains("profile"))
        for example in A2UIPrompt.library {
            #expect(prompt.contains(example.lines) == chosen.contains(example.name), "\(example.name)")
        }
    }

    @Test func theA2UIPromptAsksForOneComponentAMessage() throws {
        let prompt = A2UIPrompt.instructions(for: "a profile")
        #expect(prompt.contains("an updateComponents message holding one component"))
        #expect(prompt.contains(#"{"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"…","component":"…",…}]}}"#))
        for example in A2UIPrompt.library {
            for line in example.lines.split(separator: "\n").dropFirst() {
                let message = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any], "\(example.name)")
                let components = (message["updateComponents"] as? [String: Any])?["components"] as? [Any]
                #expect(components?.count == 1, "\(example.name): \(line)")
            }
        }
    }

    @Test func theA2UIPromptOffersOneWayToWriteAnIcon() {
        let prompt = A2UIPrompt.instructions(for: "a profile")
        #expect(!prompt.contains("- Icon:"))
        #expect(!prompt.contains("A2UI's icon names"))
        #expect(prompt.contains("- LayerSymbol: name, an SF Symbol name, such as bell, gearshape or chevron.right. Every icon is one."))
        #expect(A2UIPrompt.library.allSatisfy { !$0.lines.contains(#""component":"Icon""#) })
    }

    @Test func theA2UIPromptAsksForIdsInWordsThatAreEachComponentsOwn() throws {
        let prompt = A2UIPrompt.instructions(for: "a profile")
        #expect(prompt.contains("An id says what its component is, in words joined by underscores, such as total_label or pace_value, and no two components share one."))
        for example in A2UIPrompt.library {
            var ids: [String] = []
            for line in example.lines.split(separator: "\n").dropFirst() {
                let message = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
                let components = (message["updateComponents"] as? [String: Any])?["components"] as? [[String: Any]] ?? []
                ids += components.compactMap { $0["id"] as? String }
            }
            #expect(Set(ids).count == ids.count, "\(example.name): \(ids)")
            #expect(ids.allSatisfy { $0.wholeMatch(of: /[a-z]+(_[a-z]+)*/) != nil }, "\(example.name): \(ids)")
        }
    }

    @Test func theA2UIPromptCountsOnlyWhatShows() {
        let prompt = A2UIPrompt.instructions(for: "a profile")
        #expect(prompt.contains("- Show 5 to 14 things, such as Text, Image, Button and TextField; the Columns, Rows and Cards that hold them don't count. Fewer, better things beat a crowded screen."))
        #expect(!prompt.contains("Use 5 to 14 components"))
    }

    @Test func theA2UIPromptSaysALineClosesOnlyItsOwnComponent() {
        let prompt = A2UIPrompt.instructions(for: "a profile")
        #expect(prompt.contains("A line closes its own component and the message, nothing more: it never adds ]} to close the Column or Row it is in, even for the last thing that Column or Row holds."))
    }

    @Test func theA2UIPromptSaysAControlAlwaysHasItsLabel() {
        let prompt = A2UIPrompt.instructions(for: "a profile")
        #expect(prompt.contains("- CheckBox, LayerToggle and LayerRadio: label, always, even beside a Text that says the same, and value true or false."))
    }

    @Test @MainActor func aGenerationSaysWhatItLeftOut() async throws {
        let app = AppModel(document: LayerDocument())
        let (stream, feed) = AsyncThrowingStream<ScreenGenerator.Update, any Error>.makeStream()
        app.screenStream = { _ in stream }
        app.generateScreen(from: "a sign-in screen")
        feed.yield(.screen(Outline.parse("title: Sign in\nbutton: Go\n", isComplete: true)))
        feed.yield(.leftOut([A2UIDiagnostic(reason: .functionNotRun, path: "callRendererFunction", message: "Layer never runs functions.")]))
        feed.finish()
        await app.waitForGeneration()
        #expect(app.generation?.phase == .finished)
        #expect(app.generation?.elementCount == 2)
        #expect(app.generation?.leftOut == 1)
        let generation = try #require(app.generation)
        #expect(GenerationStatus.finishedText(generation) == "Finished. 1 part couldn't be brought in.")
        var two = generation
        two.leftOut = 2
        #expect(GenerationStatus.finishedText(two) == "Finished. 2 parts couldn't be brought in.")
        two.leftOut = 0
        #expect(GenerationStatus.finishedText(two) == "Wrote 2 elements")
    }

    private static func read(_ kind: ElementKind) -> ElementKind {
        kind == .body ? .text : kind
    }
}

private func leaves(_ node: LayerNode) -> [LayerNode] {
    node.children.flatMap { $0.isContainer ? leaves($0) : [$0] }
}

private func nodes(_ node: LayerNode) -> [LayerNode] {
    [node] + node.children.flatMap(nodes)
}

private func withoutIDs(_ node: LayerNode) -> LayerNode {
    var node = node
    node.id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
    node.children = node.children.map(withoutIDs)
    return node
}

private func strings(in line: String) -> [String] {
    var strings: [String] = []
    var current: String?
    var afterBackslash = false
    for character in line {
        guard var string = current else {
            if character == "\"" { current = "" }
            continue
        }
        if afterBackslash {
            afterBackslash = false
        } else if character == "\\" {
            afterBackslash = true
        } else if character == "\"" {
            strings.append(string)
            current = nil
            continue
        }
        string.append(character)
        current = string
    }
    return strings + (current.map { [$0] } ?? [])
}

extension HostedModelTests {
    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func aHostedModelCanStillWriteTheOutline() async throws {
        StubProvider.answer(with: .init(body: SSE.openAI(text: ["title: Hi\n", "button: Go\n"])))
        let request = ScreenGenerator.Request(description: "a tiny screen", choice: .hosted(.openAI, model: "m"))
        var counts: [Int] = []
        for try await update in ScreenGenerator.stream(request, format: .outline) {
            if case .screen(let root) = update { counts.append(root.leafCount) }
        }
        #expect(counts.last == 2)
        let system = (StubProvider.lastBody["messages"] as? [[String: Any]])?.first?["content"] as? String
        #expect(system == ScreenPrompt.instructions(.full, for: "a tiny screen"))
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func anA2UIScreenIsAskedForAtItsOwnTemperature() async throws {
        let choice = ModelChoice.hosted(.lmStudio, model: "m")
        StubProvider.answer(with: .init(body: SSE.openAI(text: A2UIGenerationTests.signIn.map { $0 + "\n" })))
        for try await _ in ScreenGenerator.stream(ScreenGenerator.Request(description: "a sign-in screen", choice: choice), format: .a2ui) {}
        #expect(StubProvider.lastBody["temperature"] as? Double == A2UIPrompt.temperature)

        StubProvider.answer(with: .init(body: SSE.openAI(text: ["title: Hi\n", "button: Go\n"])))
        for try await _ in ScreenGenerator.stream(ScreenGenerator.Request(description: "a tiny screen", choice: choice), format: .outline) {}
        #expect(StubProvider.lastBody["temperature"] == nil)
    }

    @Test(.enabled(if: HostedLanguageModel.isSupported, "Foundation Models runs models of the app's own from iPadOS 27.2"))
    func whatAHostedScreenLeftOutIsSaidOnceAfterItsLastScreen() async throws {
        let call = #"{"version":"1.0","callRendererFunction":{"functionCallId":"call_1","surfaceId":"screen","# +
            #""callFunction":{"@call":"openUrl","args":{"url":"https://example.com"},"catalogId":"urn:layer:a2ui:catalog:1"}}}"#
        StubProvider.answer(with: .init(body: SSE.openAI(text: (A2UIGenerationTests.signIn + [call]).map { $0 + "\n" })))
        var updates: [ScreenGenerator.Update] = []
        for try await update in ScreenGenerator.stream(
            ScreenGenerator.Request(description: "a sign-in screen", choice: .hosted(.openAI, model: "m")),
            format: .a2ui
        ) {
            updates.append(update)
        }
        let leftOut = updates.compactMap { if case .leftOut(let diagnostics) = $0 { diagnostics } else { nil } }
        #expect(leftOut.count == 1)
        #expect(leftOut.first?.map(\.reason) == [.functionNotRun])
        if case .leftOut = updates.last {} else { Issue.record("what was left out comes after the last screen: \(updates)") }
        let counts = updates.compactMap { if case .screen(let root) = $0 { root.leafCount } else { nil } }
        #expect(counts.last == 3)

        StubProvider.answer(with: .init(body: SSE.openAI(text: A2UIGenerationTests.signIn.map { $0 + "\n" })))
        var whole: [ScreenGenerator.Update] = []
        for try await update in ScreenGenerator.stream(
            ScreenGenerator.Request(description: "a sign-in screen", choice: .hosted(.openAI, model: "m")),
            format: .a2ui
        ) {
            whole.append(update)
        }
        #expect(!whole.contains { if case .leftOut = $0 { true } else { false } }, "\(whole)")
        #expect(whole.compactMap { if case .screen(let root) = $0 { root.leafCount } else { nil } }.last == 3)
    }
}
