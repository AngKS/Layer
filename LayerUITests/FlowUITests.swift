import XCTest

@MainActor
final class FlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    func testAFirstLinkIsDrawnPlayedAndUndone() {
        open("flow")
        turnFlowOn()
        XCTAssertEqual(wires.count, 5)
        let handle = handles.element(boundBy: 0)
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        attach("flow")
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 170, dy: 150)), withVelocity: .default, thenHoldForDuration: 0.2)
        XCTAssertTrue(waitFor { self.wires.count == 6 }, "dragging a plain button's handle onto a screen should link it")
        attach("linked")
        control("Preview").tap()
        tapInPreview("Unlinked")
        XCTAssertTrue(shows("Detail page"))
        control("Back").tap()
        XCTAssertTrue(shows("Home page"))
        control("Done").tap()
        XCTAssertTrue(waitFor { !self.control("Done").exists })
        control("Undo").tap()
        XCTAssertTrue(waitFor { self.wires.count == 5 }, "one undo should take the link away")
    }

    func testTouchingOutsideThePreviewLeavesItOpen() {
        open("flow")
        turnFlowOn()
        let handle = handles.element(boundBy: 0)
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let before = handle.frame
        control("Preview").tap()
        XCTAssertTrue(shows("Home page"))
        let outside = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.85))
        outside.tap()
        outside.press(forDuration: 0.05, thenDragTo: outside.withOffset(CGVector(dx: 0, dy: -60)))
        sleep(1)
        XCTAssertTrue(control("Done").exists)
        XCTAssertTrue(shows("Home page"))
        control("Done").tap()
        XCTAssertTrue(waitFor { !self.control("Done").exists })
        XCTAssertEqual(handle.frame.minY, before.minY, accuracy: 1)
    }

    func testTheCanvasStillScrollsInFlow() {
        open("flow")
        turnFlowOn()
        let handle = handles.element(boundBy: 0)
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let before = handle.frame.minY
        let empty = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        empty.press(forDuration: 0.05, thenDragTo: empty.withOffset(CGVector(dx: 0, dy: -60)))
        XCTAssertTrue(waitFor { abs(handle.frame.minY - before) > 5 }, "dragging empty canvas should move it")
    }

    func testSlidingTheDurationIsOneUndoStep() {
        open("flow")
        turnFlowOn()
        let handle = handles.element(boundBy: 1)
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        handle.tap()
        let slider = app.sliders["Duration"].firstMatch
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "1.20s")
        let from = slider.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: slider.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)))
        XCTAssertTrue(waitFor { slider.value as? String != "1.20s" })
        control("Undo").tap()
        XCTAssertTrue(waitFor { slider.exists && slider.value as? String == "1.20s" }, "one undo should bring the duration back")
    }

    func testEveryKindOfLinkPlaysAndGoesBackOnAWideWindow() { playEverything("flow", .landscapeLeft) }

    func testEveryKindOfLinkPlaysAndGoesBackOnANarrowWindow() { playEverything("flowSmall", .portrait) }

    private func playEverything(_ demo: String, _ orientation: UIDeviceOrientation) {
        open(demo, orientation)
        control("Preview").tap()
        XCTAssertTrue(shows("Home page"))
        XCTAssertTrue(control("Done").isHittable)
        XCTAssertTrue(control("Stop preview").isHittable)
        attach("home")
        for (link, page) in [
            ("Push", "Detail page"), ("Close Detail", "Home page"), ("Sheet", "Sheet page"), ("Push from sheet", "Detail page"),
            ("Close Detail", "Sheet page"), ("Close Sheet", "Home page"), ("Cover", "Cover page"), ("Close Cover", "Home page"),
            ("Tab", "Tab page"), ("Close Tab", "Tab page"),
        ] {
            tapInPreview(link)
            XCTAssertTrue(shows(page), "\(link) should show \(page)")
            sleep(2)
            attach("after \(link)")
        }
        XCTAssertFalse(control("Back").isEnabled)
        control("Done").tap()
        XCTAssertTrue(waitFor { !self.control("Done").exists })
    }

    private var handles: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Connect Button'"))
    }

    private var wires: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Flow link'"))
    }

    private func turnFlowOn() {
        app.buttons["Flow"].firstMatch.tap()
    }

    private func playerElements() -> [any XCUIElementSnapshot] {
        guard let player = try? app.descendants(matching: .any)["Flow player"].snapshot() else { return [] }
        func all(in element: any XCUIElementSnapshot) -> [any XCUIElementSnapshot] {
            [element] + element.children.flatMap(all(in:))
        }
        return all(in: player)
    }

    private func tapInPreview(_ label: String) {
        var place: CGRect?
        XCTAssertTrue(waitFor {
            place = self.playerElements().last { $0.label == label }?.frame
            return place != nil
        }, "\(label) should be on screen")
        guard let place else { return }
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
    }

    private func shows(_ page: String) -> Bool {
        waitFor { self.playerElements().map(\.label).last { $0.hasSuffix(" page") } == page }
    }

    private func waitFor(_ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            if condition() { return true }
            usleep(150_000)
        }
        return condition()
    }

    private func control(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func open(_ demo: String, _ orientation: UIDeviceOrientation = .landscapeLeft) {
        XCUIDevice.shared.orientation = orientation
        app.launchArguments = ["-convertsAutomatically", "NO", "-LayerDemo", demo]
        app.launch()
        XCTAssertTrue(app.buttons["Browse"].firstMatch.waitForExistence(timeout: 45))
        sleep(2)
        let buttons = app.buttons.matching(NSPredicate(format: "label == %@", "New Design"))
        XCTAssertTrue(waitFor { (0..<buttons.count).contains { buttons.element(boundBy: $0).isHittable } })
        (0..<buttons.count).map(buttons.element(boundBy:)).first(where: \.isHittable)?.tap()
        XCTAssertTrue(control("Preview").waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Home page"].firstMatch.waitForExistence(timeout: 20))
        sleep(2)
    }
}
