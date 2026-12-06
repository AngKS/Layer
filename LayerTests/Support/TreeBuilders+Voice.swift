import CoreGraphics
import Foundation
import Testing
@testable import Layer

extension TreeFixture {
    @MainActor
    static func loginWithTwoTexts() -> (login: Login, x: UUID, y: UUID) {
        let login = loginWithACardAndARow()
        let x = LayerNode.leaf(.text, frame: CGRect(x: 20, y: 400, width: 100, height: 24), text: "Terms")
        let y = LayerNode.leaf(.text, frame: CGRect(x: 140, y: 400, width: 100, height: 24), text: "Privacy")
        for text in [x, y] where !login.model.store.add(text, to: .screen(login.screen)) {
            Issue.record("The store refused a text for the fixture")
        }
        login.undo.removeAllActions()
        return (login, x.id, y.id)
    }
}
