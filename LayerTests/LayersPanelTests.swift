@testable import Layer
import SwiftUI
import Testing
import UIKit

extension HostedWindowSuites {
    @MainActor
    @Suite("The layers panel during a drag", .serialized)
    struct LayersPanelWorkTests {
        private func board() -> (model: AppModel, lines: [NodeRef]) {
            let model = AppModel(document: LayerDocument())
            let screen = model.store.addEmptyScreen(.iPhone, at: Placement(origin: CGPoint(x: 100, y: 100), scale: 1))
            let lines = (0..<20).map { index in
                LayerNode.leaf(.text, frame: CGRect(x: 20, y: 60 + CGFloat(index) * 19, width: 200, height: 16), text: "Line \(index)", tint: Theme.accent)
            }
            let store = model.store
            store.asOneStep {
                for line in lines { store.add(line, to: .screen(screen)) }
            }
            for index in 0..<8 {
                var drawing = LayerNode.standard(.drawing)
                drawing.frame = CGRect(x: 700, y: 100 + CGFloat(index) * 60, width: 100, height: 40)
                store.addCanvasNode(drawing, scale: 1)
            }
            return (model, lines.map { NodeRef(host: .screen(screen), node: $0.id) })
        }

        private func ids(of model: AppModel) -> [UUID] {
            func walk(_ node: LayerNode) -> [UUID] { [node.id] + node.children.flatMap(walk) }
            let tree = model.store.tree
            return tree.screens.flatMap { [$0.id] + walk($0.root) } + tree.canvas.flatMap(walk)
        }

        private func rows(in model: AppModel) -> Int {
            ids(of: model).reduce(0) { $0 + LayersPanelWork.rows(of: $1) }
        }

        private func codes(in model: AppModel) -> Int {
            model.store.tree.screens.reduce(0) { $0 + LayersPanelWork.codes(for: $1.id) }
        }

        private func poll(_ view: UIView, until condition: () -> Bool) async throws -> Bool {
            for _ in 0..<60 {
                if condition() { return true }
                try await settle(view, for: .milliseconds(50))
            }
            return condition()
        }

        private func settle(_ view: UIView, for duration: Duration = .milliseconds(100)) async throws {
            try await Task.sleep(for: duration)
            view.layoutIfNeeded()
        }

        private func drag(_ ref: NodeRef, in model: AppModel, view: UIView) async throws {
            for step in 1...60 {
                model.store.update(ref.node) { $0.frame.origin.x = 20 + CGFloat(step) }
                view.layoutIfNeeded()
                try await Task.sleep(for: .milliseconds(4))
            }
            view.layoutIfNeeded()
        }

        private func waitForRowsToSettle(nudging ref: NodeRef, in model: AppModel, view: UIView) async throws -> Bool {
            for step in 0..<40 {
                let before = rows(in: model)
                model.store.update(ref.node) { $0.frame.origin.y += step.isMultiple(of: 2) ? 1 : -1 }
                try await Task.sleep(for: .milliseconds(50))
                if rows(in: model) == before { return true }
            }
            return false
        }

        @Test func aDragOrAHoverBuildsOnlyTheRowsThatChangeAndCodeOnceItSettles() async throws {
            let (model, lines) = board()
            let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 900))
            let host = UIHostingController(rootView: LayersPanel(isSheet: true).environment(model))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            for _ in 0..<20 where rows(in: model) == 0 { try await settle(host.view) }
            #expect(rows(in: model) >= 30, "the panel shows a row for each layer, and each screen and the canvas")

            var rowsInADrag = Int.max
            for _ in 0..<3 where rowsInADrag > 0 {
                _ = try await waitForRowsToSettle(nudging: lines[15], in: model, view: host.view)
                let built = rows(in: model)
                try await drag(lines[5], in: model, view: host.view)
                try await settle(host.view)
                rowsInADrag = rows(in: model) - built
            }
            var rowsInTenHovers = Int.max
            for _ in 0..<3 where rowsInTenHovers > 20 {
                model.hovered = nil
                _ = try await waitForRowsToSettle(nudging: lines[15], in: model, view: host.view)
                let built = rows(in: model)
                for line in lines.prefix(10) {
                    model.hovered = .element(line)
                    host.view.layoutIfNeeded()
                    try await Task.sleep(for: .milliseconds(4))
                }
                try await settle(host.view)
                rowsInTenHovers = rows(in: model) - built
            }

            model.panelTab = .code
            let shown = try await poll(host.view) { codes(in: model) >= 1 }
            #expect(shown, "the code shows as the tab opens")
            let made = codes(in: model)
            try await drag(lines[6], in: model, view: host.view)
            let codeInADrag = codes(in: model) - made
            _ = try await poll(host.view) { codes(in: model) - made >= 1 }
            try await settle(host.view, for: .milliseconds(300))
            let codeAfterIt = codes(in: model) - made

            #expect(rowsInADrag == 0, "rows built during a 60-frame drag: \(rowsInADrag)")
            #expect(rowsInTenHovers > 0 && rowsInTenHovers <= 20, "rows built for ten hover changes: \(rowsInTenHovers)")
            #expect(codeInADrag == 0, "code generated during a 60-frame drag: \(codeInADrag)")
            #expect(codeAfterIt == 1, "code generated once the drag settled: \(codeAfterIt)")
        }

        @Test func aDragOfAGroupedThingBuildsNoRows() async throws {
            let (model, lines) = board()
            let store = model.store
            var made: UUID?
            store.asOneStep {
                made = store.wrap(lines[2...4].map(\.node), in: .group, layout: .free)
                if let made { store.update(made) { $0.name = "Group" } }
            }
            let g = NodeRef(host: lines[0].host, node: try #require(made))
            model.selection = .element(lines[3])
            #expect(model.enteredGroups.contains(g.node), "the group is open while a member is selected")
            let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 900))
            let host = UIHostingController(rootView: LayersPanel(isSheet: true).environment(model))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            for _ in 0..<20 where rows(in: model) == 0 { try await settle(host.view) }
            #expect(rows(in: model) >= 30)

            var rowsInADrag = Int.max
            for _ in 0..<3 where rowsInADrag > 0 {
                _ = try await waitForRowsToSettle(nudging: lines[15], in: model, view: host.view)
                let built = rows(in: model)
                try await drag(lines[3], in: model, view: host.view)
                try await settle(host.view)
                rowsInADrag = rows(in: model) - built
            }
            #expect(rowsInADrag == 0, "rows built during a 60-frame drag of a grouped thing: \(rowsInADrag)")
        }

        @Test func theCodeFollowsTheNameItsViewIsGivenAmongTheScreens() async throws {
            let model = AppModel(document: LayerDocument())
            let first = try #require(model.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 100, y: 100), scale: 1))).id
            let second = try #require(model.store.addScreen(.iPhone, at: Placement(origin: CGPoint(x: 600, y: 100), scale: 1))).id
            model.store.updateTreeScreen(first) { $0.name = "Login" }
            model.store.updateTreeScreen(second) { $0.name = "Login" }
            let window = try await testWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 900))
            let host = UIHostingController(rootView: CodePane(screenID: .constant(second)).environment(model))
            window.rootViewController = host
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            _ = try await poll(host.view) { LayersPanelWork.codes(for: second) > 0 }
            #expect(LayersPanelWork.lastCode(for: second).contains("struct Login2: View"))

            model.store.updateTreeScreen(first) { $0.name = "Home" }
            _ = try await poll(host.view) { LayersPanelWork.lastCode(for: second).contains("struct Login: View") }
            #expect(LayersPanelWork.lastCode(for: second).contains("struct Login: View"), "the code still declares the name it had")
        }
    }
}
