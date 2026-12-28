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
        XCTAssertEqual(handles.count, 0, "nothing has a dot until it is picked")
        tapOnCanvas("Unlinked")
        let handle = handles.firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        XCTAssertEqual(handles.count, 1)
        attach("flow")
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 170, dy: 150)), withVelocity: .default, thenHoldForDuration: 0.2)
        XCTAssertTrue(waitFor { self.wires.count == 6 }, "dragging a plain button's handle onto a screen should link it")
        attach("linked")
        control("Preview").tap()
        tapInPreview("Unlinked")
        XCTAssertTrue(shows("Detail page"))
        swipeBack(by: 0.3)
        XCTAssertTrue(shows("Detail page"), "a short swipe should spring back")
        swipeBack(by: 0.8)
        XCTAssertTrue(shows("Home page"))
        leavePreview()
        XCTAssertEqual(wires.count, 6, "leaving with three fingers should not undo anything")
        control("Undo").tap()
        XCTAssertTrue(waitFor { self.wires.count == 5 }, "one undo should take the link away")
    }

    func testTouchingOutsideThePreviewLeavesItOpen() {
        open("flow")
        turnFlowOn()
        tapOnCanvas("Unlinked")
        let handle = handles.firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let before = handle.frame
        control("Preview").tap()
        XCTAssertTrue(shows("Home page"))
        let outside = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.85))
        outside.tap()
        outside.press(forDuration: 0.05, thenDragTo: outside.withOffset(CGVector(dx: 0, dy: -60)))
        sleep(1)
        XCTAssertTrue(shows("Home page"))
        leavePreview()
        XCTAssertEqual(handle.frame.minY, before.minY, accuracy: 1)
    }

    func testTheCanvasStillScrollsInFlow() {
        open("flow")
        turnFlowOn()
        tapOnCanvas("Unlinked")
        let handle = handles.firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let before = handle.frame.minY
        let empty = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        empty.press(forDuration: 0.05, thenDragTo: empty.withOffset(CGVector(dx: 0, dy: -60)))
        XCTAssertTrue(waitFor { abs(handle.frame.minY - before) > 5 }, "dragging empty canvas should move it")
    }

    func testSlidingTheDurationIsOneUndoStep() {
        open("flow")
        turnFlowOn()
        tapOnCanvas("Push")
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
        turnFlowOn()
        control("Preview").tap()
        XCTAssertTrue(shows("Home page"))
        XCTAssertFalse(control("Exit Prototype").exists)
        for name in ["Preview", "Share", "Undo", "Done", "Back"] {
            XCTAssertFalse(app.buttons[name].exists && app.buttons[name].isHittable, "\(name) should not show over a prototype")
        }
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
        leavePreview()
    }

    func testASheetFollowsTheFingerDown() {
        open("flowSmall", .portrait)
        turnFlowOn()
        control("Preview").tap()
        XCTAssertTrue(shows("Home page"))
        tapInPreview("Sheet")
        XCTAssertTrue(shows("Sheet page"))
        sleep(2)
        let top = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
        func pull(to end: CGFloat) {
            top.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end)),
                      withVelocity: .slow, thenHoldForDuration: 2.5)
            sleep(1)
        }
        pull(to: 0.35)
        XCTAssertTrue(shows("Sheet page"), "a short pull should spring back, however long it is held")
        pull(to: 0.9)
        XCTAssertTrue(shows("Home page"))
        leavePreview()
    }

    private func swipeBack(by share: CGFloat) {
        sleep(2)
        let player = app.descendants(matching: .any)["Flow player"].firstMatch.frame
        let width = min(player.width, player.height * 393 / 852)
        let window = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
        let start = window.withOffset(CGVector(dx: player.midX - width / 2 + 12, dy: player.midY))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: width * share, dy: 0)), withVelocity: .slow,
                    thenHoldForDuration: 0.3)
        sleep(1)
    }

    private func leavePreview() {
        let page = playerElements().map(\.label).last { $0.hasSuffix(" page") }
        sleep(2)
        let button = NSPredicate(format: "label == 'Push' OR label BEGINSWITH 'Close '")
        app.descendants(matching: .any)["Flow player"].firstMatch.descendants(matching: .any).matching(button).firstMatch
            .tap(withNumberOfTaps: 2, numberOfTouches: 3)
        let exit = control("Exit Prototype")
        XCTAssertTrue(exit.waitForExistence(timeout: 3))
        XCTAssertEqual(playerElements().map(\.label).last { $0.hasSuffix(" page") }, page, "three fingers should not press anything")
        attach("exit \(page ?? "")")
        exit.tap()
        XCTAssertTrue(waitFor { self.control("Preview").isHittable })
    }

    private var handles: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Connect '"))
    }

    private var wires: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Flow link'"))
    }

    private func turnFlowOn() {
        XCTAssertFalse(control("Preview").exists, "Preview belongs to Flow")
        if !app.buttons["Flow"].firstMatch.exists { control("Tools").tap() }
        let flow = app.buttons["Flow"].firstMatch
        XCTAssertTrue(flow.waitForExistence(timeout: 5))
        flow.tap()
        XCTAssertTrue(control("Preview").waitForExistence(timeout: 5))
    }

    private func tapOnCanvas(_ label: String) {
        let place = control(label).frame
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: place.midX, dy: place.midY)).tap()
    }

    func testAPictureCanBeLinkedToo() {
        open("flow")
        turnFlowOn()
        let first = control("Unlinked").frame, second = control("Push").frame
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: first.midX, dy: first.midY + (second.midY - first.midY) * 6.5)).tap()
        let handle = handles.firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5), "anything on a screen should be linkable")
        attach("shape")
        let start = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 170, dy: -20)), withVelocity: .default, thenHoldForDuration: 0.2)
        XCTAssertTrue(waitFor { self.wires.count == 6 })
        attach("shape linked")
    }

    func testATapBesideTheDotPicksWhatIsThere() {
        open("flow")
        turnFlowOn()
        let words = control("Unlinked").frame
        tapOnCanvas("Unlinked")
        let handle = handles.firstMatch
        XCTAssertTrue(handle.waitForExistence(timeout: 5))
        let before = handle.label
        let unit = (handle.frame.midX - 3 - words.midX) / 100
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: words.midX + 176 * unit, dy: words.midY)).tap()
        XCTAssertTrue(waitFor { handle.exists && handle.label != before }, "the toggle beside the dot should be picked")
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
        XCTAssertTrue(control("Share").waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Home page"].firstMatch.waitForExistence(timeout: 20))
        sleep(2)
    }
}
