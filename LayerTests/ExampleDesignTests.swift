import Foundation
@testable import Layer
import Testing

@Suite("The example design")
@MainActor
struct ExampleDesignTests {
    private func example() throws -> DesignFile {
        try DesignFile(wrapper: FileWrapper(url: #require(ExampleDesign.bundled)))
    }

    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    @Test func itOpensWithEveryPictureAndAThumbnail() throws {
        let file = try example()
        #expect(file.content.title == ExampleDesign.name)
        #expect(file.content.unreadNames.isEmpty)
        #expect(file.preview != nil)
        #expect(Set(file.images.keys) == Set(file.content.imageIDs.map(\.uuidString)))
    }

    @Test func everyLinkLeadsSomewhereAndEveryScreenIsReached() throws {
        let content = try example().content
        let known = Set(content.screens.map(\.id))
        let start = try #require(content.startScreenID)
        var reached: Set<UUID> = [start]
        var waiting = [start]
        while let id = waiting.popLast() {
            let screen = try #require(content.screens.first { $0.id == id })
            let links = FlowGeometry.wiredItems(on: screen, components: content.components).compactMap(\.node.interaction)
            #expect(!links.isEmpty, "\(screen.name) is a dead end")
            for next in links.compactMap(\.screenID) {
                #expect(known.contains(next), "\(screen.name) links to a missing screen")
                if reached.insert(next).inserted { waiting.append(next) }
            }
        }
        #expect(reached == known)
    }

    @Test func everyButtonDoesSomething() throws {
        let content = try example().content
        for screen in content.screens {
            for item in FlowItem.all(in: screen.root, components: content.components) where item.node.kind == .button {
                #expect(item.node.interaction != nil, "\(item.node.content.text) on \(screen.name)")
            }
        }
    }

    @Test func aPressedBackButtonStillGoesBack() throws {
        let content = try example().content
        let dish = try #require(content.screens.first { $0.name == "Slow Miso Ramen" })
        let back = try #require(dish.root.children.first { $0.instance != nil })
        let point = CGPoint(x: back.frame.midX, y: back.frame.midY)
        var session = PreviewPlay.start(on: dish.id)
        session.pressed = PreviewPlay.LiveSlot(nodeID: back.id)
        let target = try #require(PreviewPlay.hit(point, on: dish, during: session, components: content.components))
        #expect(target.node.interaction == .dismiss())
    }

    @Test func itFitsInASharedPrototype() throws {
        let file = try example()
        let pictures = Dictionary(uniqueKeysWithValues: file.images.compactMap { key, data in UUID(uuidString: key).map { ($0, data) } })
        let bundle = try FlowPrototypeBundle.pack(from: file.content, pictures: pictures)
        #expect(bundle.images.count == file.images.count)
        #expect(try bundle.compressed().count < FlowPrototypeBundle.compressedLimit)
    }

    @Test func itIsAddedOnceAndStaysDeleted() throws {
        try withOwnSettings { settings in
            try withFolder { folder in
                try ExampleDesign.install(into: folder, settings: settings)
                let added = try #require(DesignLibrary.list(in: [folder]).designs.first)
                #expect(added.title == ExampleDesign.name)
                try FileManager.default.removeItem(at: added.url)
                try ExampleDesign.install(into: folder, settings: settings)
                #expect(DesignLibrary.list(in: [folder]).designs.isEmpty)
                try ExampleDesign.add(to: folder)
                #expect(DesignLibrary.list(in: [folder]).designs.count == 1)
            }
        }
    }

    @Test func aDesignAlreadyUsingItsNameIsLeftAlone() throws {
        try withOwnSettings { settings in
            try withFolder { folder in
                let url = folder.appendingPathComponent(ExampleDesign.name).appendingPathExtension("layer")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                var mine = DesignFile()
                mine.content.title = "Mine"
                try mine.wrapper().write(to: url, originalContentsURL: nil)
                try ExampleDesign.install(into: folder, settings: settings)
                #expect(try DesignFile.content(at: url).title == "Mine")
                #expect(settings.bool(forKey: ExampleDesign.installedKey))
            }
        }
    }

    @Test func aFailedCopyIsTriedAgain() throws {
        try withOwnSettings { settings in
            try withFolder { folder in
                #expect(throws: (any Error).self) {
                    try ExampleDesign.install(from: folder.appendingPathComponent("missing"), into: folder, settings: settings)
                }
                #expect(!settings.bool(forKey: ExampleDesign.installedKey))
                try ExampleDesign.install(into: folder, settings: settings)
                #expect(DesignLibrary.list(in: [folder]).designs.count == 1)
            }
        }
    }

    @Test func movingAnythingFreelyLeavesTheRestOfItsScreenWhereItWas() throws {
        let file = try example()
        for screen in file.content.screens {
            var ids: [UUID] = []
            func collect(_ node: LayerNode) {
                guard node.instance == nil else { return }
                for child in node.children where !child.isHidden {
                    ids.append(child.id)
                    collect(child)
                }
            }
            collect(screen.root)
            for id in ids {
                let store = AppModel(document: LayerDocument(file: file)).store
                func places() -> [UUID: CGRect] {
                    var places: [UUID: CGRect] = [:]
                    for id in ids { places[id] = store.placed(id)?.canvasShape.rect }
                    return places
                }
                let before = places()
                store.loosen(around: [id])
                let after = places()
                for (other, was) in before {
                    let now = try #require(after[other])
                    let edges = [was.minX - now.minX, was.minY - now.minY, was.maxX - now.maxX, was.maxY - now.maxY]
                    let isStill = edges.allSatisfy { abs($0) <= 1 }
                    #expect(isStill, "\(screen.name): freeing \(id) moved \(other) by \(edges)")
                }
            }
        }
    }
}
