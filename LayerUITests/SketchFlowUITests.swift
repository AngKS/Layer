import XCTest

@MainActor
final class SketchFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    private var sketch = CGRect.zero
    private var screenScale: CGFloat { sketch.height / 852 }
    private var screenOrigin: CGPoint { CGPoint(x: sketch.midX - 393 * screenScale / 2, y: sketch.minY) }

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-convertsAutomatically", "NO"]
    }

    func testMagicPenSketchesBecomeADesignWithCode() {
        openNewDesign()

        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10), "the box should become a screen")
        XCTAssertTrue(wait(for: control("Board title"), toHave: "value != 'Untitled'"), "a board with a frame should be named")

        zigzag()
        convert()
        XCTAssertTrue(app.staticTexts["Title"].waitForExistence(timeout: 10), "the zigzag should become a title")

        box(CGRect(origin: onScreen((34, 186)), size: CGSize(width: 326 * screenScale, height: 364 * screenScale)))
        stroke(onScreen((70, 220)), onScreen((325, 515)))
        stroke(onScreen((325, 220)), onScreen((70, 515)))
        convert()
        for y in [592, 608, 624] as [CGFloat] { stroke(onScreen((60, y)), onScreen((330, y))) }
        convert()
        XCTAssertTrue(app.staticTexts.matching(labelBeginning("A short description")).firstMatch.waitForExistence(timeout: 10))
        box(CGRect(origin: onScreen((30, 730)), size: CGSize(width: 333 * screenScale, height: 56 * screenScale)))
        convert()
        XCTAssertTrue(app.staticTexts["Placeholder"].waitForExistence(timeout: 10), "the wide box should become a text field")

        control("Layers").tap()
        for layer in ["Text Field", "Body", "Image"] {
            XCTAssertTrue(app.staticTexts[layer].waitForExistence(timeout: 5), "\(layer) should be listed as a layer")
        }
        app.buttons["Code"].tap()
        XCTAssertTrue(app.staticTexts.matching(labelContaining("Image(\"photo\")")).firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.matching(labelContaining("TextField(\"Placeholder\"")).firstMatch.exists)
        control("Layers").tap()

        control("Draw").tap()
        XCTAssertTrue(waitForDisappearance(of: app.buttons["Magic Pen"]), "the palette should hide outside draw mode")
        point(onScreen((196, 132))).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '228 × 32'", timeout: 5), "the title should be selected at the height it was drawn")
        XCTAssertTrue(control("Format").waitForExistence(timeout: 5), "with something selected the paintbrush is back")
        control("Format").tap()
        XCTAssertTrue(control("Font size").waitForExistence(timeout: 5), "the format panel should show the title's text settings")
        let handle = onScreen((82.5 + 228, 104 + 32))
        stroke(CGPoint(x: handle.x + 6, y: handle.y + 6), CGPoint(x: handle.x + 6, y: handle.y + 30))
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '228 × '", timeout: 5))
        XCTAssertNotEqual(selectionElement.value as? String, "228 × 32", "dragging the corner handle should have made the title taller")

        control("Draw").tap()
        XCTAssertTrue(app.buttons["Magic Pen"].waitForExistence(timeout: 5))
    }

    func testPaletteInkIsOrdinaryInkSharesUndoAndIsSaved() throws {
        openNewDesign()
        XCTAssertFalse(control("Format").exists, "with nothing selected there is nothing to format")

        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))

        choosePaletteTool("Pen")
        zigzag()
        convert()
        XCTAssertFalse(app.staticTexts["Title"].exists, "ink from the Pen is not a Magic Pen sketch")

        let undo = app.buttons.matching(identifier: "arrow.uturn.backward").firstMatch
        let redo = app.buttons.matching(identifier: "arrow.uturn.forward").firstMatch
        for _ in 0..<4 { undo.tap() }
        XCTAssertTrue(app.staticTexts["Screen 1"].exists, "undoing four pen strokes should leave the screen")
        undo.tap()
        XCTAssertTrue(waitForDisappearance(of: app.staticTexts["Screen 1"]), "the next undo should remove the screen")
        redo.tap()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 5))
        redo.tap()

        let boardTitle = control("Board title")
        XCTAssertTrue(wait(for: boardTitle, toHave: "value != 'Untitled'", timeout: 15), "a board with a frame should be named")
        let name = try XCTUnwrap(boardTitle.value as? String)
        control("Designs").tap()
        XCTAssertTrue(app.buttons["Browse"].firstMatch.waitForExistence(timeout: 20))
        let recent = app.cells.matching(labelBeginning(name + ",")).firstMatch
        XCTAssertTrue(recent.waitForExistence(timeout: 20), "the browser should list the design as \(name)")
        sleep(2)
        recent.tap()
        let reopened = app.staticTexts["Screen 1"]
        XCTAssertTrue(reopened.waitForExistence(timeout: 20), "the reopened design should still have its screen")
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '100 percent'"), "a design this small should open at full size")
        XCTAssertEqual(reopened.frame.minX, sketch.minX, accuracy: 40, "and in the middle of the view")
        XCTAssertTrue(wait(for: control("Board title"), toHave: "value != 'Untitled'"), "and its name")
    }

    func testTheBrowserListsADesignUnderTheNameItsBoardIsGiven() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let title = control("Board title")
        XCTAssertTrue(wait(for: title, toHave: "value != 'Untitled'", timeout: 15), "a board with a frame should be named")

        let name = "Checkout \(Int(Date().timeIntervalSince1970) % 100_000)"
        title.tap()
        let field = app.textFields["Board name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "tapping the name should offer to change it")
        XCTAssertTrue(app.buttons["Canvas"].exists && app.buttons["Magic Pen"].exists, "with the canvas settings below, in tabs")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + name + "\n")
        XCTAssertTrue(waitForDisappearance(of: field), "finishing the name should close the menu")
        XCTAssertTrue(wait(for: title, toHave: "value == '\(name)'"))

        control("Designs").tap()
        XCTAssertTrue(app.buttons["Browse"].firstMatch.waitForExistence(timeout: 20))
        let listed = app.cells.matching(labelContaining(name)).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 15), "the browser should list the design as \(name)")
        sleep(2)
        listed.tap()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 20))
        XCTAssertTrue(wait(for: control("Board title"), toHave: "value == '\(name)'"), "the reopened design should have kept its name")
    }

    func testTheSelectionPopoverLocksDuplicatesAndDeletes() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        control("Draw").tap()

        let label = app.staticTexts["Screen 1"]
        point(CGPoint(x: label.frame.minX + 100, y: label.frame.maxY + 250)).tap()
        XCTAssertTrue(control("Lock").waitForExistence(timeout: 5), "a selected frame should offer to lock it")
        XCTAssertTrue(control("Duplicate").exists)
        XCTAssertTrue(control("Delete selection").exists)

        control("Lock").tap()
        XCTAssertTrue(control("Unlock").waitForExistence(timeout: 5))
        XCTAssertFalse(control("Delete selection").exists, "a locked frame can't be deleted")
        let before = label.frame
        stroke(CGPoint(x: before.midX, y: before.midY), CGPoint(x: before.midX + 120, y: before.midY))
        XCTAssertEqual(label.frame.minX, before.minX, accuracy: 2, "a locked frame should not move")
        control("Unlock").tap()
        XCTAssertTrue(control("Lock").waitForExistence(timeout: 5))

        control("Duplicate").tap()
        XCTAssertTrue(app.staticTexts["Screen 1 Copy"].waitForExistence(timeout: 5), "the copy should appear beside the frame")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Screen 1 Copy · 393'", timeout: 5), "the copy should be selected")
        sleep(1)
        control("Delete selection").tap()
        XCTAssertTrue(waitForDisappearance(of: app.staticTexts["Screen 1 Copy"]))
        XCTAssertTrue(label.exists)
    }

    func testAChangeIsKeptWhenTheAppGoesToTheBackgroundAndIsEnded() {
        app.launchArguments += ["-fingerDraws", "NO"]
        openNewDesign()
        addFrame("iPhone")
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 5))

        let name = "Kept \(Int(Date().timeIntervalSince1970) % 100_000)"
        let title = control("Board title")
        title.tap()
        let field = app.textFields["Board name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "tapping the name should offer to change it")
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).tap()
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + name + "\n")
        XCTAssertTrue(waitForDisappearance(of: field), "finishing the name should close the menu")
        XCTAssertTrue(wait(for: title, toHave: "value == '\(name)'"))

        addFrame("iPad")
        XCTAssertTrue(app.staticTexts["Screen 2"].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        sleep(2)
        app.terminate()

        app.launch()
        if !control("Draw").waitForExistence(timeout: 5) {
            XCTAssertTrue(app.buttons["Browse"].firstMatch.waitForExistence(timeout: 45))
            let listed = app.cells.matching(labelContaining(name)).firstMatch
            XCTAssertTrue(listed.waitForExistence(timeout: 20), "the browser should list the design as \(name)")
            sleep(2)
            listed.tap()
        }
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 20), "the design should open")
        XCTAssertTrue(app.staticTexts["Screen 2"].waitForExistence(timeout: 5), "the frame added just before leaving should have been saved")
    }

    func testWithAPencilAroundAFingerSelectsAndPansWhileThePaletteIsUp() {
        app.launchArguments += ["-fingerDraws", "NO"]
        openNewDesign()
        addFrame("iPhone")
        let label = app.staticTexts["Screen 1"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        control("Draw").tap()
        XCTAssertTrue(app.buttons["Magic Pen"].waitForExistence(timeout: 5), "the palette should be up")

        point(CGPoint(x: 150, y: 650)).tap()
        point(CGPoint(x: label.frame.minX + 100, y: label.frame.maxY + 250)).tap()
        XCTAssertTrue(control("Delete selection").waitForExistence(timeout: 5), "a finger tap should select the frame")
        XCTAssertTrue(app.buttons["Magic Pen"].exists, "the palette should stay up")

        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(waitForDisappearance(of: control("Delete selection")))
        let before = label.frame
        stroke(CGPoint(x: 150, y: 420), CGPoint(x: 230, y: 500))
        sleep(1)
        XCTAssertGreaterThan(label.frame.minX - before.minX, 40, "a finger should pan the canvas")
    }

    func testTheZoomScrubsWhenHeldAndOpensItsMenuWhenTapped() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        XCTAssertEqual(zoom, "100 percent")

        scrubZoom(by: 40)
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '150 percent'"), "holding the zoom and dragging right should zoom in two stops")
        XCTAssertFalse(app.buttons["Lock Canvas"].exists, "a hold shouldn't open the zoom's menu")

        scrubZoom(by: -40)
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '100 percent'"), "dragging left should zoom out two stops")
        XCTAssertFalse(app.buttons["Lock Canvas"].exists)

        control("Zoom").press(forDuration: 1.0)
        XCTAssertFalse(app.buttons["Lock Canvas"].waitForExistence(timeout: 1), "a hold without a drag shouldn't open the zoom's menu")
        XCTAssertEqual(zoom, "100 percent")

        control("Zoom").tap()
        XCTAssertTrue(app.buttons["Lock Canvas"].waitForExistence(timeout: 5), "a tap should open the zoom's menu")
        app.buttons["200%"].tap()
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '200 percent'"))

        XCTAssertFalse(control("Zoom in").exists)
        XCTAssertFalse(control("Zoom out").exists)
    }

    func testTheCanvasPansZoomsLocksAndFramesCanBeMoved() {
        openNewDesign()
        box(sketch)
        convert()
        let label = app.staticTexts["Screen 1"]
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        XCTAssertEqual(zoom, "100 percent")

        let small = label.frame
        control("Zoom").tap()
        app.buttons["200%"].tap()
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '200 percent'"))
        XCTAssertEqual(label.frame.width, small.width * 2, accuracy: 2, "content should grow with the zoom")
        control("Zoom").tap()
        app.buttons["100%"].tap()
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '100 percent'"))
        XCTAssertEqual(label.frame.width, small.width, accuracy: 1)
        scrubZoom(by: 24)
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '125 percent'"))
        scrubZoom(by: -24)
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value == '100 percent'"))

        control("Draw").tap()
        var before = label.frame
        stroke(CGPoint(x: 150, y: 420), CGPoint(x: 230, y: 500))
        sleep(1)
        XCTAssertGreaterThan(label.frame.minX - before.minX, 60, "the canvas should follow the finger")
        XCTAssertGreaterThan(label.frame.minY - before.minY, 60)

        control("Zoom").tap()
        app.buttons["Lock Canvas"].tap()
        XCTAssertTrue(wait(for: control("Zoom"), toHave: "value CONTAINS 'locked'"))
        before = label.frame
        stroke(CGPoint(x: 150, y: 420), CGPoint(x: 230, y: 500))
        XCTAssertEqual(label.frame.minX, before.minX, accuracy: 1, "a locked canvas should not pan")
        control("Zoom").tap()
        app.buttons["Lock Canvas"].tap()

        let middle = CGPoint(x: label.frame.minX + 100, y: label.frame.maxY + 250)
        point(middle).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Screen 1 · 393'", timeout: 5), "tapping a frame should select it")
        before = label.frame
        stroke(middle, CGPoint(x: middle.x - 150, y: middle.y + 40))
        XCTAssertEqual(label.frame.minX, before.minX - 150, accuracy: 4)
        XCTAssertEqual(label.frame.minY, before.minY + 40, accuracy: 4)

        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "tapping empty canvas should deselect")
        before = label.frame
        stroke(CGPoint(x: before.midX, y: before.midY), CGPoint(x: before.midX + 90, y: before.midY))
        XCTAssertEqual(label.frame.minX, before.minX + 90, accuracy: 4)

        app.buttons.matching(identifier: "arrow.uturn.backward").firstMatch.tap()
        XCTAssertTrue(settles(label.frame.minX, at: before.minX), "undo should put the frame back where it was")

        addFrame("iPad")
        XCTAssertTrue(app.staticTexts["Screen 2"].waitForExistence(timeout: 5), "an iPad frame should be added")
        XCTAssertFalse(selectionElement.exists, "a new frame comes in unselected")
        app.staticTexts["Screen 2"].tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Screen 2 · 820'", timeout: 5), "the iPad frame should be selected once tapped")
    }

    func testThingsAreAddedFromTheBarAndStyledFromTheFormatPanel() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        control("Layers").tap()

        addFromMenu("Library")
        let search = app.textFields["Search the library"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the library should open")
        search.tap()
        search.typeText("heart fill")
        let heart = app.buttons["heart.fill"]
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        heart.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == \'44 × 44\'", timeout: 5), "the new symbol should be selected")
        XCTAssertFalse(app.buttons["Magic Pen"].exists, "adding something should put the pencil palette away")
        XCTAssertTrue(app.staticTexts["Symbol"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Canvas"].exists)

        let window = app.windows.firstMatch.frame
        let center = CGPoint(x: window.midX, y: window.midY)
        let open = CGPoint(x: 800, y: 600)
        stroke(center, open)
        XCTAssertTrue(app.staticTexts["Canvas"].waitForExistence(timeout: 5), "the symbol should be listed on the canvas")
        stroke(open, CGPoint(x: center.x, y: center.y - 120))
        XCTAssertTrue(waitForDisappearance(of: app.staticTexts["Canvas"]), "the symbol should be back on the frame")

        addFromMenu("Text")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == \'200 × 24\'", timeout: 5), "new text should be selected")
        point(CGPoint(x: 800, y: 600)).tap()
        point(CGPoint(x: 800, y: 600)).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "a tap on empty canvas should clear the selection")
        point(center).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == \'200 × 24\'", timeout: 5))
        let weight = app.buttons.matching(labelBeginning("Weight")).firstMatch
        if !weight.exists { control("Format").tap() }
        XCTAssertTrue(weight.waitForExistence(timeout: 5), "the format panel should offer the text's weight")
        weight.tap()
        app.buttons["Bold"].tap()
        app.buttons["Code"].tap()
        XCTAssertTrue(app.staticTexts.matching(labelContaining("weight: .bold")).firstMatch.waitForExistence(timeout: 5), "the weight should reach the code")
        XCTAssertTrue(app.staticTexts.matching(labelContaining("Image(systemName: \"heart.fill\")")).firstMatch.exists)
        app.buttons.matching(NSPredicate(format: "label == 'Layers' AND identifier == ''")).firstMatch.tap()

        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == \'150 × 150\'", timeout: 5))
        XCTAssertTrue(app.staticTexts["Sticky Note"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Canvas"].exists, "a sticky note belongs to the canvas, not the frame")
        point(open).tap()
        if selectionElement.value as? String != "150 × 150" { point(center).tap() }
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == \'150 × 150\'", timeout: 5), "the note should still be selected")
        control("Delete selection").tap()
        XCTAssertTrue(waitForDisappearance(of: app.staticTexts["Sticky Note"]))

        control("Share").tap()
        XCTAssertTrue(app.buttons["SwiftUI Code"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Image of Board"].exists)
    }

    func testImagesComeFromImagePlaygroundPhotosOrFiles() {
        openNewDesign()
        control("Add").tap()
        XCTAssertTrue(app.buttons["Photos"].waitForExistence(timeout: 5), "the Add menu should offer Photos")
        XCTAssertTrue(app.buttons["Files"].exists, "the Add menu should offer Files")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Add Image menu"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        app.buttons["Files"].tap()
        XCTAssertTrue(
            app.navigationBars.firstMatch.waitForExistence(timeout: 10) || app.buttons["Cancel"].waitForExistence(timeout: 5),
            "Files should open to pick an image"
        )
    }

    func testASelectedDrawingBecomesWhatItsPromptSays() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))

        choosePaletteTool("Pen")
        box(CGRect(origin: onScreen((30, 730)), size: CGSize(width: 333 * screenScale, height: 56 * screenScale)))
        control("Draw").tap()
        point(onScreen((196, 730))).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Drawing'", timeout: 5), "tapping the ink should select it")

        let prompt = app.textFields["Prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), "a selected drawing should offer a prompt")
        XCTAssertTrue(control("Delete selection").exists)
        prompt.tap()
        prompt.typeText("a button saying Go.")
        control("Convert drawing").tap()
        XCTAssertTrue(app.staticTexts["Go"].waitForExistence(timeout: 10), "the drawing should become a button labelled Go")
        XCTAssertTrue(wait(for: selectionElement, toHave: "NOT (value BEGINSWITH 'Drawing')", timeout: 5), "the button should be selected, not the ink")
    }

    func testDrawingsAreSelectedAndMoved() {
        openNewDesign()

        choosePaletteTool("Pen")
        stroke(CGPoint(x: 200, y: 400), CGPoint(x: 320, y: 480))
        stroke(CGPoint(x: 320, y: 400), CGPoint(x: 200, y: 480))

        control("Draw").tap()
        point(CGPoint(x: 260, y: 440)).tap()
        let readout = selectionElement
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "tapping ink should select the drawing")

        XCTAssertTrue(showsInk(near: CGPoint(x: 260, y: 440)), "the ink should be drawn where it was drawn")
        stroke(CGPoint(x: 260, y: 440), CGPoint(x: 560, y: 300))
        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(waitForDisappearance(of: readout))
        XCTAssertTrue(showsInk(near: CGPoint(x: 560, y: 300)), "the ink should be drawn at its new place")
        XCTAssertFalse(showsInk(near: CGPoint(x: 260, y: 440)), "and no longer at its old one")
        point(CGPoint(x: 260, y: 440)).tap()
        XCTAssertFalse(readout.waitForExistence(timeout: 2), "the drawing should have left its old place")
        point(CGPoint(x: 560, y: 300)).tap()
        XCTAssertTrue(readout.waitForExistence(timeout: 5), "the drawing should be at its new place")

        app.buttons.matching(identifier: "arrow.uturn.backward").firstMatch.tap()
        point(CGPoint(x: 150, y: 650)).tap()
        point(CGPoint(x: 260, y: 440)).tap()
        XCTAssertTrue(readout.waitForExistence(timeout: 5), "undo should move the drawing back")
        control("Delete selection").tap()
        XCTAssertTrue(waitForDisappearance(of: readout))
        point(CGPoint(x: 260, y: 440)).tap()
        XCTAssertFalse(readout.waitForExistence(timeout: 2), "the drawing should be gone")
    }

    func testInkOverAnElementIsWhatATapPicksAndADragMoves() {
        let button = addAButtonAndOpenTheFormatPanel()
        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement))
        control("Draw").tap()
        choosePaletteTool("Pen")
        let left = CGPoint(x: button.centre.x - 90, y: button.centre.y)
        stroke(left, CGPoint(x: button.centre.x + 10, y: button.centre.y))
        control("Draw").tap()

        point(CGPoint(x: button.centre.x - 40, y: button.centre.y)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == 'Drawing · 1 stroke'", timeout: 5), "a tap on ink over the button should pick the drawing")
        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement))
        point(CGPoint(x: button.centre.x + 80, y: button.centre.y)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '\(button.value)'", timeout: 5), "a tap on the button away from the ink should pick the button")

        let moved = CGVector(dx: 0, dy: 160)
        stroke(CGPoint(x: button.centre.x - 40, y: button.centre.y), CGPoint(x: button.centre.x - 40 + moved.dx, y: button.centre.y + moved.dy))
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == 'Drawing · 1 stroke'", timeout: 5), "the drag should have picked up the drawing")
        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(showsInk(near: CGPoint(x: left.x + 50 + moved.dx, y: left.y + moved.dy)), "the ink should be drawn where it was dragged")
        point(CGPoint(x: button.centre.x + 80, y: button.centre.y)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '\(button.value)'", timeout: 5), "the button should have stayed where it was")
        attach("ink-over-a-button")
    }

    func testATapInsideASelectedDrawingsBoxPicksWhatIsUnderIt() {
        let button = addAButtonAndOpenTheFormatPanel()
        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement))
        control("Draw").tap()
        choosePaletteTool("Pen")
        let centre = button.centre
        stroke(CGPoint(x: centre.x - 150, y: centre.y - 100), CGPoint(x: centre.x + 150, y: centre.y + 100))
        control("Draw").tap()

        point(CGPoint(x: centre.x - 120, y: centre.y - 80)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == 'Drawing · 1 stroke'", timeout: 5), "a tap on the ink should pick the drawing")
        point(CGPoint(x: centre.x + 80, y: centre.y)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "a tap on the button inside the drawing's box should pick the button")
        attach("tap-inside-a-drawings-box")
    }

    func testATapOnAScreenSelectedWithOtherThingsReachesWhatIsOnIt() {
        let button = addAButtonAndOpenTheFormatPanel()
        control("Draw").tap()
        choosePaletteTool("Pen")
        stroke(CGPoint(x: 120, y: 420), CGPoint(x: 240, y: 470))
        control("Draw").tap()
        point(CGPoint(x: 180, y: 445)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == 'Drawing · 1 stroke'", timeout: 5), "a tap on the ink should pick the drawing")
        let name = app.staticTexts["Screen 1"]
        name.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "a tap on the screen's name should add the screen")
        let withTheScreen = selectionSize

        point(button.centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "a tap on the button should replace the screen with it")
        XCTAssertLessThan(selectionSize.height, withTheScreen.height - 100, "the drawing and the button should cover less than the drawing and the screen")

        name.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "a tap on the screen's name should add it again")
        point(CGPoint(x: button.centre.x, y: button.centre.y - 150)).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "a tap on the screen's empty area should let go of everything")
        attach("tap-on-a-screen-among-several")
    }

    func testThePaletteComesBackWhenTypingEndsInDraw() {
        app.launchArguments += ["-fingerDraws", "NO"]
        openNewDesign()
        addFromMenu("Text")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5), "new text should be selected")
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()
        let palette = app.buttons["Magic Pen"].firstMatch
        control("Draw").tap()
        XCTAssertTrue(palette.waitForExistence(timeout: 5), "Draw should bring up the palette")
        let window = app.windows.firstMatch.frame
        point(CGPoint(x: window.midX, y: window.midY)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5), "a finger tap in Draw should select the text")

        control("Edit text").tap()
        let popover = app.popovers.firstMatch
        XCTAssertTrue(popover.waitForExistence(timeout: 5), "Edit text should open the text's popover")
        let field = popover.textViews.firstMatch.exists ? popover.textViews.firstMatch : popover.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(" there")
        XCTAssertTrue(waitForDisappearance(of: palette), "the palette should make way while text is typed")

        app.otherElements["PopoverDismissRegion"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(of: popover))
        XCTAssertTrue(palette.waitForExistence(timeout: 5), "the palette should come back once typing ends in Draw")
        attach("palette-after-typing")
    }

    func testADrawingIsALayerThatCanBeHiddenLockedAndCopied() {
        openNewDesign()

        choosePaletteTool("Pen")
        stroke(CGPoint(x: 780, y: 400), CGPoint(x: 900, y: 480))
        stroke(CGPoint(x: 900, y: 400), CGPoint(x: 780, y: 480))
        let ink = CGPoint(x: 840, y: 440)
        let empty = CGPoint(x: 700, y: 650)
        control("Draw").tap()
        point(ink).tap()
        let readout = selectionElement
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "tapping ink should select the drawing")

        control("Layers").tap()
        let row = app.buttons["Drawing"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), "the drawing should be listed as a layer")

        control("Hide Drawing").tap()
        point(ink).tap()
        XCTAssertFalse(readout.waitForExistence(timeout: 2), "a hidden drawing can't be picked on the canvas")
        control("Show Drawing").tap()
        point(ink).tap()
        XCTAssertTrue(readout.waitForExistence(timeout: 5), "shown again, the drawing should be back where it was")

        control("Lock").tap()
        XCTAssertTrue(control("Unlock").waitForExistence(timeout: 5), "a locked drawing should offer to unlock")
        point(empty).tap()
        XCTAssertTrue(waitForDisappearance(of: readout))
        point(ink).tap()
        XCTAssertTrue(readout.waitForExistence(timeout: 5), "a locked drawing should still be on the canvas")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "locked-drawing"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        control("Unlock").tap()

        XCTAssertTrue(control("Duplicate").waitForExistence(timeout: 5))
        control("Duplicate").tap()
        let rows = app.buttons.matching(NSPredicate(format: "label == %@", "Drawing"))
        XCTAssertTrue(wait(for: rows.element(boundBy: 1), toHave: "exists == true", timeout: 5), "the copy should be listed as a layer too")
    }

    func testUndoGoesBackThroughMovingADrawingAndThroughDrawingIt() {
        openNewDesign()

        choosePaletteTool("Pen")
        stroke(CGPoint(x: 780, y: 400), CGPoint(x: 900, y: 480))
        stroke(CGPoint(x: 900, y: 400), CGPoint(x: 780, y: 480))
        let crossing = CGPoint(x: 840, y: 440)
        let firstStroke = CGPoint(x: 795, y: 410)
        let empty = CGPoint(x: 700, y: 650)
        control("Draw").tap()
        point(crossing).tap()
        let readout = selectionElement
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "tapping ink should select the drawing")

        stroke(crossing, CGPoint(x: 1000, y: 300))
        point(empty).tap()
        XCTAssertTrue(waitForDisappearance(of: readout))
        let undo = app.buttons.matching(identifier: "arrow.uturn.backward").firstMatch
        let redo = app.buttons.matching(identifier: "arrow.uturn.forward").firstMatch

        undo.tap()
        point(crossing).tap()
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "undo should move the drawing back")
        point(empty).tap()

        undo.tap()
        point(firstStroke).tap()
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 1 stroke'", timeout: 5), "undo should take back the second stroke")
        point(empty).tap()

        undo.tap()
        point(firstStroke).tap()
        XCTAssertFalse(readout.waitForExistence(timeout: 2), "undo should take back the first stroke, and so the drawing")

        redo.tap()
        redo.tap()
        point(crossing).tap()
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "redo should bring the drawing back")
    }

    func testSeveralThingsAreBoxedLinedUpMovedAndDeletedTogether() {
        openNewDesign()

        choosePaletteTool("Pen")
        stroke(CGPoint(x: 200, y: 400), CGPoint(x: 320, y: 480))
        stroke(CGPoint(x: 320, y: 400), CGPoint(x: 200, y: 480))
        stroke(CGPoint(x: 780, y: 300), CGPoint(x: 900, y: 380))
        stroke(CGPoint(x: 900, y: 300), CGPoint(x: 780, y: 380))
        let empty = CGPoint(x: 700, y: 650)
        control("Draw").tap()

        point(CGPoint(x: 150, y: 250)).press(forDuration: 0.9, thenDragTo: point(CGPoint(x: 950, y: 540)))
        let readout = selectionElement
        XCTAssertTrue(wait(for: readout, toHave: "value BEGINSWITH '2 items'", timeout: 5), "the box should select both drawings")
        let apart = selectionSize
        XCTAssertGreaterThan(apart.width, 600, "the two drawings start well apart")
        let boxed = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        boxed.name = "several-selected"
        boxed.lifetime = .keepAlways
        add(boxed)

        control("Align").tap()
        app.buttons["Align Left"].tap()
        XCTAssertTrue(wait(for: readout, toHave: "value BEGINSWITH '2 items'", timeout: 5))
        for _ in 0..<20 where selectionSize.width > 200 { usleep(150_000) }
        XCTAssertLessThan(selectionSize.width, 200, "lined up by their left edges, the two should sit one above the other")
        XCTAssertEqual(selectionSize.height, apart.height, accuracy: 3, "lining up across shouldn't move anything down")
        XCTAssertTrue(showsInk(near: CGPoint(x: 260, y: 340)), "the drawing that moved should be drawn where it now is")
        XCTAssertFalse(showsInk(near: CGPoint(x: 840, y: 340)), "and no longer where it was")

        control("Format selection").tap()
        XCTAssertTrue(app.staticTexts["2 Items"].waitForExistence(timeout: 5), "the format panel should be for both")
        XCTAssertTrue(control("Distribute Horizontally").exists)
        XCTAssertFalse(control("Distribute Horizontally").isEnabled, "two things have nothing to be spaced between")
        let formatted = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        formatted.name = "several-format"
        formatted.lifetime = .keepAlways
        add(formatted)
        control("Format selection").tap()

        stroke(CGPoint(x: 260, y: 440), CGPoint(x: 460, y: 540))
        XCTAssertTrue(wait(for: readout, toHave: "value BEGINSWITH '2 items'", timeout: 5), "they should stay selected after the drag")
        point(empty).tap()
        XCTAssertTrue(waitForDisappearance(of: readout))
        point(CGPoint(x: 460, y: 440)).tap()
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "the drawing that wasn't under the finger should have moved too")
        point(empty).tap()
        point(CGPoint(x: 260, y: 340)).tap()
        XCTAssertFalse(readout.waitForExistence(timeout: 2), "and should have left where it was")

        app.buttons.matching(identifier: "arrow.uturn.backward").firstMatch.tap()
        point(CGPoint(x: 260, y: 340)).tap()
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "one undo should put both back")
        point(empty).tap()

        point(CGPoint(x: 150, y: 250)).press(forDuration: 0.9, thenDragTo: point(CGPoint(x: 950, y: 540)))
        XCTAssertTrue(wait(for: readout, toHave: "value BEGINSWITH '2 items'", timeout: 5))
        control("Delete selection").tap()
        XCTAssertTrue(waitForDisappearance(of: readout))
        for place in [CGPoint(x: 260, y: 440), CGPoint(x: 260, y: 340)] {
            point(place).tap()
            XCTAssertFalse(readout.waitForExistence(timeout: 2), "both drawings should be gone")
        }
    }

    func testTheLassoPicksThingsAndLeavesNoInk() {
        openNewDesign()

        choosePaletteTool("Pen")
        stroke(CGPoint(x: 780, y: 400), CGPoint(x: 900, y: 480))
        stroke(CGPoint(x: 900, y: 400), CGPoint(x: 780, y: 480))
        let crossing = CGPoint(x: 840, y: 440)

        choosePaletteTool("Lasso")
        point(crossing).tap()
        let readout = selectionElement
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "a tap of the lasso should pick the drawing")

        stroke(crossing, CGPoint(x: 640, y: 340))
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5))

        stroke(CGPoint(x: 300, y: 300), CGPoint(x: 500, y: 400))
        XCTAssertTrue(waitForDisappearance(of: readout), "a lasso round nothing should let go")
        point(CGPoint(x: 400, y: 350)).tap()
        XCTAssertFalse(readout.waitForExistence(timeout: 2), "the lasso should leave no ink where it was drawn")

        point(crossing).tap()
        XCTAssertFalse(readout.waitForExistence(timeout: 2), "the drawing should have left its old place")
        point(CGPoint(x: 640, y: 340)).tap()
        XCTAssertTrue(wait(for: readout, toHave: "value == 'Drawing · 2 strokes'", timeout: 5), "the drawing should be where the lasso dragged it")
    }

    func testTheLibraryHasTabsAndThingsAreDraggedFromItOntoTheCanvas() {
        openNewDesign()
        addFromMenu("Library")
        XCTAssertTrue(app.textFields["Search the library"].waitForExistence(timeout: 5), "the library should open")
        for tab in ["Icons", "Wireframes", "Shapes", "Components"] {
            app.buttons[tab].tap()
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "library-\(tab.lowercased())"
            shot.lifetime = .keepAlways
            add(shot)
        }

        app.buttons["Shapes"].tap()
        let star = app.buttons["Star"].firstMatch
        XCTAssertTrue(star.waitForExistence(timeout: 5))
        let window = app.windows.firstMatch.frame
        let target = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: window.width * 0.25, dy: window.height * 0.6))
        star.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.0, thenDragTo: target)
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '100 × 100'", timeout: 5), "the star should be on the canvas, selected")
        let dropped = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        dropped.name = "library-dropped"
        dropped.lifetime = .keepAlways
        add(dropped)

        let search = app.textFields["Search the library"]
        if !search.exists { addFromMenu("Library") }
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("toggle")
        XCTAssertTrue(app.buttons["Toggle"].firstMatch.waitForExistence(timeout: 5), "a search for a component should show the components")
        let searched = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        searched.name = "library-search"
        searched.lifetime = .keepAlways
        add(searched)
    }

    func testABlockFromTheLibraryIsPlacedWholeAndItsColumnsAreSetInTheFormatPanel() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        addFromMenu("Library")
        let search = app.textFields["Search the library"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the library should open")
        search.tap()
        search.typeText("gallery")
        let gallery = app.buttons["Image Gallery"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 5), "the Blocks section should offer the image gallery")
        gallery.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Image Gallery'", timeout: 5),
                      "the gallery should be placed whole, selected")
        let columns = app.steppers["Columns"]
        if !columns.exists { control("Format").tap() }
        XCTAssertTrue(columns.waitForExistence(timeout: 5), "the format panel should show the gallery's columns")
        XCTAssertEqual(columns.value as? String, "3")
        columns.buttons["Increment"].tap()
        XCTAssertTrue(wait(for: columns, toHave: "value == '4'", timeout: 5), "the columns should go up to 4")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "block-gallery-four-columns"
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testWithTheLassoInHandAFingerStillTapsAndPans() {
        app.launchArguments += ["-fingerDraws", "NO"]
        openNewDesign()
        addFrame("iPhone")
        let label = app.staticTexts["Screen 1"]
        XCTAssertTrue(label.waitForExistence(timeout: 5))
        control("Draw").tap()
        choosePaletteTool("Lasso")

        point(CGPoint(x: 150, y: 650)).tap()
        point(CGPoint(x: label.frame.minX + 100, y: label.frame.maxY + 250)).tap()
        XCTAssertTrue(control("Delete selection").waitForExistence(timeout: 5), "a finger tap should select the frame")
        point(CGPoint(x: 150, y: 650)).tap()
        XCTAssertTrue(waitForDisappearance(of: control("Delete selection")))

        let before = label.frame
        stroke(CGPoint(x: 150, y: 420), CGPoint(x: 230, y: 500))
        sleep(1)
        XCTAssertGreaterThan(label.frame.minX - before.minX, 40, "a finger should pan the canvas with the lasso in hand")
    }

    func testTheReferenceDesignFitsTheCanvas() {
        app.launchArguments = ["-LayerDemo", "all", "-LayerDemoEnd", "code"]
        openNewDesign()

        XCTAssertTrue(app.staticTexts.matching(labelContaining("struct Screen1: View")).firstMatch.waitForExistence(timeout: 40))
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(window.width, window.height)
        let controls = [
            "Designs", "Board title", "Layers", "Draw", "Add Sticky Note", "Describe a Screen", "Add", "Flow", "Share", "Zoom", "Magic Pen",
        ]
        for label in controls {
            XCTAssertTrue(control(label).isHittable, "\(label) should be on screen and tappable")
        }
        for text in ["Screen 1", "Title", "Continue"] {
            XCTAssertTrue(window.contains(app.staticTexts[text].frame), "\(text) should be inside the window")
        }
        XCTAssertNotEqual(control("Board title").value as? String, "Untitled")

        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "reference-design"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testACloseCallOffersWhatItNearlyWasAndBecomesThatWhenTapped() {
        app.launchArguments = ["-LayerDemo", "screen,closeCall"]
        openNewDesign()

        let suggestion = app.buttons.matching(labelBeginning("Did you mean")).firstMatch
        XCTAssertTrue(suggestion.waitForExistence(timeout: 40), "a close call should offer what it nearly was")
        let offersTextField = suggestion.label.contains("Text Field")
        let (read, offered) = offersTextField ? ("Continue", "Placeholder") : ("Placeholder", "Continue")
        XCTAssertTrue(app.staticTexts[read].exists, "the box should have become a button or a text field")
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "did-you-mean"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        suggestion.tap()
        XCTAssertTrue(app.staticTexts[offered].waitForExistence(timeout: 5), "taking the suggestion should make it what was offered")
        XCTAssertFalse(app.staticTexts[read].exists, "what it was read as should be gone")
        XCTAssertTrue(waitForDisappearance(of: suggestion), "the suggestion should go once it is taken")
    }

    func testTheRotationFieldTurnsTheSelection() {
        let button = addAButtonAndOpenTheFormatPanel()
        setRotation(to: "90")

        let end = point(CGPoint(x: button.centre.x + 100, y: button.centre.y))
        end.tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "where the button's end was (100 points out from its centre) should hit no button, and let go of it")
        end.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Screen 1'", timeout: 5), "tapped again, the spot should select its screen")
        end.tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "a tap on the selected screen's empty area should let go of it")
        end.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Screen 1'", timeout: 5))
        point(button.centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '\(button.value)'", timeout: 5), "the centre should still select the button")
        attach("rotation-turned-button")
    }

    func testTheKnobTurnsAndADoubleTapStandsItUpright() {
        let button = addAButtonAndOpenTheFormatPanel()
        let knob = control("Rotate")
        XCTAssertTrue(knob.waitForExistence(timeout: 5), "a selected element should offer its knob")

        knob.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.1, thenDragTo: point(CGPoint(x: button.centre.x - 160, y: button.centre.y))
        )
        XCTAssertTrue(wait(for: control("Rotation"), toHave: "value == '90'", timeout: 5), "the knob, taken level out to the left, should read 90")

        XCTAssertTrue(control("Rotate").waitForExistence(timeout: 5))
        control("Rotate").doubleTap()
        XCTAssertTrue(wait(for: control("Rotation"), toHave: "value == '0'", timeout: 5), "a double tap on the knob should stand it upright")
    }

    func testATurnedDrawingIsDrawnWhereItIs() {
        openNewDesign()
        choosePaletteTool("Pen")
        stroke(CGPoint(x: 300, y: 420), CGPoint(x: 560, y: 420))
        control("Draw").tap()
        point(CGPoint(x: 430, y: 420)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Drawing'", timeout: 5), "tapping the stroke should select the drawing")
        XCTAssertTrue(showsInk(near: CGPoint(x: 540, y: 420)), "the stroke should be drawn where it was drawn")

        control("Format").tap()
        setRotation(to: "90")
        XCTAssertTrue(showsInk(near: CGPoint(x: 430, y: 310)), "turned a quarter, the stroke should rise above its centre")
        XCTAssertFalse(showsInk(near: CGPoint(x: 540, y: 420)), "and no longer reach its old end")
        attach("rotation-turned-drawing")
    }

    func testAGroupHasAFormatPanelOfItsOwn() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        let lower = CGPoint(x: centre.x, y: centre.y + 120)
        let empty = emptyCanvasPoint

        addButtonFromTheLibrary()
        stroke(centre, lower)
        addButtonFromTheLibrary()
        point(lower).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "a tap on the first button should add it")
        control("Group").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Group · '", timeout: 5), "Group should select the new group")
        let size = selectionSize

        control("Format selection").tap()
        XCTAssertNotNil(panelControl("Fill colour"), "the group's panel should have its members' fill")
        XCTAssertNotNil(panelControl("Ungroup"))
        panelControl("Lock")?.tap()
        XCTAssertNotNil(panelControl("Unlock"), "locked from the panel, the panel should offer to unlock it")
        attach("group-format-locked")

        point(centre).doubleTap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "NOT (value BEGINSWITH 'Group') AND value MATCHES '[0-9]+ × [0-9]+'", timeout: 5), "a double-tap should go into the group")
        showFormatPanel(with: "Unlock")
        XCTAssertNotNil(panelControl("Unlock"), "a member of a locked group should show it is locked")
        XCTAssertNil(panelControl("Lock", timeout: 1))
        attach("group-format-member-locked")
        panelControl("Unlock")?.tap()
        XCTAssertNotNil(panelControl("Lock"), "Unlock on the member should unlock the group that held it")

        point(empty).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement))
        _ = waitForFormatPanelToClose(timeout: 2)
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Group · '", timeout: 5), "a tap on a member should pick its group")
        showFormatPanel(with: "Ungroup", afterDeselecting: true)
        control("W").tap()
        let typing = app.textFields["W"]
        XCTAssertTrue(typing.waitForExistence(timeout: 5), "tapping the W field should let it be typed in")
        typing.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "\(Int(size.width) * 2)")
        usleep(500_000)
        XCTAssertEqual(selectionSize.width, size.width, accuracy: 1, "the group shouldn't change as W is typed")
        XCTAssertEqual(selectionSize.height, size.height, accuracy: 1)
        typing.typeText("\n")
        for _ in 0..<20 where abs(selectionSize.height - size.height * 2) > 2 { usleep(150_000) }
        XCTAssertEqual(selectionSize.width, size.width * 2, accuracy: 2, "W should double the group's width")
        XCTAssertEqual(selectionSize.height, size.height * 2, accuracy: 2, "and its height with it")
        attach("group-format-doubled")

        panelControl("Duplicate")?.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Group · '", timeout: 5), "the copy should be selected")
        panelControl("Delete")?.tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement))
        _ = waitForFormatPanelToClose(timeout: 2)
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Group · '", timeout: 5), "the copy's members should have gone with it")

        showFormatPanel(with: "Delete", afterDeselecting: true)
        panelControl("Delete")?.tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement))
        _ = waitForFormatPanelToClose(timeout: 2)
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Screen 1'", timeout: 5), "the group's members should have gone with it")
    }

    func testAButtonsStyleIsSetFromTheFormatPanel() {
        _ = addAButtonAndOpenTheFormatPanel()
        let bordered = app.buttons["Bordered"]
        XCTAssertTrue(bordered.waitForExistence(timeout: 5), "the format panel should offer the button's style")
        bordered.tap()
        showTheCode()
        let stroke = app.staticTexts.matching(labelContaining("strokeBorder(")).firstMatch
        XCTAssertTrue(stroke.waitForExistence(timeout: 5), "a bordered button's code should stroke its border")

        let plain = app.buttons["Plain"]
        let codeCovered = !(plain.exists && plain.isHittable)
        if codeCovered { control("Format").tap() }
        XCTAssertTrue(plain.waitForExistence(timeout: 5), "the format panel should offer Plain")
        plain.tap()
        if codeCovered { showTheCode() }
        XCTAssertTrue(waitForDisappearance(of: stroke), "a plain button's code should stroke nothing")
    }

    func testASegmentedControlIsEditedFromTheFormatPanel() {
        addAButtonAndOpenTheFormatPanel("segmented control")
        let fields = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Segment '"))
        XCTAssertTrue(app.textFields["Segment 1"].waitForExistence(timeout: 5), "the format panel should list the segments")
        XCTAssertEqual(fields.count, 3, "a new segmented control has three segments")

        let add = app.buttons["Add segment"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), "the segments should have an Add button")
        add.tap()
        XCTAssertTrue(app.textFields["Segment 4"].waitForExistence(timeout: 5), "Add should add a fourth segment")
        XCTAssertEqual(fields.count, 4)
        XCTAssertEqual(app.textFields["Segment 4"].value as? String, "Option 4")

        let selected = app.buttons["Selected"]
        XCTAssertTrue(selected.waitForExistence(timeout: 5), "the format panel should offer which segment is chosen")
        selected.tap()
        let option = app.buttons["Option 4"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "the menu should list the new segment")
        option.tap()

        showTheCode()
        let tag = app.staticTexts.matching(labelContaining(#"Text("Option 4").tag(3)"#)).firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout: 5), "the code should write the new segment")
        let chosen = app.staticTexts.matching(labelContaining("selection: .constant(3)")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 5), "the code should choose the new segment")
    }

    func testAListRowsSymbolIsChosenWithTheIconSearch() {
        addAButtonAndOpenTheFormatPanel("list row")
        let search = app.searchFields["Symbol"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the format panel should search for the row's symbol")
        search.tap()
        search.typeText("bell")
        let bell = app.buttons["bell"].firstMatch
        XCTAssertTrue(bell.waitForExistence(timeout: 5), "the search should find the bell")
        bell.tap()

        showTheCode()
        let symbol = app.staticTexts.matching(labelContaining(#"systemImage: "bell""#)).firstMatch
        XCTAssertTrue(symbol.waitForExistence(timeout: 5), "the code should write the row's symbol")
    }

    func testAThingIsPinnedToTheBottomFromTheFormatPanel() {
        _ = addAButtonAndOpenTheFormatPanel()
        setPinnedToTheBottom(true)
        XCTAssertTrue(wait(for: control("Y"), toHave: "enabled == false", timeout: 5), "a pinned thing's Y should be the rules'")
        showTheCode()
        let inset = app.staticTexts.matching(labelContaining("safeAreaInset(edge: .bottom")).firstMatch
        XCTAssertTrue(inset.waitForExistence(timeout: 5), "a pinned button's code should hold it in a bottom inset")

        let toggle = app.switches["Pin to bottom"]
        let codeCovered = !(toggle.exists && toggle.isHittable)
        if codeCovered { control("Format").tap() }
        setPinnedToTheBottom(false)
        if codeCovered { showTheCode() }
        XCTAssertTrue(waitForDisappearance(of: inset), "an unpinned button's code should have no bottom inset")
    }

    func testASecondTabBarFromTheLibrarySelectsTheFirst() {
        addAButtonAndOpenTheFormatPanel("tab bar")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '353 × 56'", timeout: 5), "a new tab bar should be 353 × 56")

        addFromMenu("Library")
        let search = app.textFields["Search the library"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the library should open again")
        search.tap()
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "tab bar")
        let component = app.buttons["Tab Bar"].firstMatch
        XCTAssertTrue(component.waitForExistence(timeout: 5))
        component.tap()
        let said = app.staticTexts["Screen 1 already has a tab bar; change its items instead."]
        XCTAssertTrue(said.waitForExistence(timeout: 5), "a second tab bar should be refused, saying why")
        app.alerts.buttons["OK"].firstMatch.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '353 × 56'", timeout: 5), "the first tab bar should be selected")

        if layerRow("Tab Bar") == nil { control("Layers").tap() }
        XCTAssertTrue(waitForLayers { self.layerRow("Tab Bar") != nil }, "the Layers panel should list the tab bar")
        XCTAssertNil(layerRow("Tab Bar", index: 1), "the Layers panel should list one tab bar")
    }

    func testAnImagesAspectIsSetFromTheFormatPanel() {
        _ = addAButtonAndOpenTheFormatPanel("image")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '333 × 120'", timeout: 5), "a new image should be 333 × 120")
        attach("image-format-panel")
        chooseAspect("16:9")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '333 × 187'", timeout: 5), "a 16:9 image 333 wide should be 187 tall")
        chooseAspect("Square")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '333 × 333'", timeout: 5), "a square image should be as tall as it is wide")
        XCTAssertTrue(wait(for: control("H"), toHave: "enabled == false", timeout: 5), "an image that keeps a shape should have no height of its own")
    }

    private func chooseAspect(_ name: String) {
        let menu = app.buttons["Aspect"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "the format panel should offer the image's aspect")
        menu.tap()
        let choice = app.buttons[name].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
    }

    func testATwoFingerSwipeAdjustsTheNumberUnderThePointer() throws {
        try XCTSkipUnless(XCUIDevice.shared.supportsPointerInteraction)
        _ = addAButtonAndOpenTheFormatPanel()
        let opacity = control("Opacity")
        XCTAssertTrue(wait(for: opacity, toHave: "value == '100'", timeout: 5))
        opacity.hover()
        opacity.scroll(byDeltaX: 120, deltaY: 0)
        XCTAssertTrue(wait(for: opacity, toHave: "value != '100'", timeout: 5), "a sideways swipe over the number should change it")
        attach("swiped-opacity")
    }

    private func setPinnedToTheBottom(_ isOn: Bool) {
        let toggle = app.switches["Pin to bottom"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "the format panel should offer Pin to bottom")
        if ((toggle.value as? String) == "1") != isOn {
            let knob = toggle.switches.firstMatch
            (knob.exists ? knob : toggle).tap()
        }
        XCTAssertTrue(wait(for: toggle, toHave: "value == '\(isOn ? 1 : 0)'", timeout: 5))
    }

    private func showTheCode() {
        let code = app.buttons["Code"]
        if !code.exists { control("Layers").tap() }
        XCTAssertTrue(code.waitForExistence(timeout: 5), "the Layers panel should offer the code")
        code.tap()
    }

    func testATypedFormatNumberIsAppliedWhenTheCanvasIsTapped() {
        let button = addAButtonAndOpenTheFormatPanel()
        let wider = Int(button.size.width) + 40
        control("W").tap()
        let typing = app.textFields["W"]
        XCTAssertTrue(typing.waitForExistence(timeout: 5), "tapping the W field should let it be typed in")
        typing.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "\(wider)")

        let window = app.windows.firstMatch.frame
        point(CGPoint(x: 120, y: window.height * 0.3)).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "a tap on empty canvas should clear the selection")
        if !waitForFormatPanelToClose(timeout: 5) { XCTContext.runActivity(named: "the Format panel was still open 5 s after a deselect") { _ in } }

        point(button.centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value MATCHES '[0-9]+ × [0-9]+'", timeout: 5))
        XCTAssertEqual(selectionSize.width, Double(wider), accuracy: 2, "the typed width should have been applied")
    }

    func testLayersPanelRowsDragIntoAndOutOfGroups() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        let lower = CGPoint(x: centre.x, y: centre.y + 120)

        addButtonFromTheLibrary()
        stroke(centre, lower)
        addButtonFromTheLibrary()
        point(lower).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5))
        control("Group").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Group · '", timeout: 5))
        addFromMenu("Library")
        let search = app.textFields["Search the library"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("heart fill")
        let heart = app.buttons["heart.fill"]
        XCTAssertTrue(heart.waitForExistence(timeout: 5))
        heart.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '44 × 44'", timeout: 5))
        control("Layers").tap()
        XCTAssertNotNil(layerRow("Symbol"), "the symbol should be listed")
        XCTAssertNotNil(layerRow("Group"), "the group should be listed")
        attach("layers-drag-start")

        XCTAssertTrue(layerOrder(["Symbol", "Group"]), "the symbol should start above the group")
        dragRow("Symbol", onto: "Group")
        let chevron = app.buttons.matching(NSPredicate(format: "label == 'Contents' AND value == 'Collapsed' AND enabled == true")).firstMatch
        if chevron.waitForExistence(timeout: 2) { chevron.tap() }
        XCTAssertTrue(waitForLayers { self.layerOrder(["Group", "Symbol", "Button", "Button"]) }, "a row dropped on a closed group's row should go inside, at the top; it landed at the top of the group")
        attach("layers-drag-into-group")

        dragRow("Symbol", onto: "Button", index: 1, dy: 18)
        XCTAssertTrue(waitForLayers { self.layerOrder(["Group", "Button", "Button", "Symbol"]) }, "a row dropped below the last one in a group should go to its back")
        attach("layers-drag-within-group")

        dragRow("Symbol", onto: "Group", dy: -14)
        XCTAssertTrue(waitForLayers { self.layerOrder(["Symbol", "Group"]) && self.layerRow("Button") == nil }, "a row dropped above a group's row should leave the group, which closes with nothing selected in it")
        attach("layers-drag-out-of-group")

        let row = layerRow("Group")!
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(
            forDuration: 0.05, thenDragTo: row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: -2))
        )
        XCTAssertTrue(layerOrder(["Symbol", "Group"]), "a quick swipe shouldn't reorder rows")
    }

    func testTapsAddToTheSelectionAndEmptySpaceClearsIt() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        let first = CGPoint(x: centre.x - 220, y: centre.y - 200)
        let second = centre
        let third = CGPoint(x: centre.x + 220, y: centre.y + 150)

        addFromMenu("Text")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5))
        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5))
        stroke(centre, first)
        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()
        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        stroke(centre, third)
        clearSelection()

        for place in [first, second, third] { point(place).tap() }
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '3 items'", timeout: 5), "a tap on each thing should add it to the selection")
        attach("taps-added-three")

        point(third).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "a tap on a selected thing should take it out")

        point(emptyCanvasPoint).tap()
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "a tap on empty canvas should clear the selection")
    }

    func testGroupingFromThePopoverAndGoingInWithADoubleTap() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        let other = CGPoint(x: centre.x, y: centre.y + 200)

        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        stroke(centre, other)
        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()

        point(centre).tap()
        point(other).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5))
        control("Group").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Group'", timeout: 5), "Group should select the new group")
        control("Layers").tap()
        XCTAssertNotNil(layerRow("Group"), "the Layers panel should list the group")
        attach("grouped-notes")
        control("Layers").tap()

        clearSelection()
        point(centre).press(forDuration: 0.02)
        point(centre).press(forDuration: 0.02)
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5), "a double-tap should select the note in the group, not \(String(describing: selectionElement.value))")

        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Group'", timeout: 5))
        control("Ungroup").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "Ungroup should leave the two notes selected")
    }

    func testTheGroupMenuPutsOneThingInACard() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        let other = CGPoint(x: centre.x, y: centre.y + 200)

        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        stroke(centre, other)
        for _ in 0..<3 where !control("Unlock").exists {
            control("Lock").tap()
            _ = control("Unlock").waitForExistence(timeout: 3)
        }
        XCTAssertTrue(control("Unlock").exists, "the note should lock")

        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))

        XCTAssertTrue(control("Group").waitForExistence(timeout: 5), "one thing should be offered Group")
        usleep(600_000)
        let known = ["Edit text", "Format selection", "Duplicate", "Lock", "Arrange", "Delete selection"]
            .map(control).filter(\.exists).map(\.frame)
        XCTAssertGreaterThanOrEqual(known.count, 5, "the bar should have the icons it had")
        XCTAssertTrue(zip(known, known.dropFirst()).allSatisfy { $0.maxX <= $1.minX }, "the icons should keep their order")
        if let first = known.first, let last = known.last {
            XCTAssertGreaterThanOrEqual(control("Group").frame.minX, last.maxX, "Group should come after every icon that was there")
            XCTAssertEqual((first.minX + last.maxX) / 2, control("Rotate").frame.midX, accuracy: 1.5,
                           "the icons that were there should stay centred over the note, where they were")
        }
        openGroupMenu()
        XCTAssertFalse(app.buttons["Row"].isEnabled, "one thing can't be a row")
        app.buttons["Card"].tap()
        XCTAssertTrue(control("Ungroup").waitForExistence(timeout: 5), "Card should wrap the note and select the card")

        clearSelection()
        point(other).tap()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5))
        openGroupMenu()
        XCTAssertFalse(app.buttons["Row"].isEnabled, "with the locked note left out there is one thing to group")
        XCTAssertTrue(app.buttons["Card"].isEnabled)
    }

    private func openGroupMenu() {
        for _ in 0..<3 where !app.buttons["Card"].exists {
            control("Group").tap()
            _ = app.buttons["Card"].waitForExistence(timeout: 6)
        }
        XCTAssertTrue(app.buttons["Card"].exists, "a tap on Group should open its menu")
    }

    func testArrangeMenuSendsToBack() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))

        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()
        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        for _ in 0..<3 where layerRow("Sticky Note") == nil {
            control("Layers").tap()
            _ = app.buttons["Sticky Note"].waitForExistence(timeout: 6)
        }
        XCTAssertTrue(waitForLayers { self.layerOrder(["Sticky Note", "Sticky Note"]) }, "both notes should be listed")
        XCTAssertTrue(layerRow("Sticky Note", index: 0)?.isSelected == true, "the note added last should be in front, and selected")
        attach("arrange-before")

        for _ in 0..<3 where !app.buttons["Send to Back"].exists {
            control("Arrange").tap()
            _ = app.buttons["Send to Back"].waitForExistence(timeout: 6)
        }
        let back = app.buttons["Send to Back"]
        XCTAssertTrue(back.exists, "the Arrange menu should offer Send to Back")
        back.tap()
        XCTAssertTrue(waitForLayers { self.layerRow("Sticky Note", index: 1)?.isSelected == true }, "the note, sent to the back, should be listed below the other")
        XCTAssertTrue(layerRow("Sticky Note", index: 0)?.isSelected == false)
        attach("arrange-after")
    }

    func testACustomSizeBecomesTheScreensDevice() {
        openNewDesign()
        box(sketch)
        convert()
        let label = app.staticTexts["Screen 1"]
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        control("Draw").tap()
        point(CGPoint(x: label.frame.minX + 100, y: label.frame.maxY + 250)).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Screen 1 · 393'", timeout: 5), "tapping a frame should select it")

        showFormatPanel(with: "Device")
        panelControl("Device")?.tap()
        let customSize = app.buttons["Custom Size…"]
        XCTAssertTrue(customSize.waitForExistence(timeout: 5), "the device picker should offer a custom size")
        customSize.tap()
        XCTAssertTrue(app.navigationBars["New Device"].waitForExistence(timeout: 5), "Custom Size… should open the device sheet")
        setNumber("Width", to: "300")
        setNumber("Height", to: "500")
        app.navigationBars["New Device"].buttons["Save"].tap()

        XCTAssertTrue(waitForDisappearance(of: app.navigationBars["New Device"]), "Save should close the sheet")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == 'Screen 1 · 300 × 500'", timeout: 5), "the screen should take the new size")
    }

    func testGroupAsRowFromThePopoverMenu() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        let other = CGPoint(x: centre.x, y: centre.y + 200)

        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        stroke(centre, other)
        control("Add Sticky Note").tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '150 × 150'", timeout: 5))
        clearSelection()

        point(centre).tap()
        point(other).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5))
        control("Group").press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["Row"].waitForExistence(timeout: 5), "a hold on Group should offer Row")
        app.buttons["Row"].tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Row'", timeout: 5), "Row should select the new row, not \(String(describing: selectionElement.value))")
        control("Layers").tap()
        XCTAssertNotNil(layerRow("Row"), "the Layers panel should list the row")
    }

    func testTheFirstMilestoneACardAndAGridSeenInLayersAndExported() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let places = [onScreen((120, 200)), onScreen((120, 240)), onScreen((110, 400)), onScreen((290, 400))]
        for place in places { addText(movedTo: place) }
        attach("milestone-four-texts")

        clearSelection()
        tapEach(places[0], onScreen((190, 240)))
        groupAs("Card")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Card'", timeout: 5), "Card should select the new card, not \(String(describing: selectionElement.value))")

        clearSelection()
        tapEach(places[2], places[3])
        groupAs("Grid")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Grid'", timeout: 5), "Grid should select the new grid, not \(String(describing: selectionElement.value))")
        attach("milestone-card-and-grid")

        control("Layers").tap()
        XCTAssertTrue(waitForLayers { self.layerRow("Card") != nil }, "the Layers panel should list the card")
        XCTAssertNotNil(layerRow("Grid"), "the Layers panel should list the grid")
        app.buttons["Code"].tap()
        XCTAssertTrue(app.staticTexts.matching(labelContaining("Grid(")).firstMatch.waitForExistence(timeout: 5), "the code should lay the grid out with Grid")
        XCTAssertTrue(app.staticTexts.matching(labelContaining(".background(.background.secondary")).firstMatch.exists, "the code should give the card its background")
        attach("milestone-code")
    }

    func testASketchedCardAndGridExportAGridAndACard() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10), "the box should become a screen")

        zigzag(140, 120, 110, 30, humps: 3)
        convert()
        XCTAssertTrue(textIsRead(over: CGRect(x: 140, y: 120, width: 110, height: 30)), "the first zigzag should become a text")
        zigzag(30, 170, 330, 34, humps: 4)
        convert()
        XCTAssertTrue(textIsRead(over: CGRect(x: 30, y: 170, width: 330, height: 34)), "the second zigzag should become a text")
        attach("sketched-milestone-two-texts")

        box(CGRect(origin: onScreen((10, 100)), size: CGSize(width: 373 * screenScale, height: 130 * screenScale)))
        convert()
        attach("sketched-milestone-card")

        for (x, y) in [(40, 300), (213, 300), (40, 452), (213, 452)] as [(CGFloat, CGFloat)] {
            crossedBox(x, y, 140, 120)
        }
        convert()
        attach("sketched-milestone-card-and-grid")

        control("Layers").tap()
        XCTAssertTrue(waitForLayers { self.layerRow("Card") != nil }, "the Layers panel should list the card")
        XCTAssertNotNil(layerRow("Grid"), "the Layers panel should list the grid")
        app.buttons["Code"].tap()
        XCTAssertTrue(app.staticTexts.matching(labelContaining("Grid(")).firstMatch.waitForExistence(timeout: 5), "the code should lay the grid out with Grid")
        XCTAssertTrue(app.staticTexts.matching(labelContaining(".background(.background.secondary")).firstMatch.exists, "the code should give the card its background")
        attach("sketched-milestone-code")
    }

    func testDraggingAThingInAColumnReordersItWhenRowsAndColumnsAreKept() {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        let text = onScreen((200, 200)), heart = onScreen((200, 300))

        addText(movedTo: text)
        addFromMenu("Library")
        let search = app.textFields["Search the library"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("heart fill")
        let symbol = app.buttons["heart.fill"]
        XCTAssertTrue(symbol.waitForExistence(timeout: 5))
        symbol.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '44 × 44'", timeout: 5))
        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '44 × 44'", timeout: 5))
        stroke(centre, heart)

        clearSelection()
        point(text).tap()
        point(heart).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5))
        groupAs("Column")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH 'Column'", timeout: 5), "Column should select the new column, not \(String(describing: selectionElement.value))")
        attach("column-made")

        clearSelection()
        control("Board title").tap()
        app.buttons["Canvas"].tap()
        let keeps = app.switches["Keep Rows and Columns"]
        XCTAssertTrue(keeps.waitForExistence(timeout: 5))
        (keeps.switches.firstMatch.exists ? keeps.switches.firstMatch : keeps).tap()
        attach("canvas-settings")
        closeMenu()
        for _ in 0..<3 where !wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 3) {
            clearSelection()
            point(text).press(forDuration: 0.02)
            point(text).press(forDuration: 0.02)
        }
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5), "two quick presses should select the text in the column, not \(String(describing: selectionElement.value))")
        stroke(text, onScreen((200, 280)))
        attach("column-reordered")

        control("Layers").tap()
        XCTAssertTrue(waitForLayers { self.layerRow("Symbol") != nil && self.layerRow("Text") != nil }, "the column's rows should be listed")
        guard let symbolRow = layerRow("Symbol"), let textRow = layerRow("Text") else { return }
        XCTAssertLessThan(symbolRow.frame.minY, textRow.frame.minY, "the text, dropped after the symbol, should be listed below it")
    }

    private func addText(movedTo place: CGPoint) {
        let window = app.windows.firstMatch.frame
        let centre = CGPoint(x: window.midX, y: window.midY)
        addFromMenu("Text")
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5), "a new text should be selected")
        clearSelection()
        point(centre).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5), "a tap should pick the new text")
        stroke(centre, place)
    }

    private func tapEach(_ first: CGPoint, _ second: CGPoint) {
        point(first).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value == '200 × 24'", timeout: 5), "a tap should pick the text")
        point(second).tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value BEGINSWITH '2 items'", timeout: 5), "a tap on each text should add it, not \(String(describing: selectionElement.value))")
    }

    private func groupAs(_ shape: String) {
        control("Group").press(forDuration: 1.0)
        XCTAssertTrue(app.buttons[shape].waitForExistence(timeout: 5), "a hold on Group should offer \(shape)")
        app.buttons[shape].tap()
    }

    private func clearSelection() {
        let empty = emptyCanvasPoint
        for _ in 0..<4 where selectionElement.exists {
            point(empty).tap()
            usleep(500_000)
        }
        XCTAssertTrue(waitForDisappearance(of: selectionElement), "empty canvas should clear the selection")
    }

    private func layerRow(_ label: String, index: Int = 0) -> XCUIElement? {
        let rows = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
            .filter { $0.exists && $0.frame.minX < 340 && $0.frame.width > 80 }
            .sorted { $0.frame.minY < $1.frame.minY }
        return index < rows.count ? rows[index] : nil
    }

    private func layerOrder(_ labels: [String]) -> Bool {
        var last: CGFloat = -1
        var seen: [String: Int] = [:]
        for label in labels {
            let n = seen[label, default: 0]
            seen[label] = n + 1
            guard let row = layerRow(label, index: n), row.frame.minY > last else { return false }
            last = row.frame.minY
        }
        return true
    }

    private func waitForLayers(_ condition: () -> Bool) -> Bool {
        for _ in 0..<20 {
            if condition() { return true }
            usleep(250_000)
        }
        return false
    }

    private func dragRow(_ label: String, onto target: String, index: Int = 0, dy: CGFloat = 0) {
        guard let from = layerRow(label), let to = layerRow(target, index: index) else { XCTFail("rows \(label), \(target) should be listed")
return }
        from.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.8, thenDragTo: to.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).withOffset(CGVector(dx: 0, dy: dy)))
        usleep(800_000)
        attach("layers-after-dragging-\(label)")
    }

    private func addButtonFromTheLibrary() {
        addFromMenu("Library")
        let search = app.textFields["Search the library"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the library should open")
        let component = app.buttons["Button"].firstMatch
        if !component.exists {
            search.tap()
            search.typeText("button")
        }
        XCTAssertTrue(component.waitForExistence(timeout: 5))
        component.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value MATCHES '[0-9]+ × [0-9]+'", timeout: 5), "the new button should be selected")
    }

    private var formatPanel: XCUIElement { app.descendants(matching: .any)["Format panel"] }

    private var isFormatPanelOpen: Bool {
        formatPanel.exists && formatPanel.frame.width > 200
    }

    private func waitForFormatPanelToClose(timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isFormatPanelOpen { return true }
            usleep(100_000)
        }
        return false
    }

    private func showFormatPanel(with label: String, afterDeselecting: Bool = false) {
        if afterDeselecting {
            _ = waitForFormatPanelToClose(timeout: 5)
            control("Format").tap()
        } else if !isFormatPanelOpen {
            control("Format").tap()
        }
        for _ in 0..<2 {
            if panelControl(label, timeout: 6) != nil { return }
            if !isFormatPanelOpen { control("Format").tap() }
        }
        XCTFail("the Format panel should open with \(label)")
    }

    private var emptyCanvasPoint: CGPoint {
        CGPoint(x: 120, y: app.windows.firstMatch.frame.midY)
    }

    private func panelControl(_ label: String, timeout: TimeInterval = 5) -> XCUIElement? {
        let edge = app.windows.firstMatch.frame.maxX - 340
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let matches = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
            if let found = matches.first(where: { $0.exists && $0.isHittable && $0.frame.minX > edge }) { return found }
            usleep(200_000)
        } while Date() < deadline
        return nil
    }

    private func setNumber(_ label: String, to value: String) {
        for _ in 0..<3 {
            let field = control(label)
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            let typing = app.textFields[label]
            XCTAssertTrue(typing.waitForExistence(timeout: 5), "tapping the \(label) field should let it be typed in")
            typing.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + value + "\n")
            if wait(for: control(label), toHave: "value == '\(value)'", timeout: 4) { return }
        }
        XCTFail("the field should read \(value), not \(String(describing: control(label).value))")
    }

    @discardableResult
    private func addAButtonAndOpenTheFormatPanel(_ name: String = "button") -> (centre: CGPoint, size: CGSize, value: String) {
        openNewDesign()
        box(sketch)
        convert()
        XCTAssertTrue(app.staticTexts["Screen 1"].waitForExistence(timeout: 10))
        addFromMenu("Library")
        let search = app.textFields["Search the library"]
        XCTAssertTrue(search.waitForExistence(timeout: 5), "the library should open")
        search.tap()
        search.typeText(name)
        let component = app.buttons[name.capitalized].firstMatch
        XCTAssertTrue(component.waitForExistence(timeout: 5))
        component.tap()
        XCTAssertTrue(wait(for: selectionElement, toHave: "value MATCHES '[0-9]+ × [0-9]+'", timeout: 5), "the new \(name) should be selected")
        let size = selectionSize
        let value = selectionElement.value as? String ?? ""
        if !control("Rotation").exists { control("Format").tap() }
        XCTAssertTrue(control("Rotation").waitForExistence(timeout: 5), "the format panel should have a Rotation field")
        let window = app.windows.firstMatch.frame
        return (CGPoint(x: window.midX, y: window.midY), size, value)
    }

    private func setRotation(to degrees: String) {
        for _ in 0..<3 {
            let field = control("Rotation")
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            let typing = app.textFields["Rotation"]
            XCTAssertTrue(typing.waitForExistence(timeout: 5), "tapping the Rotation field should let it be typed in")
            typing.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + degrees + "\n")
            if wait(for: control("Rotation"), toHave: "value == '\(degrees)'", timeout: 4) { return }
        }
        XCTFail("the field should read \(degrees), not \(String(describing: control("Rotation").value))")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openNewDesign() {
        app.launch()
        XCTAssertTrue(app.buttons["Browse"].firstMatch.waitForExistence(timeout: 45), "the document browser should appear at launch")

        let buttons = app.buttons.matching(NSPredicate(format: "label == %@", "New Design"))
        sleep(2)
        var newDesign: XCUIElement?
        for _ in 0..<30 where newDesign == nil {
            newDesign = (0..<buttons.count).map(buttons.element(boundBy:)).first { $0.exists && $0.isHittable }
            if newDesign == nil { usleep(300_000) }
        }
        XCTAssertNotNil(newDesign, "the launch screen should offer a new design")
        newDesign?.tap()

        XCTAssertTrue(control("Draw").waitForExistence(timeout: 20), "creating a design should open its canvas")
        XCTAssertTrue(app.buttons["Magic Pen"].waitForExistence(timeout: 10), "a design should open with the Magic Pen in hand")

        let window = app.windows.firstMatch.frame
        sketch = CGRect(x: window.midX - 130, y: 124, width: 260, height: 560)
    }

    private func choosePaletteTool(_ name: String) {
        let tool = app.buttons[name].firstMatch
        if !tool.exists { app.buttons["Magic Pen"].firstMatch.tap() }
        XCTAssertTrue(tool.waitForExistence(timeout: 5), "the palette should offer \(name)")
        tool.tap()
    }

    private func onScreen(_ local: (CGFloat, CGFloat)) -> CGPoint {
        CGPoint(x: screenOrigin.x + local.0 * screenScale, y: screenOrigin.y + local.1 * screenScale)
    }

    private func point(_ location: CGPoint) -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: location.x, dy: location.y))
    }

    private func stroke(_ start: CGPoint, _ end: CGPoint) {
        point(start).press(forDuration: 0.05, thenDragTo: point(end), withVelocity: .fast, thenHoldForDuration: 0.05)
    }

    private func box(_ rect: CGRect) {
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
        ]
        for index in corners.indices { stroke(corners[index], corners[(index + 1) % 4]) }
    }

    private func zigzag() {
        let points: [(CGFloat, CGFloat)] = [(150, 132), (170, 104), (190, 132), (210, 104), (230, 132)]
        for (start, end) in zip(points, points.dropFirst()) { stroke(onScreen(start), onScreen(end)) }
    }

    private func zigzag(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, humps: Int) {
        let peaks = (0..<(2 * humps)).map { index -> (CGFloat, CGFloat) in
            (x + width * CGFloat(2 * index + 1) / CGFloat(4 * humps), index.isMultiple(of: 2) ? y : y + height)
        }
        let points = [(x, y + height / 2)] + peaks + [(x + width, y + height / 2)]
        for (start, end) in zip(points, points.dropFirst()) { stroke(onScreen(start), onScreen(end)) }
    }

    private func textIsRead(over local: CGRect, timeout: TimeInterval = 10) -> Bool {
        let corner = onScreen((local.minX - 10, local.minY - 10))
        let area = CGRect(origin: corner, size: CGSize(width: (local.width + 20) * screenScale, height: (local.height + 20) * screenScale))
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            let found = app.staticTexts.allElementsBoundByIndex.contains { text in
                text.exists && area.contains(CGPoint(x: text.frame.midX, y: text.frame.midY))
            }
            if found { return true }
            usleep(500_000)
        } while Date() < deadline
        return false
    }

    private func crossedBox(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        box(CGRect(origin: onScreen((x, y)), size: CGSize(width: width * screenScale, height: height * screenScale)))
        let (dx, dy) = (width * 0.14, height * 0.14)
        stroke(onScreen((x + dx, y + dy)), onScreen((x + width - dx, y + height - dy)))
        stroke(onScreen((x + width - dx, y + dy)), onScreen((x + dx, y + height - dy)))
    }

    private func convert() {
        setConvertsAfterAPause(true)
        sleep(2)
        setConvertsAfterAPause(false)
    }

    private func setConvertsAfterAPause(_ isOn: Bool) {
        openMagicPenSettings()
        let toggle = app.switches["Convert After a Pause"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "the board menu should have the conversion setting")
        if ((toggle.value as? String) == "1") != isOn {
            let knob = toggle.switches.firstMatch
            (knob.exists ? knob : toggle).tap()
        }
        closeMenu()
    }

    private func openMagicPenSettings() {
        control("Board title").tap()
        let tab = app.segmentedControls.buttons["Magic Pen"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "the board menu should have a Magic Pen tab")
        tab.tap()
    }

    private func closeMenu() {
        app.otherElements["PopoverDismissRegion"].firstMatch.tap()
        XCTAssertTrue(waitForDisappearance(of: app.segmentedControls.firstMatch))
    }

    private func settles(_ position: @autoclosure () -> CGFloat, at expected: CGFloat, accuracy: CGFloat = 4) -> Bool {
        for _ in 0..<20 where abs(position() - expected) > accuracy { usleep(150_000) }
        return abs(position() - expected) <= accuracy
    }

    private var zoom: String? {
        control("Zoom").value as? String
    }

    private func control(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func addFromMenu(_ item: String) {
        control("Add").tap()
        let choice = app.buttons[item].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "the Add menu should offer \(item)")
        choice.tap()
    }

    private func scrubZoom(by width: CGFloat) {
        let start = control("Zoom").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: width, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    private func addFrame(_ device: String) {
        addFromMenu("Library")
        let tab = app.buttons["Wireframes"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "the library should open")
        tab.tap()
        let frame = app.buttons.matching(labelBeginning(device)).firstMatch
        XCTAssertTrue(frame.waitForExistence(timeout: 5))
        frame.tap()
    }

    private func labelBeginning(_ prefix: String) -> NSPredicate {
        NSPredicate(format: "label BEGINSWITH %@", prefix)
    }

    private func labelContaining(_ text: String) -> NSPredicate {
        NSPredicate(format: "label CONTAINS %@", text)
    }

    private var selectionElement: XCUIElement {
        app.descendants(matching: .any)["Selection"]
    }

    private func showsInk(near place: CGPoint, within reach: CGFloat = 10) -> Bool {
        usleep(600_000)
        let window = app.windows.firstMatch.frame
        guard let picture = XCUIScreen.main.screenshot().image.cgImage else { return false }
        let isUpright = (picture.width > picture.height) == (window.width > window.height)
        let scale = CGFloat(isUpright ? picture.width : picture.height) / window.width
        let area = CGRect(x: place.x - reach, y: place.y - reach, width: reach * 2, height: reach * 2)
        let pixels = isUpright
            ? CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
            : CGRect(x: (window.height - area.maxY) * scale, y: area.minX * scale, width: area.height * scale, height: area.width * scale)
        guard let crop = picture.cropping(to: pixels.integral) else { return false }

        var bytes = [UInt8](repeating: 0, count: crop.width * crop.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: crop.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
            return true
        }
        guard drawn else { return false }
        var dark = 0
        for index in stride(from: 0, to: bytes.count, by: 4) where Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2]) < 200 {
            dark += 1
        }
        return dark >= 12
    }

    private var selectionSize: CGSize {
        guard let value = selectionElement.value as? String, let size = value.components(separatedBy: " · ").last else { return .zero }
        let sides = size.components(separatedBy: " × ").compactMap { Double($0) }
        return sides.count == 2 ? CGSize(width: sides[0], height: sides[1]) : .zero
    }

    private func wait(for element: XCUIElement, toHave condition: String, timeout: TimeInterval = 8) -> Bool {
        let met = expectation(for: NSPredicate(format: condition), evaluatedWith: element)
        return XCTWaiter().wait(for: [met], timeout: timeout) == .completed
    }

    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        wait(for: element, toHave: "exists == false", timeout: timeout)
    }
}
