import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite("Generation through the reconciler", .serialized)
@MainActor
struct GenerationThroughTheReconcilerTests {
    private func bench() -> (app: AppModel, feed: AsyncThrowingStream<ScreenGenerator.Update, any Error>.Continuation) {
        let app = AppModel(document: LayerDocument())
        let undo = UndoManager()
        undo.groupsByEvent = false
        app.store.undoManager = undo
        let (stream, feed) = AsyncThrowingStream<ScreenGenerator.Update, any Error>.makeStream()
        app.screenStream = { _ in stream }
        return (app, feed)
    }

    private static func written(_ text: String) -> ScreenGenerator.Update {
        .screen(Outline.parse(text, isComplete: true))
    }

    private func all(_ node: LayerNode) -> [LayerNode] { [node] + node.children.flatMap(all) }

    private func leaves(_ node: LayerNode) -> [LayerNode] {
        node.children.flatMap { $0.isContainer ? leaves($0) : [$0] }
    }

    private func feed(_ text: String, until count: Int, on screen: TreeScreen.ID, of app: AppModel,
                      _ feed: AsyncThrowingStream<ScreenGenerator.Update, any Error>.Continuation) async -> Bool {
        feed.yield(Self.written(text))
        return await eventually(within: .seconds(10)) { app.store.root(of: screen)?.leafCount == count }
    }

    #if DEBUG
    @Test func eachUpdateIsOneCommitLaidOutOffTheMainActor() async throws {
        let (app, feed) = bench()
        app.generateScreen(from: "a sign-in screen")
        let screen = try #require(app.generation?.screenID)
        let rootID = try #require(app.store.root(of: screen)?.id)
        let laidOut = LayoutEngine.timesLaidOut(rootID)

        let updates = ["title: Sign in\n", "title: Sign in\ntext field: Email\n", "title: Sign in\ntext field: Email\nbutton: Go\n"]
        for (index, text) in updates.enumerated() {
            #expect(await self.feed(text, until: index + 1, on: screen, of: app, feed))
        }

        #expect(GenerationWork.commits(on: screen) == 3)
        let ahead = GenerationWork.layoutsAhead(of: rootID)
        #expect(ahead.total == 3)
        #expect(ahead.onMainThread == 0)
        #expect(LayoutEngine.timesLaidOut(rootID) == laidOut + 3)
        feed.finish()
        await app.waitForGeneration()
    }
    #endif

    @Test func everyIDOutlivesTheUpdatesAfterIt() async throws {
        let (app, feed) = bench()
        app.generateScreen(from: "a settings screen")
        let screen = try #require(app.generation?.screenID)

        let lines = ["title: Settings\n", "text field: Name\n", "card:\n  text: Notifications\n  toggle [on]\n",
                     "row: text: Wi-Fi | toggle\n", "button: Save\n"]
        var text = ""
        var ids: [Set<UUID>] = []
        for line in lines {
            text += line
            let count = Outline.parse(text, isComplete: true).leafCount
            #expect(await self.feed(text, until: count, on: screen, of: app, feed))
            let root = try #require(app.store.root(of: screen))
            ids.append(Set(all(root).map(\.id)))
        }

        #expect(ids.count == 5)
        for k in ids.indices.dropLast() {
            #expect(ids[k].isSubset(of: ids[k + 1]), "update \(k + 1)'s ids should all be there after update \(k + 2)")
        }
        feed.finish()
        await app.waitForGeneration()
    }

    #if DEBUG
    @Test func anEditMadeWhileAnUpdateIsLaidOutIsKept() async throws {
        let (app, feed) = bench()
        app.generateScreen(from: "a settings screen")
        let screen = try #require(app.generation?.screenID)
        #expect(await self.feed("title: Settings\n", until: 1, on: screen, of: app, feed))
        let root = try #require(app.store.root(of: screen))
        let title = try #require(leaves(root).first)

        app.beforeGenerationCommit = { app.store.update(title.id) { $0.content.text = "Mine" } }
        let laidOut = LayoutEngine.timesLaidOut(root.id)
        #expect(await self.feed("title: Settings\nbutton: Save\n", until: 2, on: screen, of: app, feed))
        app.beforeGenerationCommit = nil

        let after = try #require(app.store.root(of: screen))
        #expect(leaves(after).map(\.kind) == [.title, .button])
        #expect(leaves(after).first?.id == title.id)
        #expect(leaves(after).first?.content.text == "Mine")
        #expect(leaves(after).last?.content.text == "Save")
        #expect(LayoutEngine.timesLaidOut(root.id) == laidOut + 3)
        feed.finish()
        await app.waitForGeneration()
    }
    #endif

    @Test func aGeneratedScreenIsAColumnOnItsDevice() async throws {
        let (app, feed) = bench()
        app.generateScreen(from: "a settings screen")
        let screen = try #require(app.generation?.screenID)
        #expect(await self.feed("title: Settings\n", until: 1, on: screen, of: app, feed))

        let root = try #require(app.store.root(of: screen))
        guard case .stack(let stack) = root.resolvedLayout else {
            Issue.record("the root should be a stack, not \(root.resolvedLayout)")
            return
        }
        #expect(stack.axis == .vertical)
        #expect(stack.spacing == 24)
        let title = try #require(app.store.screenLeaves(screen).first)
        #expect(title.kind == .title)
        #expect(app.store.ownFrame(title.id)?.minY == DeviceFrame.iPhone.safeTop + 20)
        feed.finish()
        await app.waitForGeneration()
    }

    @Test func aDesignsTokensReachTheGeneratedScreen() async throws {
        let app = AppModel(document: LayerDocument())
        app.store.updateCanvas { $0.tokens.rhythm = [4, 10, 20, 40] }
        app.screenStream = { request in
            AsyncThrowingStream { feed in
                var outline = OutlineStream(tokens: request.tokens)
                if let root = outline.take("title: Settings\nbutton: Save\n", isComplete: true) { feed.yield(.screen(root)) }
                feed.finish()
            }
        }
        app.generateScreen(from: "a settings screen")
        let screen = try #require(app.generation?.screenID)
        await app.waitForGeneration()

        let root = try #require(app.store.root(of: screen))
        #expect(root.leafCount == 2)
        guard case .stack(let stack) = root.resolvedLayout else {
            Issue.record("the root should be a stack, not \(root.resolvedLayout)")
            return
        }
        #expect(stack.spacing == 20)
    }

    @Test func aWriteWithoutAnEditIsAStepOfItsOwn() async throws {
        let app = AppModel(document: LayerDocument())
        let undo = UndoManager()
        undo.groupsByEvent = false
        app.store.undoManager = undo
        let screen = try #require(app.store.addScreen(TreeScreen(name: "Settings", origin: .zero, scale: 1, deviceID: nil,
                                                                 root: Outline.parse("", isComplete: true))))
        undo.removeAllActions()
        let writer = GenerationWriter(screenID: screen)

        #expect(await writer.write(Outline.parse("title: Settings\nbutton: Save", isComplete: true), to: app.store, in: nil))
        #expect(app.store.root(of: screen)?.leafCount == 2)
        undo.undo()
        #expect(app.store.root(of: screen)?.leafCount == 0)
        #expect(!undo.canUndo)

        app.store.deleteScreen(screen)
        #expect(await writer.write(Outline.parse("title: Settings", isComplete: true), to: app.store, in: nil) == false)
    }

    @Test func aReorderByADragWhileTheScreenIsWrittenIsKept() async throws {
        let (app, feed) = bench()
        let drags = CanvasDrags()
        app.drags = drags
        app.generateScreen(from: "a list")
        let screen = try #require(app.generation?.screenID)
        #expect(await self.feed("text: One\ntext: Two\ntext: Three\n", until: 3, on: screen, of: app, feed))
        let written = try #require(app.store.root(of: screen)).leafIDs
        try #require(written.count == 3)
        let (one, two, three) = (written[0], written[1], written[2])
        let section = try #require(app.store.parent(of: three))

        let ref = try #require(app.store.ref(of: three))
        let start = try #require(app.store.placed(three)).canvasShape.centre
        let top = try #require(app.store.placed(one)).canvasShape.rect
        let owner = CanvasDrags.Owner()
        for part in [0.5, 1.0] {
            drags.moveOnTarget(ref, by: CGSize(width: (top.midX - start.x) * part, height: (top.minY + 1 - start.y) * part),
                               startingAt: start, owner: owner, model: app)
        }
        #expect(drags.lift != nil, "a thing in a column is lifted")
        drags.dropOnTarget(ref, startingAt: start, owner: owner, model: app)
        #expect(app.store.children(of: section)?.map(\.id) == [three, one, two])

        #expect(await self.feed("text: One\ntext: Two\ntext: Three\ntext: Four\n", until: 4, on: screen, of: app, feed))
        #expect(Array(try #require(app.store.root(of: screen)).leafIDs.prefix(3)) == [three, one, two])

        app.store.asOwnStep { app.store.delete(nodes: [two]) }
        let lines = "text: One\ntext: Two\ntext: THREE\ntext: Four\n"
        #expect(await self.feed(lines + "text: Five\n", until: 4, on: screen, of: app, feed))
        #expect(await self.feed(lines + "text: Five\ntext: Six\n", until: 5, on: screen, of: app, feed))

        let root = try #require(app.store.root(of: screen))
        #expect(root.leafIDs.first == three)
        #expect(app.store.node(three)?.content.text == "Three", "the moved node keeps its words")
        #expect(Array(root.leafIDs.prefix(2)) == [three, one])
        feed.finish()
        await app.waitForGeneration()
    }

    @Test func anOpenerAloneWaitsForItsFirstLine() throws {
        var outline = OutlineStream(tokens: .standard)
        let firstTaken = outline.take("title: A\n", isComplete: false)
        let first = try #require(firstTaken)
        #expect(first.leafCount == 1)
        let opener = outline.take("title: A\ncard:\n", isComplete: false)
        #expect(opener == nil)
    }
}

private extension LayerNode {
    var leafIDs: [UUID] {
        children.flatMap { $0.isContainer ? $0.leafIDs : [$0.id] }
    }
}
