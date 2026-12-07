import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite @MainActor struct VideoTests {
    @Test func aVideoIsReadFromWordsAndKeepsSixteenByNine() throws {
        let read = try #require(KindRoundTrip.read("video"))
        #expect(read.kind == .video)
        #expect(read.aspectRatio == CGFloat(16) / 9)
        let square = try #require(KindRoundTrip.read("clip [square]"))
        #expect(square.kind == .video && square.aspectRatio == 1)
        let free = try #require(KindRoundTrip.read("video [any aspect]"))
        #expect(free.aspectRatio == nil)
        #expect(LayerNode.standard(.image).aspectRatio == nil)
    }

    @Test func itIsWrittenAsAVideoPlayerAtItsAspect() throws {
        let code = KindRoundTrip.code(try KindRoundTrip.showcase(.video))
        #expect(code.first == "VideoPlayer(player: nil)")
        let root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)),
                                       children: [LayerNode.standard(.video)])
        var content = TreeContent()
        content.screens = [TreeScreen(name: "Watch", origin: .zero, scale: 1, deviceID: nil, root: root)]
        TreeRules.apply(to: &content, after: nil)
        let file = try #require(SwiftUICodeGenerator.files(for: content, settings: CodeSettings())
            .first { $0.source.contains("VideoPlayer") })
        #expect(file.source.hasPrefix("import AVKit\nimport SwiftUI\n"))
        #expect(file.source.contains(".aspectRatio(16 / 9"))
    }

    @Test func aScreenWithoutAVideoImportsOnlySwiftUI() {
        let root = LayerNode.container(layout: .stack(LayerNode.Stack(axis: .vertical, spacing: 12, alignment: .start)),
                                       children: [LayerNode.standard(.image)])
        #expect(SwiftUICodeGenerator.imports(in: root).isEmpty)
        var hidden = LayerNode.standard(.video)
        hidden.isHidden = true
        #expect(SwiftUICodeGenerator.imports(in: LayerNode.container(layout: root.layout, children: [hidden])).isEmpty)
        #expect(SwiftUICodeGenerator.imports(in: LayerNode.container(layout: root.layout, children: [.standard(.video)])) == ["AVKit"])
    }

    @Test func itGoesThroughA2UIAsABasicVideo() throws {
        let (_, components) = try KindRoundTrip.exported(try KindRoundTrip.showcase(.video))
        let video = try #require(components.first { $0["component"] as? String == "Video" })
        #expect((video["url"] as? String)?.isEmpty == true)
        for trusting in [true, false] {
            let lines = KindRoundTrip.foreign(#"{"id":"it","component":"Video","url":"https://example.com/a.mp4"}"#)
            let (imported, diagnostics) = try KindRoundTrip.imported(lines, trusting: trusting)
            #expect(imported.kind == .video)
            #expect(diagnostics.isEmpty, "\(diagnostics)")
        }
        let audio = KindRoundTrip.foreign(#"{"id":"it","component":"AudioPlayer","url":"https://example.com/a.mp3"}"#)
        let (sound, said) = try KindRoundTrip.imported(audio, trusting: false)
        #expect(sound.kind == .image)
        #expect(said.contains { $0.reason == .nearestKind })
    }

    @Test func siriAndTheLibraryAddOne() throws {
        let node = AddElementIntent.node(.video, text: nil, symbol: nil, colour: nil, look: "4:3", in: nil)
        #expect(node.kind == .video && node.aspectRatio == CGFloat(4) / 3)
        let dropped = try #require(AssetLibrary.element(forComponent: "video"))
        #expect(dropped.kind == .video && dropped.frame.size == CGSize(width: 333, height: 187))
    }
}
