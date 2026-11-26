import CoreGraphics
import Foundation
import PencilKit
import Testing
@testable import Layer

@Suite("Handles for a call")
@MainActor
struct VoiceHandlesTests {
    @Test func handlesAreStableAndForgiving() {
        let handles = VoiceHandles()
        let (first, second, screen) = (UUID(), UUID(), UUID())
        #expect(handles.handle(forNode: first) == "E1")
        #expect(handles.handle(forNode: second) == "E2")
        #expect(handles.handle(forNode: first) == "E1")
        #expect(handles.handle(forScreen: screen) == "S1")
        #expect(handles.handle(forScreen: screen) == "S1")

        #expect(handles.node("E1") == first)
        #expect(handles.node("e1") == first)
        #expect(handles.node(" E1 ") == first)
        #expect(handles.node("#E1") == first)
        #expect(handles.node("E 2") == second)
        #expect(handles.screen("s1") == screen)

        // One kind's handle is never taken for the other's, and unknown ones are nobody's.
        #expect(handles.node("S1") == nil)
        #expect(handles.screen("E1") == nil)
        #expect(handles.node("E9") == nil)
        #expect(handles.node("the button") == nil)

        // Numbers only go up, so a handle is never handed to something else later.
        #expect(handles.handle(forNode: UUID()) == "E3")
    }
}

@Suite("The canvas as a model is told it")
@MainActor
struct CanvasPictureTests {
    @Test func thePictureListsScreensAndElements() throws {
        let (app, screen) = VoiceFixture.login()
        let button = try #require(app.store.screenLeaves(screen).first { $0.kind == .button })
        app.selection = .element(.init(host: .screen(screen), node: button.id))
        let picture = CanvasPicture.capture(from: app, handles: VoiceHandles())
        #expect(picture.hasScreens)
        let text = picture.text(.full)
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.contains { $0.hasPrefix(#"S1 "Login" 393x852"#) })
        #expect(lines.contains { $0.contains(#"E1 title "Welcome back" x20 y75 w353 h41"#) })
        #expect(lines.contains { $0.contains(#"E2 button "Sign in" x20 y420 w353 h50"#) && $0.contains("[selected]") })
        #expect(lines.contains { $0.contains("E3 image x20 y500 w200 h200") })
        #expect(lines.filter { $0.contains("[selected]") }.count == 1)
    }

    /// Ink is an element like any other in the design, and a board can hold hundreds of
    /// drawings. They are the Pencil's: a model is told nothing of them, so it has no
    /// handle to change one by, and the on-device model's little room isn't spent on them.
    @Test func drawingsAreLeftOutOfWhatAModelIsTold() throws {
        let (app, _) = VoiceFixture.login()
        let points: [PKStrokePoint] = (0...10).map { (step: Int) -> PKStrokePoint in
            let along = CGFloat(100 + step * 6)
            return PKStrokePoint(
                location: CGPoint(x: along, y: along), timeOffset: TimeInterval(step) * 0.01,
                size: CGSize(width: 2, height: 2), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
            )
        }
        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
        app.store.addCanvasNode(try #require(LayerNode.drawing([stroke])), scale: 1)
        #expect(app.store.tree.canvas.count == 1)

        let handles = VoiceHandles()
        let picture = CanvasPicture.capture(from: app, handles: handles)

        #expect(picture.loose.isEmpty)
        #expect(picture.screens.first?.elements.map(\.kind) == ["title", "button", "image"])
        #expect(!picture.text(.full).contains("drawing"))
        // Nothing was given the next handle on the quiet.
        #expect(handles.node("E4") == nil)
    }

    /// With several things selected, "these" are all of them.
    @Test func everythingSelectedIsMarkedSelected() throws {
        let (app, screen) = VoiceFixture.login()
        let elements = app.store.screenLeaves(screen)
        app.selection = .several([
            .element(.init(host: .screen(screen), node: elements[0].id)),
            .element(.init(host: .screen(screen), node: elements[2].id)),
        ])
        let picture = CanvasPicture.capture(from: app, handles: VoiceHandles())
        #expect(picture.screens.first?.elements.map(\.isSelected) == [true, false, true])
    }

    @Test func elementsAreListedFromTheTopWhateverOrderTheyWereMadeIn() throws {
        let (app, screen) = VoiceFixture.login()
        app.store.add(.leaf(.body, frame: CGRect(x: 20, y: 10, width: 353, height: 20), text: "Above it all", tint: Theme.accent),
                      to: .screen(screen))
        let text = CanvasPicture.capture(from: app, handles: VoiceHandles()).text(.full)
        let above = try #require(text.range(of: "Above it all"))
        let title = try #require(text.range(of: "Welcome back"))
        #expect(above.lowerBound < title.lowerBound)
        #expect(text.contains(#"E1 body "Above it all""#))
    }

    @Test func theCompactPictureSummarisesOtherScreens() throws {
        let (app, login) = VoiceFixture.login()
        app.store.addFreeScreen([
            .leaf(.title, frame: CGRect(x: 20, y: 75, width: 353, height: 41), text: "Your profile", tint: Theme.accent),
            .leaf(.button, frame: CGRect(x: 20, y: 420, width: 353, height: 50), text: "Edit profile", tint: Theme.accent),
        ], name: "Profile", origin: CGPoint(x: 4400, y: 4000), scale: 0.6)
        let title = try #require(app.store.screenLeaves(login).first)
        app.selection = .element(.init(host: .screen(login), node: title.id))

        let picture = CanvasPicture.capture(from: app, handles: VoiceHandles())
        let compact = picture.text(.compact)
        #expect(compact.contains(#"E1 title "Welcome back""#))
        let summary = try #require(compact.split(separator: "\n").first { $0.hasPrefix(#"S2 "Profile""#) })
        #expect(summary.hasSuffix("2 elements"))
        #expect(!compact.contains("Edit profile"))
        // In full, nothing is left out.
        #expect(picture.text(.full).contains("Edit profile"))
    }

    /// The pencil points at an element on a screen that isn't the one mostly in view: that
    /// screen is the one told in full, or the model can't see what it was pointed at.
    @Test func theCompactPictureShowsThePointedAtScreenInFull() throws {
        var picture = CanvasPicture()
        picture.screens = [
            .init(handle: "S1", name: "Login", size: CGSize(width: 393, height: 852), visibleShare: 0.9, elements: [
                .init(handle: "E1", kind: "title", text: "Welcome back"),
            ]),
            .init(handle: "S2", name: "Trip", size: CGSize(width: 393, height: 852), visibleShare: 0.1, elements: [
                .init(handle: "E2", kind: "button", text: "Save itinerary", isSelected: true),
            ]),
        ]
        let compact = picture.text(.compact)
        #expect(compact.contains(#"E2 button "Save itinerary""#))
        #expect(!compact.contains("Welcome back"))
        #expect(picture.selectionInWords == #"E2, the button "Save itinerary" on S2"#)
    }

    @Test func aSelectedScreenIsToldByName() {
        var picture = CanvasPicture()
        picture.screens = [.init(handle: "S1", name: "Login", size: CGSize(width: 393, height: 852), isSelected: true)]
        #expect(picture.selectionInWords == #"S1, the screen "Login""#)
        picture.screens[0].isSelected = false
        #expect(picture.selectionInWords == nil)
    }

    @Test func anEmptyCanvasSaysSo() {
        let picture = CanvasPicture.capture(from: AppModel(document: LayerDocument()), handles: VoiceHandles())
        #expect(!picture.hasScreens)
        #expect(picture.text(.full) == "The canvas has no screens yet.")
        #expect(picture.text(.compact) == "The canvas has no screens yet.")
        #expect(CanvasPicture.empty.text(.full) == "The canvas has no screens yet.")
    }

    /// A change for one screen can touch nothing else. The model is told that screen in full
    /// and nothing loose, however much room it has; every other screen gets its one line,
    /// so that "like Profile" still means something.
    @Test func aChangeForOneScreenIsToldThatScreenAndTheOthersByName() throws {
        let (app, _, _) = VoiceFixture.loginAndProfile()
        try #require(app.store.placeLoose(.stickyNote, sketchedAs: CGRect(x: 3000, y: 3000, width: 160, height: 160)) != nil)
        var picture = CanvasPicture.capture(from: app, handles: VoiceHandles())
        #expect(picture.text(.full).contains("Loose on the canvas"))

        picture.scope = "S1"
        let text = picture.text(.full)
        #expect(text.contains(#"E2 button "Sign in""#))
        #expect(text.split(separator: "\n").contains { $0.hasPrefix(#"S2 "Profile" 393x852"#) && $0.hasSuffix(", 1 element") })
        #expect(!text.contains("Your profile"))
        #expect(!text.contains("Loose on the canvas"))
        #expect(picture.text(.compact) == text)
        // And told, last, that nothing else can be changed or made.
        #expect(text.hasSuffix("\n" + CanvasPicture.alone("S1")))
        picture.scope = nil
        #expect(!picture.text(.full).contains("alone"))
    }

    @Test func aScreenIsNamedInWordsByItsHandle() {
        let (app, _, _) = VoiceFixture.loginAndProfile()
        let picture = CanvasPicture.capture(from: app, handles: VoiceHandles())
        #expect(picture.screenInWords("S2") == #"S2, the screen "Profile""#)
        #expect(picture.screenInWords("S9") == nil)
    }

    /// The board of `GroupModelTests.groupItemsAreLeftOutOfWhatIsDrawnExportedAndDescribed`, which this part of it
    /// came from (plan 6, Task 1, F11): B and D grouped on the screen, and the two notes on the canvas.
    @Test func aGroupsMembersAreToldInItsPlace() {
        let board = OrderBoard()
        board.group(board.b, board.d)
        board.group(board.note1, board.note2, named: "N")

        // Voice's picture of the board tells each group by its handle, with its two members under it (plan 6, call 7),
        // and every member once.
        let picture = CanvasPicture.capture(from: board.model, handles: VoiceHandles())
        #expect(picture.screens.first?.elements.count == 4)
        #expect(picture.loose.count == 1)
        let top = picture.screens.flatMap(\.elements) + picture.loose
        let groups = top.filter { $0.kind == ElementKind.group.layerName.lowercased() }
        #expect(groups.map(\.children.count) == [2, 2])
        let told = top + top.flatMap(\.children)
        #expect(told.filter { !$0.isContainer }.count == 7)
        #expect(Set(told.map(\.handle)).count == told.count)
    }
}

@Suite("What a spoken command can do")
@MainActor
struct VoiceToolsTests {
    private struct Bench {
        let app: AppModel
        let screen: TreeScreen.ID
        let handles: VoiceHandles
        let box: VoiceToolbox

        /// The leaf a handle names, on one of the design's screens.
        @MainActor func node(_ handle: String) -> LayerNode? {
            guard let id = handles.node(handle) else { return nil }
            return app.store.tree.screens.flatMap(\.root.leaves).first { $0.id == id }
        }

        /// Its frame in its screen's points.
        @MainActor func frame(_ handle: String) -> CGRect? {
            node(handle).flatMap { app.store.ownFrame($0.id) }
        }
    }

    /// The login design, known to a call: S1 with E1 the title, E2 the button, E3 the image.
    private func bench() -> Bench {
        let (app, screen) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        return Bench(app: app, screen: screen, handles: handles, box: VoiceToolbox(model: app, handles: handles))
    }

    @Test func stylingAppliesLookWords() throws {
        let bench = bench()
        let line = bench.box.styleElement(element: "E2", look: "text blue, bold")
        let button = try #require(bench.node("E2"))
        #expect(button.style.textColor == ColourWords.parse("blue"))
        #expect(button.style.fontWeight == .bold)
        // The element it changed is the one selected, so "it" means that one next.
        #expect(bench.app.selection == .element(.init(host: .screen(bench.screen), node: button.id)))
        #expect(!line.isEmpty)
        #expect(bench.box.lines == [line])
        #expect(bench.box.failures.isEmpty)
    }

    /// What a command is given shows a member locked or hidden as its group is. Written
    /// back whole, a restyle made the group's lock or hide the member's own.
    @Test func restylingAMemberOfAHiddenOrLockedGroupKeepsItsOwnFlags() throws {
        let bench = bench()
        let button = try #require(bench.handles.node("E2"))
        let image = try #require(bench.handles.node("E3"))
        let group = try #require(bench.app.store.wrap([button, image], in: .group, layout: .free))
        bench.app.store.update(group) { $0.isHidden = true }

        _ = bench.box.styleElement(element: "E2", look: "bold")
        #expect(bench.app.store.node(button)?.style.fontWeight == .bold)
        #expect(bench.app.store.node(button)?.isHidden == false)

        bench.app.store.update(group) { $0.isHidden = false; $0.isLocked = true }
        _ = bench.box.styleElement(element: "E3", look: "radius 12")
        #expect(bench.app.store.node(image)?.style.cornerRadius == 12)
        #expect(bench.app.store.node(image)?.isLocked == false)
    }

    /// A model can write "nan" where a number goes. A frame with that in it can't be laid out.
    @Test func aSizeThatIsNotANumberIsRefused() throws {
        let bench = bench()
        let before = bench.app.store.content
        #expect(bench.box.moveElement(element: "E3", x: "nan", y: nil, width: nil, height: nil).hasPrefix("I didn't understand the size"))
        #expect(bench.box.moveElement(element: "E3", x: nil, y: nil, width: "inf", height: nil).hasPrefix("I didn't understand the size"))
        #expect(bench.box.moveElement(element: "E3", x: nil, y: "infinity%", width: nil, height: nil).hasPrefix("I didn't understand the size"))
        #expect(bench.app.store.content == before)
    }

    @Test func resizingAcceptsAShareOfTheScreen() throws {
        let bench = bench()
        _ = bench.box.moveElement(element: "E2", x: nil, y: nil, width: "50%", height: nil)
        var button = try #require(bench.frame("E2"))
        #expect(button == CGRect(x: 20, y: 420, width: 197, height: 50))
        _ = bench.box.moveElement(element: "E2", x: "0", y: "25%", width: "180", height: "44pt")
        button = try #require(bench.frame("E2"))
        #expect(button == CGRect(x: 0, y: 213, width: 180, height: 44))
    }

    @Test func aSizeThatMakesNoSenseChangesNothing() throws {
        let bench = bench()
        let before = bench.app.store.content
        let line = bench.box.moveElement(element: "E2", x: nil, y: nil, width: "wide", height: nil)
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures == [line])
    }

    @Test func aligningCentresOnTheScreen() throws {
        let bench = bench()
        _ = bench.box.alignElement(element: "E3", alignment: "centre")
        // The store keeps positions to whole points, as it does when aligning by hand:
        // a 200-point image on a 393-point screen sits at 97, half a point off true centre.
        #expect(try #require(bench.frame("E3")).minX == 97)
        _ = bench.box.alignElement(element: "E3", alignment: "Right")
        #expect(try #require(bench.frame("E3")).maxX == 393)
        // "Middle" and "centrally" are how people say centred, and mean side to side
        // as "centre" does. Top to bottom has to be asked for.
        _ = bench.box.alignElement(element: "E3", alignment: "middle")
        #expect(try #require(bench.frame("E3")) == CGRect(x: 97, y: 500, width: 200, height: 200))
        _ = bench.box.alignElement(element: "E3", alignment: "left")
        _ = bench.box.alignElement(element: "E3", alignment: "centrally")
        #expect(try #require(bench.frame("E3")).minX == 97)
        _ = bench.box.alignElement(element: "E3", alignment: "vertical centre")
        #expect(try #require(bench.frame("E3")) == CGRect(x: 97, y: 326, width: 200, height: 200))
        let before = bench.app.store.content
        let line = bench.box.alignElement(element: "E3", alignment: "sideways")
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures == [line])
    }

    @Test func settingTextChangesTheWords() throws {
        let bench = bench()
        _ = bench.box.setText(element: "E2", text: "Board the ship")
        #expect(try #require(bench.node("E2")).content.text == "Board the ship")
    }

    /// Measured with the on-device model: asked to change an element's text colour, it
    /// hands the colour over as the element's new words. A colour, in lower case and on
    /// its own, is taken as the colour of the words.
    @Test func aColourGivenAsTheWordsColoursTheWords() throws {
        let bench = bench()
        _ = bench.box.setText(element: "E1", text: "blue")
        var title = try #require(bench.node("E1"))
        #expect(title.content.text == "Welcome back")
        #expect(title.style.textColor == ColourWords.parse("blue"))
        _ = bench.box.setText(element: "E1", text: "text white")
        title = try #require(bench.node("E1"))
        #expect(title.content.text == "Welcome back")
        #expect(title.style.textColor == ColourWords.parse("white"))
        #expect(bench.box.failures.isEmpty)

        // Written as a label would be, it is the label.
        _ = bench.box.setText(element: "E2", text: "Blue")
        #expect(try #require(bench.node("E2")).content.text == "Blue")
        _ = bench.box.setText(element: "E2", text: "blue skies ahead")
        #expect(try #require(bench.node("E2")).content.text == "blue skies ahead")
    }

    @Test func theTextColourHasAnArgumentOfItsOwn() {
        #expect(StyleElementTool.look("bold, 18pt", textColour: "blue") == "bold, 18pt, text blue")
        #expect(StyleElementTool.look(nil, textColour: "white") == "text white")
        #expect(StyleElementTool.look("green", textColour: nil) == "green")
        #expect(StyleElementTool.look(nil, textColour: " ") == "")
    }

    @Test func addingAnElementPutsItBelowTheRest() throws {
        let bench = bench()
        let line = bench.box.addElement(screen: nil, kind: "text field", text: "Email", look: "radius 12")
        let added = try #require(bench.app.store.screenLeaves(bench.screen).last)
        #expect(added.kind == .textField)
        #expect(added.content.text == "Email")
        #expect(added.style.cornerRadius == 12)
        #expect(try #require(bench.app.store.ownFrame(added.id)).minY > 700)
        // The model is told what to call it from now on.
        #expect(line.contains("E4"))
        #expect(bench.handles.node("E4") == added.id)

        let before = bench.app.store.content
        let unknown = bench.box.addElement(screen: "S1", kind: "hologram", text: nil, look: nil)
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures == [unknown])
    }

    @Test func duplicatingAndDeleting() throws {
        let bench = bench()
        let line = bench.box.duplicateElement(element: "E2")
        #expect(bench.app.store.screenLeaves(bench.screen).count == 4)
        #expect(line.contains("E4"))
        #expect(try #require(bench.node("E4")).content.text == "Sign in")
        _ = bench.box.deleteElement(element: "E4", named: "button")
        #expect(bench.app.store.screenLeaves(bench.screen).count == 3)
        // What is gone can't be named again.
        #expect(bench.box.deleteElement(element: "E4", named: "button") == "There is no E4.")
    }

    @Test func renamingAndDeletingAScreen() {
        let bench = bench()
        _ = bench.box.renameScreen(screen: "S1", name: "Sign In")
        #expect(bench.app.store.treeScreen(bench.screen)?.name == "Sign In")
        _ = bench.box.deleteScreen(screen: "S1", named: "sign in screen")
        #expect(bench.app.store.tree.screens.isEmpty)
        #expect(bench.box.deleteScreen(screen: "S1", named: "sign in screen") == "There is no S1.")
    }

    // MARK: Panning

    /// "Move down a bit" has nothing to be shown: it is the view that moves.
    @Test func theViewPansByDirection() throws {
        let down = try #require(VoiceToolbox.pan(named: "down"))
        #expect(down.name == "down")
        #expect(down.shift == CGVector(dx: 0, dy: 0.6))
        #expect(VoiceToolbox.pan(named: "Up a bit")?.shift == CGVector(dx: 0, dy: -0.3))
        #expect(VoiceToolbox.pan(named: "pan left")?.shift == CGVector(dx: -0.6, dy: 0))
        #expect(VoiceToolbox.pan(named: "scroll right a little")?.shift == CGVector(dx: 0.3, dy: 0))
        // A handle, a word that isn't a direction, and a direction that is part of a name.
        #expect(VoiceToolbox.pan(named: "S2") == nil)
        #expect(VoiceToolbox.pan(named: "all") == nil)
        #expect(VoiceToolbox.pan(named: "the left button") == nil)
        // Down by 0.6 of what is in view puts the middle that much lower on the canvas.
        let view = CGRect(x: 100, y: 200, width: 400, height: 600)
        #expect(VoiceToolbox.centre(of: view, panned: down.shift) == CGPoint(x: 300, y: 860))
    }

    @Test func panningChangesNothingInTheDesign() {
        let bench = bench()
        let before = bench.app.store.content
        #expect(bench.box.pan(direction: "down") == "Moved the view down.")
        #expect(bench.box.pan(direction: "Up a bit") == "Moved the view up a little.")
        // A model that asks to be shown a direction is taken to mean the same.
        #expect(bench.box.show(target: "down") == "Moved the view down.")
        #expect(bench.box.show(target: "left a bit") == "Moved the view left a little.")
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures.isEmpty)
    }

    @Test func panningNeedsAWayToGo() {
        let bench = bench()
        #expect(bench.box.pan(direction: "sideways") == "I can move the view up, down, left or right, not “sideways”.")
        #expect(bench.box.failures.count == 1)
    }

    // MARK: Stacking

    /// "Stack them into a column": one under another from the top one down, in the order
    /// they already stand, left edges together and 12 points apart.
    @Test func stackingPutsElementsOneUnderAnother() throws {
        let bench = bench()
        let before = bench.app.store.content
        let undo = try #require(bench.app.store.undoManager)

        let line = bench.box.stackElements(elements: "E3, E1, E2", direction: "column")

        #expect(try #require(bench.frame("E1")) == CGRect(x: 20, y: 75, width: 353, height: 41))
        #expect(try #require(bench.frame("E2")) == CGRect(x: 20, y: 128, width: 353, height: 50))
        #expect(try #require(bench.frame("E3")) == CGRect(x: 20, y: 190, width: 200, height: 200))
        #expect(line == "Stacked 3 elements in a column.")
        #expect(bench.box.failures.isEmpty)
        // All of them are selected afterwards, so that "them" stays them.
        #expect(bench.app.selectedThings.count == 3)
        // And it is one thing to undo.
        undo.undo()
        #expect(bench.app.store.content == before)
        #expect(!undo.canUndo)
    }

    /// Things left on top of one another, as four new images lined up on one line were
    /// on an iPad, come apart in the order they were named.
    @Test func thingsOnTopOfOneAnotherAreStackedInTheOrderNamed() throws {
        let bench = bench()
        _ = bench.box.moveElement(element: "E1", x: nil, y: "300", width: nil, height: nil)
        _ = bench.box.moveElement(element: "E2", x: nil, y: "300", width: nil, height: nil)
        _ = bench.box.stackElements(elements: "E2 E1", direction: "column")
        #expect(try #require(bench.frame("E2")).minY == 300)
        #expect(try #require(bench.frame("E1")).minY == 362)
    }

    @Test func stackingInARowGoesAcrossWithTopsTogether() throws {
        let bench = bench()
        _ = bench.box.moveElement(element: "E2", x: nil, y: nil, width: "100", height: nil)
        _ = bench.box.moveElement(element: "E3", x: nil, y: nil, width: "100", height: "100")
        let line = bench.box.stackElements(elements: "E2, E3", direction: "row")
        #expect(try #require(bench.frame("E2")) == CGRect(x: 20, y: 420, width: 100, height: 50))
        #expect(try #require(bench.frame("E3")) == CGRect(x: 132, y: 420, width: 100, height: 100))
        #expect(line == "Stacked 2 elements in a row.")
    }

    @Test func stackingNeedsSeveralThingsItCanFind() {
        let bench = bench()
        let before = bench.app.store.content
        #expect(bench.box.stackElements(elements: "E1", direction: "column") == "Name two or more elements to stack.")
        #expect(bench.box.stackElements(elements: "E1, E99", direction: "column") == "There is no E99.")
        #expect(bench.box.stackElements(elements: "E1, E2", direction: "pile") == "I can stack in a column or a row, not “pile”.")
        #expect(bench.app.store.content == before)
    }

    // MARK: Devices

    /// On an iPad "an admin dashboard on the MacBook" and "a iPad screen" both made
    /// phone screens: a spoken screen always took the canvas's device.
    @Test func aDeviceIsKnownByWhatItIsCalled() {
        #expect(VoiceToolbox.device(named: "on the MacBook")?.id == "macbook-air")
        #expect(VoiceToolbox.device(named: "MacBook Pro")?.id == "macbook-pro-16")
        #expect(VoiceToolbox.device(named: "Create a iPad screen.")?.id == "ipad")
        #expect(VoiceToolbox.device(named: "iPad mini")?.id == "ipad-mini")
        #expect(VoiceToolbox.device(named: "for the iMac")?.id == "imac")
        #expect(VoiceToolbox.device(named: "an iPhone SE screen")?.id == "iphone-se")
        #expect(VoiceToolbox.device(named: "a phone")?.id == "iphone")
        #expect(VoiceToolbox.device(named: "a login screen") == nil)
        #expect(VoiceToolbox.device(named: "a machine learning dashboard") == nil)
    }

    // MARK: Placing one thing by another

    /// "Move this image below the title": the image goes under it, left edges together,
    /// 12 points apart. Above, left of and right of go the same way.
    @Test func placingPutsOneElementByAnother() throws {
        let bench = bench()
        let line = bench.box.placeElement(element: "E3", relation: "below", target: "E1")
        #expect(try #require(bench.frame("E3")) == CGRect(x: 20, y: 128, width: 200, height: 200))
        #expect(line == "Put the image below the title “Welcome back”.")

        _ = bench.box.placeElement(element: "E3", relation: "above", target: "E2")
        #expect(try #require(bench.frame("E3")) == CGRect(x: 20, y: 208, width: 200, height: 200))
        _ = bench.box.placeElement(element: "E3", relation: "right of", target: "E2")
        #expect(try #require(bench.frame("E3")).origin == CGPoint(x: 385, y: 420))
        _ = bench.box.placeElement(element: "E3", relation: "beside", target: "E2")
        #expect(try #require(bench.frame("E3")).origin == CGPoint(x: 385, y: 420))
        _ = bench.box.placeElement(element: "E3", relation: "left of", target: "E2")
        #expect(try #require(bench.frame("E3")).origin == CGPoint(x: -192, y: 420))
        #expect(bench.box.failures.isEmpty)
    }

    /// Asked for "the image to the top", the on-device model reached for this tool and
    /// named the screen. Next to a screen it is in is an edge of it.
    @Test func placingByAScreenIsAligningToItsEdge() throws {
        let bench = bench()
        #expect(bench.box.placeElement(element: "E3", relation: "above", target: "S1").hasPrefix("Aligned the image to the top"))
        #expect(bench.box.placeElement(element: "E3", relation: "left of", target: "S1").hasPrefix("Aligned the image to the left"))
        #expect(bench.box.failures.isEmpty)
    }

    /// "Move the image to the top" went to this tool, "above the title". Unless something
    /// was said of one thing by another, it is an edge of the screen that was meant.
    @Test func placingNeedsToHaveBeenAskedFor() throws {
        let bench = bench()
        bench.box.spokenCommand = "Move the image to the top"
        #expect(bench.box.placeElement(element: "E3", relation: "above", target: "E1").hasPrefix("Aligned the image to the top"))
        bench.box.spokenCommand = "Move this image below the title."
        #expect(bench.box.placeElement(element: "E3", relation: "below", target: "E1") == "Put the image below the title “Welcome back”.")
        #expect(VoiceToolbox.asksToPlace("put the image next to the button"))
        #expect(VoiceToolbox.asksToPlace("Put it to the left of the title"))
        #expect(!VoiceToolbox.asksToPlace("Put the avatar on the left"))
        #expect(!VoiceToolbox.asksToPlace("move it to the top"))
    }

    /// "Add an image below the title": on an iPad the model could only try to place an
    /// image that wasn't there yet. Adding takes where to put it.
    @Test func anElementIsAddedNextToAnother() throws {
        let bench = bench()
        bench.box.spokenCommand = "Can you add an image below the title?"
        let line = bench.box.addElement(screen: "S1", kind: "image", text: nil, look: nil, relation: "below", target: "E1")
        let added = try #require(bench.app.store.screenLeaves(bench.screen).last)
        #expect(added.kind == .image)
        #expect(bench.app.store.ownFrame(added.id)?.minX == 20)
        #expect(bench.app.store.ownFrame(added.id)?.minY == 128)
        #expect(line.hasPrefix("Added an image as E4."))
        #expect(bench.box.lines.last == "Put the image below the title “Welcome back”.")
        #expect(bench.box.failures.isEmpty)
    }

    @Test func placingNeedsTwoThingsAndAWay() {
        let bench = bench()
        let before = bench.app.store.content
        #expect(bench.box.placeElement(element: "E3", relation: "below", target: "E3").hasPrefix("Name two different elements."))
        #expect(bench.box.placeElement(element: "E3", relation: "inside", target: "E1")
            == "I can put it above, below, left of or right of another, not “inside”.")
        #expect(bench.box.placeElement(element: "E3", relation: "below", target: "E99") == "There is no E99.")
        #expect(bench.app.store.content == before)
    }

    // MARK: Aligning several with one another

    /// "Align the image and the avatar": with two or more named, they line up with one
    /// another, not each with the screen.
    @Test func aligningSeveralLinesThemUpWithOneAnother() throws {
        let bench = bench()
        let line = bench.box.alignElement(element: "E1, E3", alignment: "centre")
        // Through the middle of the area they cover together, 20 to 373 across.
        // The store puts each on a whole point of its own, so within half a point.
        #expect(abs(try #require(bench.frame("E3")).midX - 196.5) <= 1)
        #expect(try #require(bench.frame("E1")).minX == 20)
        #expect(line == "Lined up 2 elements by their centres.")
        _ = bench.box.alignElement(element: "E2 E3", alignment: "top")
        #expect(try #require(bench.frame("E3")).minY == 420)
        #expect(bench.box.failures.isEmpty)
    }

    // MARK: Deleting only when asked to

    /// Three times the on-device model answered a command that said nothing of removing
    /// with a delete: "Can you edit the image to be a section?" deleted the image. A
    /// delete now goes ahead only if what was said asks for one.
    @Test func nothingIsDeletedUnlessRemovingWasAskedFor() throws {
        let bench = bench()
        bench.box.spokenCommand = "Can you edit the image to be a section?"
        #expect(bench.box.deleteElement(element: "E3", named: "image") == "That would have deleted something you didn't ask to remove, so nothing was changed.")
        #expect(bench.node("E3") != nil)
        #expect(bench.box.deleteScreen(screen: "S1", named: "login screen").hasPrefix("That would have deleted something"))
        #expect(bench.app.store.tree.screens.count == 1)

        bench.box.spokenCommand = "get rid of the image"
        _ = bench.box.deleteElement(element: "E3", named: "image")
        #expect(bench.node("E3") == nil)
    }

    @Test func whatAsksForSomethingToBeRemoved() {
        for said in ["Delete the image", "remove it", "get rid of the button", "erase that", "take the title out",
                     "Clear the screen", "bin it", "lose the avatar", "Deleting the logo please", "scrap that screen"] {
            #expect(VoiceToolbox.asksToRemove(said), "\(said)")
        }
        for said in ["Can you edit the image to be a section?", "Make the checkbox blue", "make the dropdown bigger",
                     "move it down", "Take a look at the title"] {
            #expect(!VoiceToolbox.asksToRemove(said), "\(said)")
        }
    }

    // MARK: In the person's words

    /// Handles are between the app and the model. What reaches the pill has none.
    @Test func whatIsShownToThePersonHasNoHandles() throws {
        let bench = bench()
        let made = bench.box.duplicateElement(element: "E2")
        // The model is told the copy's handle, to go on with.
        #expect(made == "Duplicated the button “Sign in” as E4.")
        #expect(bench.box.lines.last == "Duplicated the button “Sign in”.")
        let added = bench.box.addElement(screen: "S1", kind: "image", text: nil, look: nil)
        #expect(added == "Added an image as E5.")
        #expect(bench.box.lines.last == "Added an image.")
    }

    /// With no name to give, the on-device model called new screens "S7" and "S8": the
    /// handles they were about to get. Those and "new" or "another" are no name at all,
    /// and the screen is then named from its description as before.
    @Test func aScreenIsNotNamedByAHandleOrByNothing() {
        #expect(VoiceToolbox.screenName("S7") == nil)
        #expect(VoiceToolbox.screenName(" s 8 ") == nil)
        #expect(VoiceToolbox.screenName("New screen") == nil)
        #expect(VoiceToolbox.screenName("another") == nil)
        #expect(VoiceToolbox.screenName("Screen") == nil)
        #expect(VoiceToolbox.screenName("") == nil)
        #expect(VoiceToolbox.screenName(nil) == nil)
        #expect(VoiceToolbox.screenName("Panda Showcase") == "Panda Showcase")
        #expect(VoiceToolbox.screenName("the Welcome screen") == "Welcome")
        #expect(VoiceToolbox.screenName("new arrivals") == "New arrivals")
    }

    /// The model puts a handle in quotes, or after the word "screen", as often as bare.
    /// On an iPad the pill read: New screen “the screen “S7”” created.
    @Test func aHandleInQuotesOrAfterItsKindReadsNaturally() {
        let bench = bench()
        #expect(bench.box.inWords("New screen “S1” created.") == "New screen “Login” created.")
        #expect(bench.box.inWords("New screen \"S1\" created.") == "New screen “Login” created.")
        #expect(bench.box.inWords("Screen S1 is now shown.") == "Screen “Login” is now shown.")
        #expect(bench.box.inWords("I changed “E2”.") == "I changed the button “Sign in”.")
    }

    /// Something loose on the canvas has no screen to be half of. Told "50%" wasn't
    /// understood, and to try "50%", the model made a sticky note 180 points wide.
    @Test func aShareOfTheScreenIsRefusedPlainlyForSomethingOnNoScreen() throws {
        let bench = bench()
        let note = LayerNode.leaf(.stickyNote, frame: CGRect(x: 0, y: 0, width: 200, height: 120), text: "A note", tint: Theme.accent)
        bench.app.store.addCanvasNode(note, scale: 1)
        let handle = bench.handles.handle(forNode: note.id)
        let line = bench.box.moveElement(element: handle, x: nil, y: nil, width: "50%", height: nil)
        #expect(line == "That isn't on a screen, so it can't be a share of one. Give its size in points, such as 180.")
        #expect(bench.app.store.ownFrame(note.id)?.width == 200)
        // In points it is resized as anything else is.
        _ = bench.box.moveElement(element: handle, x: nil, y: nil, width: "150", height: nil)
        #expect(bench.app.store.ownFrame(note.id)?.width == 150)
    }

    /// A model asked "Which element should I change—E24, E25, or E26?" on an iPad.
    @Test func whatAModelSaysIsPutInThePersonsWords() {
        let bench = bench()
        #expect(bench.box.inWords("Which element should I change—E1, E2, or E3?")
            == "Which element should I change—the title “Welcome back”, the button “Sign in”, or the image?")
        #expect(bench.box.inWords("S1 has three elements.") == "The screen “Login” has three elements.")
        // A handle for nothing is left as it came, and so are words that only look like one.
        #expect(bench.box.inWords("There is no E99.") == "There is no E99.")
        #expect(bench.box.inWords("Done.") == "Done.")
    }

    @Test func showingSelectsWhatIsShown() throws {
        let bench = bench()
        _ = bench.box.show(target: "S1")
        #expect(bench.app.selection == .screen(bench.screen))
        _ = bench.box.show(target: "e3")
        #expect(bench.app.selection == .element(.init(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)))
        #expect(bench.box.show(target: "all") == "Showing everything.")
        #expect(bench.box.show(target: "S9") == "There is no S9.")
        // Showing changes nothing in the design.
        #expect(bench.app.store.undoManager?.canUndo == false)
    }

    @Test func zoomingTakesALevelOrADirection() {
        let bench = bench()
        #expect(bench.box.zoom(to: "150") == "Zoomed to 150%.")
        #expect(bench.box.zoom(to: "50%") == "Zoomed to 50%.")
        #expect(bench.box.zoom(to: "fit") == "Showing everything.")
        #expect(bench.box.failures.isEmpty)
        let line = bench.box.zoom(to: "sideways")
        #expect(bench.box.failures == [line])
    }

    @Test func hangingUpIsAskedOfTheCall() {
        let bench = bench()
        #expect(!bench.box.endsCall)
        _ = bench.box.endCall()
        #expect(bench.box.endsCall)
    }

    // MARK: Deleting only what was named

    /// A small model asked about something that isn't there will sometimes act on
    /// something else. A delete is the one that can't be allowed through: it goes ahead
    /// only when the person's own word for the thing fits the thing.
    @Test func deletingNeedsANameThatFits() throws {
        let bench = bench()
        let before = bench.app.store.content
        let refused = bench.box.deleteElement(element: "E2", named: "dropdown")
        #expect(refused == "There is no dropdown here. That is the button “Sign in”.")
        #expect(bench.box.deleteElement(element: "E2", named: "dropdown button").hasPrefix("There is no dropdown button here."))
        #expect(bench.box.deleteElement(element: "E3", named: "map").hasPrefix("There is no map here."))
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures.count == 3)
        #expect(bench.box.lines.isEmpty)

        // Its kind, the words on it, another word for its kind, or "it" all fit.
        _ = bench.box.deleteElement(element: "E2", named: "the Sign In button")
        #expect(bench.node("E2") == nil)
        _ = bench.box.deleteElement(element: "E3", named: "picture")
        #expect(bench.node("E3") == nil)
        _ = bench.box.deleteElement(element: "E1", named: "it")
        #expect(bench.node("E1") == nil)
    }

    @Test func aModelThatGivesNoNameIsTakenAtItsWord() throws {
        let bench = bench()
        _ = bench.box.deleteElement(element: "E3", named: nil)
        #expect(bench.node("E3") == nil)
    }

    @Test func deletingAScreenNeedsANameThatFits() {
        let bench = bench()
        #expect(bench.box.deleteScreen(screen: "S1", named: "checkout screen") == "There is no checkout screen here. That screen is “Login”.")
        #expect(bench.app.store.tree.screens.count == 1)
        // "This screen", "the first screen" and the like name it by where it is.
        #expect(VoiceNaming.fits("this screen", names: ["login"], words: "Login"))
        #expect(VoiceNaming.fits("the first page", names: ["login"], words: "Login"))
        _ = bench.box.deleteScreen(screen: "S1", named: "the login page")
        #expect(bench.app.store.tree.screens.isEmpty)
    }

    @Test func aNameFitsByKindByWordsOrByBeingNoNameAtAll() {
        let button = ["button", "primary button", "cta"]
        #expect(VoiceNaming.fits("button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("the sign in button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("Sign-in", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("CTA", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("that one", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("text field", names: ["text field", "field", "input"], words: "Email"))
        // A word that is neither its kind nor on it doesn't, whatever else is said with it.
        #expect(!VoiceNaming.fits("dropdown", names: button, words: "Sign in"))
        #expect(!VoiceNaming.fits("dropdown button", names: button, words: "Sign in"))
        #expect(!VoiceNaming.fits("slider", names: ["image", "photo", "picture"], words: ""))
        #expect(!VoiceNaming.fits("title", names: button, words: "Sign in"))
    }

    /// What something is like, where it is and which one it is don't name it, so they
    /// can't make a right delete wrong.
    @Test func describingWordsAndNumbersDoNotStopARightDelete() {
        let button = ["button", "primary button", "cta"]
        #expect(VoiceNaming.fits("blue button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("the big button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("left button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("button 2", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("screen two", names: [], words: "Settings"))
        #expect(VoiceNaming.fits("screen 2", names: [], words: "Settings"))
        #expect(VoiceNaming.fits("the fourth screen", names: [], words: "Settings"))
        // But they don't make a wrong one right.
        #expect(!VoiceNaming.fits("blue dropdown", names: button, words: "Sign in"))
        #expect(!VoiceNaming.fits("second map", names: ["image", "photo"], words: ""))
    }

    /// Speech recognition writes "login" or "log in" as it pleases.
    @Test func wordsRunTogetherOrApartAreTheSameName() {
        #expect(VoiceNaming.fits("login screen", names: [], words: "Log in"))
        #expect(VoiceNaming.fits("log in screen", names: [], words: "Login"))
        #expect(VoiceNaming.fits("signin button", names: ["button"], words: "Sign in"))
        #expect(!VoiceNaming.fits("logout screen", names: [], words: "Log in"))
    }

    @Test func aHandleGivenAsTheNameIsNoNameAtAll() throws {
        let bench = bench()
        _ = bench.box.deleteElement(element: "E3", named: "E3")
        #expect(bench.node("E3") == nil)
        _ = bench.box.deleteScreen(screen: "S1", named: "S1")
        #expect(bench.app.store.tree.screens.isEmpty)
    }

    /// A field is a field whatever is typed in it: "password field" names the one that
    /// says Password, and no other.
    @Test func aFieldIsNotNamedByWhatAnotherFieldIsFor() throws {
        let bench = bench()
        _ = bench.box.addElement(screen: "S1", kind: "text field", text: "Email", look: nil)
        let field = try #require(bench.app.store.screenLeaves(bench.screen).first { $0.kind == .textField })
        let handle = bench.handles.handle(forNode: field.id)
        #expect(bench.box.deleteElement(element: handle, named: "password field").hasPrefix("There is no password field here."))
        #expect(bench.node(handle) != nil)
        _ = bench.box.deleteElement(element: handle, named: "the email field")
        #expect(bench.node(handle) == nil)
    }

    // MARK: What can't be done

    @Test func anUnknownHandleChangesNothing() {
        let bench = bench()
        let before = bench.app.store.content
        #expect(bench.box.styleElement(element: "E99", look: "blue") == "There is no E99.")
        // Words in place of a handle are sent back with what a handle looks like.
        #expect(bench.box.moveElement(element: "the button", x: nil, y: nil, width: "50%", height: nil).contains("isn't a handle"))
        // A screen's handle isn't an element's.
        #expect(bench.box.setText(element: "S1", text: "Hello") == "There is no element S1.")
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures.count == 3)
        #expect(bench.box.lines.isEmpty)
    }

    @Test func aLockedElementIsRefused() throws {
        let bench = bench()
        let button = try #require(bench.node("E2"))
        bench.app.store.update(button.id) { $0.isLocked = true }
        let before = bench.app.store.content
        for line in [
            bench.box.moveElement(element: "E2", x: nil, y: nil, width: "50%", height: nil),
            bench.box.alignElement(element: "E2", alignment: "left"),
            bench.box.deleteElement(element: "E2", named: "button"),
        ] {
            #expect(line.contains("locked"))
        }
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures.count == 3)
    }

    @Test func editingAnEmptyCanvasSaysThereIsNothing() {
        let app = AppModel(document: LayerDocument())
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        #expect(box.setText(element: "E1", text: "Hello") == "There is no E1.")
        #expect(box.addElement(screen: nil, kind: "button", text: nil, look: nil) == "There is no screen to add to yet.")
        #expect(app.store.tree.screens.isEmpty)
    }

    /// A change typed for one screen can touch nothing outside it: not another screen, not
    /// an element on one or loose on the canvas, and no new screen.
    @Test func aChangeForOneScreenTouchesNothingElse() async throws {
        let (app, login, profile) = VoiceFixture.loginAndProfile()
        let note = try #require(app.store.placeLoose(.stickyNote, sketchedAs: CGRect(x: 3000, y: 3000, width: 160, height: 160))).node
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        box.scope = login
        func element(_ handle: String) throws -> LayerNode {
            let id = try #require(handles.node(handle))
            return try #require(app.store.tree.screens.flatMap(\.root.leaves).first { $0.id == id })
        }
        let scopeLine = "Only S1 “Login” can be changed here."

        _ = box.styleElement(element: "E2", look: "green")
        #expect(try element("E2").resolvedTint == ColourWords.parse("green"))
        #expect(!box.lastFailed)

        let profileTint = try element("E4").resolvedTint
        #expect(box.styleElement(element: "E4", look: "red").contains("isn't on S1"))
        #expect(try element("E4").resolvedTint == profileTint)
        #expect(box.lastFailed)
        // Nor what is loose on the canvas, E5.
        #expect(handles.node("E5") == note)
        #expect(box.setText(element: "E5", text: "Hello").contains("isn't on S1"))
        #expect(app.store.node(note)?.content.text != "Hello")

        #expect(box.renameScreen(screen: "S2", name: "Settings") == scopeLine)
        #expect(box.deleteScreen(screen: "S2", named: nil) == scopeLine)
        #expect(app.store.treeScreen(profile)?.name == "Profile")

        #expect(try await box.createScreen(name: nil, description: "a settings screen", device: nil) == scopeLine)
        #expect(app.store.tree.screens.count == 2)

        // Whatever is selected, a new element goes on the screen the change is for.
        app.selection = .screen(profile)
        _ = box.addElement(screen: nil, kind: "button", text: "Next", look: nil, relation: nil, target: nil)
        #expect(app.store.screenLeaves(login).contains { $0.content.text == "Next" } == true)
        #expect(app.store.screenLeaves(profile).contains { $0.content.text == "Next" } == false)
        // And so does a screen tool given no screen.
        app.selection = .screen(profile)
        #expect(box.tidyScreen(screen: nil) == "Tidied the layout of S1.")

        #expect(box.show(target: "S2") == scopeLine)
        #expect(box.lastFailed)

        box.reset()
        #expect(box.scope == nil)
    }

    /// The field a change is typed in is there while its screen is selected, so a change
    /// for one screen leaves the screen selected, and the view where the person put it.
    /// Asked to show something, it still moves the view, and only the view.
    @Test func aChangeForOneScreenLeavesTheScreenSelectedAndTheViewWhereItIs() throws {
        let (app, login, _) = VoiceFixture.loginAndProfile()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let canvas = InkCanvas.Coordinator(model: app)
        canvas.documentCanvas.frame = CGRect(x: 0, y: 0, width: 1024, height: 768)
        app.ink = canvas
        let box = VoiceToolbox(model: app, handles: handles)
        app.selection = .screen(login)
        box.scope = login
        let viewport = app.viewport

        let tools: [() -> String] = [
            { box.styleElement(element: "E2", look: "green") },
            { box.stackElements(elements: "E1, E2", direction: "column") },
            { box.alignElement(element: "E1, E3", alignment: "left") },
            { box.addElement(screen: nil, kind: "button", text: "Next", look: nil, relation: "below", target: "E1") },
            { box.duplicateElement(element: "E3") },
            { box.renameScreen(screen: "S1", name: "Sign in") },
            { box.tidyScreen(screen: nil) },
        ]
        for tool in tools {
            let line = tool()
            #expect(!box.lastFailed, "\(line)")
            #expect(app.selection == .screen(login), "\(line)")
            #expect(!canvas.isGliding, "\(line)")
        }
        #expect(box.failures.isEmpty)
        #expect(app.viewport == viewport)

        _ = box.show(target: "E2")
        #expect(app.selection == .screen(login))
        #expect(canvas.isGliding)

        // Without a scope, what a tool changed is selected, as before.
        box.reset()
        let button = try #require(handles.node("E2"))
        _ = box.styleElement(element: "E2", look: "red")
        #expect(app.selection == .element(.init(host: .screen(login), node: button)))
    }

    /// The screen a change is for is taken away while the change is under way: what it
    /// would have done isn't done somewhere else instead.
    @Test func aChangeForAScreenThatHasGoneChangesNothing() {
        let (app, login, profile) = VoiceFixture.loginAndProfile()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        box.scope = login
        app.store.deleteScreen(login)
        let before = app.store.content
        let gone = "That screen has gone, so nothing can be changed here."
        #expect(box.addElement(screen: nil, kind: "button", text: "Next", look: nil) == gone)
        #expect(box.tidyScreen(screen: nil) == gone)
        #expect(box.changeScreenDevice(screen: nil, device: "iPad") == gone)
        #expect(app.store.content == before)
        #expect(app.store.screenLeaves(profile).count == 1)
    }

    // MARK: After close, and where new screens go

    /// No screen is started on a design that has closed: its generation would run on with
    /// nothing to stop it, writing to a file the browser has let go of (B-I4).
    @Test func noScreenIsMadeOnceTheDesignHasClosed() async throws {
        let bench = bench()
        bench.app.close()
        let line = try await bench.box.createScreen(name: "Settings", description: "a settings screen")
        #expect(line == AppModel.closedProblem)
        #expect(bench.app.generation == nil && bench.app.store.tree.screens.count == 1)
    }

    /// The command's own anchor puts its screen where the pencil pointed, and only its own:
    /// the next command's screen goes where screens always go (B-M4).
    @Test func aNewScreenGoesWhereItsCommandPointed() async throws {
        let bench = bench()
        let (stream, feed) = AsyncThrowingStream<ScreenGenerator.Update, any Error>.makeStream()
        bench.app.screenStream = { _ in stream }
        let point = CGPoint(x: 9000, y: 9000)
        bench.box.newScreenAnchor = point
        let making = Task { try await bench.box.createScreen(name: "Settings", description: "a settings screen") }
        #expect(await eventually { bench.app.isGenerating })
        #expect(bench.app.store.tree.screens.last?.origin == point)
        feed.finish()
        _ = try await making.value
        bench.box.reset()
        #expect(bench.box.newScreenAnchor == nil)
    }

    /// A screen the design has no room for isn't started, and voice says so: the last generation's screen, still shown,
    /// is never said to be the one made (plan 6, Task 11 fix round, M2).
    @Test func aRefusedScreenIsNeverTheLastOneMade() async throws {
        let bench = bench()
        let store = bench.app.store
        let (stream, feed) = AsyncThrowingStream<ScreenGenerator.Update, any Error>.makeStream()
        bench.app.screenStream = { _ in stream }
        // The last generation's outcome stays up through the refusal below, however long the run takes.
        bench.app.generationOutcomePause = .seconds(600)
        let last = try #require(bench.app.generateScreen(from: "a settings screen"))
        feed.yield(.screen(Outline.parse("title: Settings\n", isComplete: true)))
        feed.finish()
        // The refusal below needs no generation under way.
        await bench.app.waitForGeneration()
        try #require(!bench.app.isGenerating)
        #expect(bench.app.generation?.screenID == last)
        // A screen of texts that brings the design to 5,000 nodes, its root among them.
        let room = TreeRules.maximumNodes - store.index.count - 1
        let texts = (0..<room).map { _ in LayerNode.leaf(.text, frame: CGRect(x: 20, y: 100, width: 80, height: 20), text: "Text") }
        store.addFreeScreen(texts, name: "Crowd", origin: CGPoint(x: 4_000, y: 0))
        try #require(store.index.count == TreeRules.maximumNodes)
        let screens = store.tree.screens

        let line = try await bench.box.createScreen(name: "Profile", description: "a profile screen")
        #expect(line == "The screen couldn't be started.")
        #expect(bench.box.lastFailed)
        #expect(store.tree.screens == screens)
    }

    // MARK: Turning

    @Test func rotateElementTurnsToAnAngleOrByAnAmount() throws {
        let bench = bench()
        let line = bench.box.rotateElement(element: "E2", angle: "30", by: nil)
        #expect(try #require(bench.node("E2")).rotation == 30)
        #expect(line == "Turned E2 to 30°.")
        _ = bench.box.rotateElement(element: "E2", angle: nil, by: "-45")
        #expect(try #require(bench.node("E2")).rotation == 345)
        // Said with a unit, and the angle wins when both are given.
        _ = bench.box.rotateElement(element: "E2", angle: "45 degrees", by: "10")
        #expect(try #require(bench.node("E2")).rotation == 45)
        _ = bench.box.rotateElement(element: "E2", angle: "90°", by: nil)
        #expect(try #require(bench.node("E2")).rotation == 90)
        _ = bench.box.rotateElement(element: "E2", angle: "0", by: nil)
        #expect(try #require(bench.node("E2")).rotation == nil)
        #expect(bench.box.failures.isEmpty)
    }

    @Test func rotateElementRefusesALockedElementAndNonsense() throws {
        let bench = bench()
        bench.app.store.update(try #require(bench.node("E2")).id) { $0.isLocked = true }
        let before = bench.app.store.content
        #expect(bench.box.rotateElement(element: "E2", angle: "30", by: nil) == "E2 is locked.")
        #expect(bench.box.rotateElement(element: "E1", angle: nil, by: nil) == "Say an angle, such as 45, or how far to turn it, such as 15.")
        #expect(bench.box.rotateElement(element: "E1", angle: "sideways", by: nil) == "I didn't understand the angle “sideways”.")
        #expect(bench.box.rotateElement(element: "E1", angle: "nan", by: nil) == "I didn't understand the angle “nan”.")
        #expect(bench.box.rotateElement(element: "E1", angle: nil, by: "inf") == "I didn't understand the angle “inf”.")
        #expect(bench.app.store.content == before)
        #expect(bench.box.failures.count == 5)
    }

    @Test func aSpokenTurnIsOneUndoStep() throws {
        let bench = bench()
        let before = bench.app.store.content
        let undo = try #require(bench.app.store.undoManager)
        bench.app.store.beginHeldEdit()
        _ = bench.box.rotateElement(element: "E2", angle: "30", by: nil)
        _ = bench.box.rotateElement(element: "E2", angle: nil, by: "15")
        bench.app.store.endHeldEdit()
        #expect(try #require(bench.node("E2")).rotation == 45)
        undo.undo()
        #expect(bench.app.store.content == before)
        #expect(!undo.canUndo)
    }

    @Test func theCanvasDescriptionSaysAnAngleOnlyWhenTurned() throws {
        let bench = bench()
        _ = bench.box.rotateElement(element: "E2", angle: "30", by: nil)
        let text = CanvasPicture.capture(from: bench.app, handles: bench.handles).text(.full)
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.contains { $0.contains(#"E2 button "Sign in""#) && $0.contains("w353 h50 turned 30°") })
        #expect(!lines.filter { $0.hasPrefix("E1") || $0.hasPrefix("E3") || $0.contains("E1 ") }.contains { $0.contains("turned") })
        #expect(lines.filter { $0.contains("turned") }.count == 1)
    }

    // MARK: Undo

    @Test func aHeldEditIsOneUndoStep() throws {
        let bench = bench()
        let before = bench.app.store.content
        let undo = try #require(bench.app.store.undoManager)
        bench.app.store.beginHeldEdit()
        _ = bench.box.styleElement(element: "E2", look: "green")
        let mark = bench.app.store.historyMark
        _ = bench.box.setText(element: "E2", text: "Continue")
        _ = bench.box.alignElement(element: "E3", alignment: "centre")
        // Nothing is a step of its own while the command is still under way: it is one
        // step from its first change, which undo would take back whole.
        #expect(bench.app.store.historyMark == mark)
        bench.app.store.endHeldEdit()
        #expect(bench.app.store.content != before)
        undo.undo()
        #expect(bench.app.store.content == before)
        #expect(!undo.canUndo)
    }

    @Test func aHeldEditThatChangesNothingLeavesNoUndoStep() throws {
        let bench = bench()
        bench.app.store.beginHeldEdit()
        _ = bench.box.show(target: "S1")
        bench.app.store.endHeldEdit()
        #expect(try #require(bench.app.store.undoManager).canUndo == false)
    }

    /// A finger can be dragging something while a command runs. The drag is a step of its
    /// own, which the command ending doesn't cut short: it isn't left to make a step of
    /// every move. The command's is its own, and is taken back first, as it was the last
    /// thing done and touched nothing the drag did (V1).
    @Test func aDragBegunDuringACommandIsOneStepWhenTheCommandEndsFirst() throws {
        let bench = bench()
        let store = bench.app.store
        let undo = try #require(store.undoManager)
        let before = store.content
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        store.beginHeldEdit()
        _ = bench.box.styleElement(element: "E2", look: "green")
        store.beginEdit()
        store.update(image.node) { $0.frame.origin.x = 40 }
        store.endHeldEdit()
        let mark = store.historyMark
        store.update(image.node) { $0.frame.origin.x = 60 }
        store.update(image.node) { $0.frame.origin.x = 80 }
        // No move is a step of its own while the finger is still down.
        #expect(store.historyMark == mark)
        store.endEdit()
        undo.undo()
        #expect(try #require(bench.node("E2")).resolvedTint == Theme.accent)
        #expect(try #require(bench.frame("E3")).origin.x == 80)
        undo.undo()
        #expect(store.content == before)
        #expect(!undo.canUndo)
    }

    /// A drag begun before a command and ended after it is one step, and the command its own.
    @Test func aDragBegunBeforeACommandAndEndedAfterItIsOneStep() throws {
        let bench = bench()
        let store = bench.app.store
        let undo = try #require(store.undoManager)
        let before = store.content
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        store.beginEdit()
        store.update(image.node) { $0.frame.origin.x = 40 }
        store.beginHeldEdit()
        _ = bench.box.styleElement(element: "E2", look: "green")
        store.endHeldEdit()
        let mark = store.historyMark
        store.update(image.node) { $0.frame.origin.x = 60 }
        #expect(store.historyMark == mark)
        store.endEdit()
        undo.undo()
        #expect(try #require(bench.node("E2")).resolvedTint == Theme.accent)
        #expect(try #require(bench.frame("E3")).origin.x == 60)
        undo.undo()
        #expect(store.content == before)
        #expect(!undo.canUndo)
    }

    /// A slider moved and let go while a command runs is a step of its own, and the
    /// command's step is closed when the command ends: a change made next is a step of its own.
    /// The slider goes through the format panel, as a slider does: a run of changes the
    /// panel's pause ends. The test waits on the pause itself, not on a clock: polled against 3 s, a stall of the main
    /// actor that every suite shares ran the limit out before the pause's 20 ms task could run (the sweep, lane 2).
    @Test func aSliderMovedAndLetGoDuringACommandLeavesTheStepToTheCommand() async throws {
        let bench = bench()
        let store = bench.app.store
        let undo = try #require(store.undoManager)
        let before = store.content
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        bench.app.adjustmentPause = .milliseconds(20)
        store.beginHeldEdit()
        for width in [180, 160, 140] {
            bench.app.adjusting { store.update(image.node) { $0.frame.size.width = CGFloat(width) } }
        }
        await bench.app.waitForAdjustmentPause()
        #expect(!store.isEditing, "the panel's pause ends the slider's step")
        _ = bench.box.styleElement(element: "E2", look: "green")
        store.endHeldEdit()
        #expect(!store.isEditing && !store.isHoldingEdit)
        store.update(image.node) { $0.frame.origin.y = 520 }
        undo.undo()
        #expect(try #require(bench.frame("E3")).origin.y == 500)
        #expect(try #require(bench.frame("E3")).size.width == 140)
        undo.undo()
        #expect(try #require(bench.node("E2")).resolvedTint == Theme.accent)
        #expect(try #require(bench.frame("E3")).size.width == 140)
        undo.undo()
        #expect(store.content == before)
        #expect(!undo.canUndo)
    }

    /// A drag that is over before the command is: a step of its own, and the command another.
    /// The drag used to join the command's step, which a spoken correction then took back
    /// with the command (V1).
    @Test func aDragThatEndsDuringACommandLeavesTheStepToTheCommand() throws {
        let bench = bench()
        let store = bench.app.store
        let undo = try #require(store.undoManager)
        let before = store.content
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        store.beginHeldEdit()
        store.beginEdit()
        store.update(image.node) { $0.frame.origin.x = 40 }
        store.endEdit()
        _ = bench.box.styleElement(element: "E2", look: "green")
        store.endHeldEdit()
        undo.undo()
        #expect(try #require(bench.node("E2")).resolvedTint == Theme.accent)
        #expect(try #require(bench.frame("E3")).origin.x == 40)
        undo.undo()
        #expect(store.content == before)
        #expect(!undo.canUndo)
    }

    /// Asked to correct a command, the model's undo takes back what the command did, never
    /// what was done by hand: it undid the person's own move instead (review I-2).
    @Test func undoForACorrectionNeverTakesBackAChangeByHand() throws {
        let bench = bench()
        let store = bench.app.store
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        store.beginHeldEdit()
        _ = bench.box.styleElement(element: "E2", look: "green")
        store.endHeldEdit()
        store.update(image.node) { $0.frame.origin.x = 40 }
        store.beginHeldEdit()
        bench.box.spokenCommand = "No, that's wrong."
        let said = bench.box.undo()
        store.endHeldEdit()
        #expect(said != "Undid the last change.")
        #expect(bench.box.lastFailed)
        #expect(try #require(bench.frame("E3")).origin.x == 40)
        #expect(try #require(bench.node("E2")).resolvedTint == ColourWords.parse("green"))
    }

    /// A correction never redoes a change by hand either; "redo" said outright does.
    @Test func redoForACorrectionNeverRedoesAChangeByHand() throws {
        let bench = bench()
        let store = bench.app.store
        let undo = try #require(store.undoManager)
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        store.update(image.node) { $0.frame.origin.x = 40 }
        undo.undo()
        store.beginHeldEdit()
        bench.box.spokenCommand = "No, that's wrong."
        #expect(bench.box.redo() != "Redid the last change.")
        #expect(try #require(bench.frame("E3")).origin.x == 20)
        bench.box.spokenCommand = "Redo."
        #expect(bench.box.redo() == "Redid the last change.")
        store.endHeldEdit()
        #expect(try #require(bench.frame("E3")).origin.x == 40)
    }

    /// "Undo" said outright is the Undo button: it takes back the last change, whoever
    /// made it, a move by hand included.
    @Test func undoSaidOutrightTakesBackTheLastChangeWhoeverMadeIt() throws {
        let bench = bench()
        let store = bench.app.store
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        store.update(image.node) { $0.frame.origin.x = 40 }
        store.beginHeldEdit()
        bench.box.spokenCommand = "Undo that."
        #expect(bench.box.undo() == "Undid the last change.")
        store.endHeldEdit()
        #expect(try #require(bench.frame("E3")).origin.x == 20)
    }

    @Test func undoInsideACommandUndoesTheLastCommand() throws {
        let bench = bench()
        let undo = try #require(bench.app.store.undoManager)
        // One command rewords the button.
        bench.app.store.beginHeldEdit()
        _ = bench.box.setText(element: "E2", text: "Continue")
        bench.app.store.endHeldEdit()
        // The next says "undo that, and make it green".
        bench.app.store.beginHeldEdit()
        #expect(bench.box.undo() == "Undid the last change.")
        #expect(try #require(bench.node("E2")).content.text == "Sign in")
        _ = bench.box.styleElement(element: "E2", look: "green")
        bench.app.store.endHeldEdit()
        #expect(try #require(bench.node("E2")).resolvedTint == ColourWords.parse("green"))
        // Which leaves one step to undo: the green.
        undo.undo()
        #expect(try #require(bench.node("E2")).resolvedTint == Theme.accent)
        #expect(try #require(bench.node("E2")).content.text == "Sign in")

        #expect(bench.box.redo() == "Redid the last change.")
        #expect(try #require(bench.node("E2")).resolvedTint == ColourWords.parse("green"))
    }

    @Test func undoWithNothingToUndoSaysSo() {
        let bench = bench()
        #expect(bench.box.undo() == "There is nothing to undo.")
        #expect(bench.box.redo() == "There is nothing to redo.")
    }
}

/// A relative change made once, however often a model asks for it in one command (Task A). Shown the canvas again after
/// each step, a hosted model saw its own change and made it again: "space the row out more" raised the spacing up to nine
/// times, each time to a new number, before it said "Done". A repeat is known only as the same property of the same thing
/// changed again in one command, which is made as often as the command asks in words and no more.
@Suite("Repeats in one command")
@MainActor
struct VoiceRepeatGuardTests {
    /// The login design (S1: E1 the title, E2 the button, E3 the image), known to a call, with a toolbox that guards
    /// repeats in `command`.
    private func login(_ command: String?) -> (app: AppModel, handles: VoiceHandles, box: VoiceToolbox) {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        box.guardsRepeats = true
        box.spokenCommand = command
        return (app, handles, box)
    }

    /// The tree fixture (S1: E5 the row, 12 apart, of E6 "Wi-Fi" and E7 the toggle), likewise.
    private func withARow(_ command: String?) -> (login: TreeFixture.Login, box: VoiceToolbox) {
        let (login, _, _) = TreeFixture.loginWithTwoTexts()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: login.model, handles: handles)
        let box = VoiceToolbox(model: login.model, handles: handles)
        box.guardsRepeats = true
        box.spokenCommand = command
        return (login, box)
    }

    private func spacing(of row: UUID, in store: DesignStore) -> CGFloat? {
        guard case .stack(let stack)? = store.node(row)?.layout else { return nil }
        return stack.spacing
    }

    @Test func repeatsAllowedAreCountedFromTheWords() {
        let table: [(String?, Int)] = [
            ("Space the row out more", 1),
            ("Make the title bigger and bold", 1),
            ("Move it down and make it half as wide", 1),
            ("Rotate it 45 degrees, then 45 more", 3),
            ("Rotate it 30 degrees, then 30 more", 3),
            ("rotate it forty five degrees then forty five more", 3),
            ("make it bigger, then bigger again", 3),
            ("turn it twice", 2),
            ("Undo the last two changes", 1),
            ("Add three buttons", 1),
            // "Twice as wide" is a size, not a repeat; "three times" is that many changes.
            ("make it twice as wide", 1),
            ("Rotate it 15 degrees three times", 3),
            ("turn it ten degrees, and two more times", 3),
            // "Times" before a comparison is a size too; "<number> more times" still counts, and a numeral too long to
            // read counts for nothing.
            ("make it three times bigger", 1),
            ("make it two times as wide", 1),
            ("rotate it 10 degrees 3 more times", 4),
            ("rotate it 99999999999999999999 times", 1),
            (nil, 1),
        ]
        for (command, allowed) in table {
            #expect(VoiceToolbox.repeatsAllowed(in: command) == allowed, "\(command ?? "nil")")
        }
    }

    @Test func aSecondSpacingInOneCommandIsLeftAsItIs() {
        let (login, box) = withARow("Space the row out more")
        #expect(box.setLayout(target: "E5", layout: nil, spacing: "24") == "E5's spacing is now 24.")
        let second = box.setLayout(target: "E5", layout: nil, spacing: "40")
        let third = box.setLayout(target: "E5", layout: nil, spacing: "60")
        #expect(spacing(of: login.row, in: login.model.store) == 24)
        #expect(box.lines.count == 1)
        #expect(box.failures.isEmpty)
        #expect(second == box.alreadyChangedLine("E5", [.spacing]))
        #expect(third == box.alreadyChangedLine("E5", [.spacing]))
        #expect(second == "E5's spacing was already changed in this command, and a command changes it once, so it stays as it is. The command is done: reply “Done”.")
        #expect(VoiceToolbox.isRepeatRefusal(second))
        #expect(VoiceToolbox.isRepeatRefusal(third))
        #expect(!VoiceToolbox.isRepeatRefusal("E5's spacing is now 24."))
        // The one change made is the one step to undo.
        login.undo.undo()
        #expect(spacing(of: login.row, in: login.model.store) == 12)
    }

    /// "Bigger and bold" asked again as `bold, 40pt` after `32pt`: still made bold, and the size left as it was.
    @Test func aRepeatedSizeIsDroppedAndTheRestIsMade() throws {
        let (app, handles, box) = login("Make the title bigger and bold")
        let title = try #require(handles.node("E1"))
        app.store.update(title) { $0.style.fontWeight = .regular }
        _ = box.styleElement(element: "E1", look: "32pt")
        let second = box.styleElement(element: "E1", look: "bold, 40pt")
        let after = try #require(app.store.node(title))
        #expect(after.style.fontWeight == .bold)
        #expect(after.style.fontSize == 32)
        #expect(box.lines.count == 2)
        #expect(second.hasSuffix("Its text size was already changed in this command, so that was left as it is."))
        #expect(!VoiceToolbox.isRepeatRefusal(second))
        #expect(box.failures.isEmpty)
    }

    @Test func aMoveDownIsMadeOnceAndTheWidthStillChanges() throws {
        let (app, handles, box) = login("Move it down and make it half as wide")
        let button = try #require(handles.node("E2"))
        _ = box.moveElement(element: "E2", x: nil, y: "470", width: nil, height: nil, takeOut: nil)
        let second = box.moveElement(element: "E2", x: nil, y: "520", width: "50%", height: nil, takeOut: nil)
        #expect(app.store.ownFrame(button) == CGRect(x: 20, y: 470, width: 197, height: 50))
        #expect(second.hasSuffix("Its position was already changed in this command, so that was left as it is."))
        let third = box.moveElement(element: "E2", x: nil, y: "560", width: nil, height: nil, takeOut: nil)
        #expect(third == box.alreadyChangedLine("E2", [.y]))
        #expect(app.store.ownFrame(button) == CGRect(x: 20, y: 470, width: 197, height: 50))
        #expect(box.lines.count == 2)
        #expect(box.failures.isEmpty)
    }

    /// "Align it left and to the top": two alignments, one on each axis.
    @Test func twoAlignmentsOnTwoAxesAreBothMade() throws {
        let (app, handles, box) = login("Align it left and to the top")
        let image = try #require(handles.node("E3"))
        app.store.update(image) { $0.frame.origin = CGPoint(x: 100, y: 500) }
        _ = box.alignElement(element: "E3", alignment: "left")
        _ = box.alignElement(element: "E3", alignment: "top")
        #expect(app.store.ownFrame(image)?.origin == .zero)
        #expect(box.lines.count == 2)
        // Again on either axis, it is left where it is.
        #expect(VoiceToolbox.isRepeatRefusal(box.alignElement(element: "E3", alignment: "right")))
        #expect(app.store.ownFrame(image)?.origin == .zero)
    }

    @Test func differentThingsAreEachChangedOnce() throws {
        let (app, handles, box) = login("Make the title and the button green")
        let title = try #require(handles.node("E1"))
        let button = try #require(handles.node("E2"))
        _ = box.styleElement(element: "E1", look: "green")
        _ = box.styleElement(element: "E2", look: "green")
        #expect(app.store.node(title)?.style.tint == ColourWords.parse("green"))
        #expect(app.store.node(button)?.style.tint == ColourWords.parse("green"))
        #expect(box.lines.count == 2)
    }

    /// A refused call changed nothing, so it doesn't count: the take-out retried with where it goes is made.
    @Test func aRefusedCallDoesNotCount() {
        let (login, box) = withARow("Take the toggle out of the row")
        let refused = box.moveElement(element: "E7", x: nil, y: nil, width: nil, height: nil, takeOut: "yes")
        #expect(refused == "Say where E7 goes: x and y.")
        // Below the row, which is at y 320 here: y 310 would put its middle in the row, and the drag rule puts it back in.
        #expect(box.moveElement(element: "E7", x: "20", y: "600", width: nil, height: nil, takeOut: "yes") == "Took E7 out of E5.")
        #expect(login.model.store.parent(of: login.toggle) == .screen(login.screen))
    }

    /// Off, every change is made: what a tool does without the agent, and what the on-device model's commands do.
    @Test func theGuardIsOffUnlessTheAgentTurnsItOn() {
        let (login, box) = withARow("Space the row out more")
        box.guardsRepeats = false
        for spacing in ["24", "40", "60"] { _ = box.setLayout(target: "E5", layout: nil, spacing: spacing) }
        #expect(spacing(of: login.row, in: login.model.store) == 60)
        #expect(box.lines.count == 3)
    }

    // MARK: A guess the other way, corrected once

    /// "Bigger" that first made the title smaller, as gemma did once on LM Studio: the canvas doesn't tell a hosted model
    /// the title's 28 points, so its first size was a guess. A change back the other way is made, once; a third is left
    /// alone, as any repeat is.
    @Test func aBiggerThatFirstWentDownCanBeCorrectedOnce() throws {
        let (app, handles, box) = login("Make the title bigger and bold")
        let title = try #require(handles.node("E1"))
        let tokens = app.store.tree.settings.tokens
        #expect(app.store.node(title)?.resolvedFontSize(tokens: tokens) == 28)
        _ = box.styleElement(element: "E1", look: "24pt, bold")
        let corrected = box.styleElement(element: "E1", look: "32pt, bold")
        #expect(app.store.node(title)?.style.fontSize == 32)
        #expect(corrected.hasSuffix("Its text weight was already changed in this command, so that was left as it is."))
        #expect(box.lines.count == 2)
        let third = box.styleElement(element: "E1", look: "40pt, bold")
        #expect(third == box.alreadyChangedLine("E1", [.look(.fontSize), .look(.fontWeight)]))
        #expect(app.store.node(title)?.style.fontSize == 32)
        let down = box.styleElement(element: "E1", look: "20pt")
        #expect(VoiceToolbox.isRepeatRefusal(down))
        #expect(app.store.node(title)?.style.fontSize == 32)
        #expect(box.lines.count == 2)
    }

    /// Every runaway measured went one way: a change again the same way is left alone after the first, whatever the
    /// number, for each property that has a way.
    @Test func aRunawayOneWayIsStillStoppedAfterTheFirstChange() throws {
        let (fixture, box) = withARow("Space the row out more")
        _ = box.setLayout(target: "E5", layout: nil, spacing: "24")
        #expect(VoiceToolbox.isRepeatRefusal(box.setLayout(target: "E5", layout: nil, spacing: "36")))
        #expect(VoiceToolbox.isRepeatRefusal(box.setLayout(target: "E5", layout: nil, spacing: "40")))
        #expect(spacing(of: fixture.row, in: fixture.model.store) == 24)

        let (app, handles, moving) = login("Move it down")
        let button = try #require(handles.node("E2"))
        _ = moving.moveElement(element: "E2", x: nil, y: "470", width: nil, height: nil, takeOut: nil)
        #expect(VoiceToolbox.isRepeatRefusal(moving.moveElement(element: "E2", x: nil, y: "520", width: nil, height: nil, takeOut: nil)))
        #expect(app.store.ownFrame(button)?.minY == 470)
    }

    /// The way back is allowed once for each number that has a way: the spacing, a position and a size.
    @Test func eachNumberMayGoBackOnce() throws {
        let (fixture, box) = withARow("Space the row out more")
        _ = box.setLayout(target: "E5", layout: nil, spacing: "24")
        #expect(box.setLayout(target: "E5", layout: nil, spacing: "16") == "E5's spacing is now 16.")
        #expect(VoiceToolbox.isRepeatRefusal(box.setLayout(target: "E5", layout: nil, spacing: "20")))
        #expect(spacing(of: fixture.row, in: fixture.model.store) == 16)

        let (app, handles, moving) = login("Move it down and make it half as wide")
        let button = try #require(handles.node("E2"))
        _ = moving.moveElement(element: "E2", x: nil, y: "470", width: "100", height: nil, takeOut: nil)
        _ = moving.moveElement(element: "E2", x: nil, y: "450", width: "197", height: nil, takeOut: nil)
        #expect(app.store.ownFrame(button) == CGRect(x: 20, y: 450, width: 197, height: 50))
        #expect(VoiceToolbox.isRepeatRefusal(moving.moveElement(element: "E2", x: nil, y: "440", width: "150", height: nil, takeOut: nil)))
        #expect(app.store.ownFrame(button) == CGRect(x: 20, y: 450, width: 197, height: 50))

        // And x and height, on the image at (20, 500), 200 high.
        let image = try #require(handles.node("E3"))
        _ = moving.moveElement(element: "E3", x: "60", y: nil, width: nil, height: "250", takeOut: nil)
        _ = moving.moveElement(element: "E3", x: "40", y: nil, width: nil, height: "220", takeOut: nil)
        #expect(app.store.ownFrame(image) == CGRect(x: 40, y: 500, width: 200, height: 220))
        #expect(VoiceToolbox.isRepeatRefusal(moving.moveElement(element: "E3", x: "30", y: nil, width: nil, height: "210", takeOut: nil)))
        #expect(app.store.ownFrame(image) == CGRect(x: 40, y: 500, width: 200, height: 220))
    }

    /// A turn has no way back: "45, then 45 more" is counted by its words, and an angle asked again is a repeat.
    @Test func aTurnIsNeverTakenBack() throws {
        let (app, handles, box) = login("Rotate it 45 degrees")
        let button = try #require(handles.node("E2"))
        _ = box.rotateElement(element: "E2", angle: "45", by: nil)
        #expect(VoiceToolbox.isRepeatRefusal(box.rotateElement(element: "E2", angle: "30", by: nil)))
        #expect(app.store.node(button)?.rotation == 45)
    }

    @Test func aNewCommandStartsCountingAgain() {
        let (login, box) = withARow("Space the row out more")
        _ = box.setLayout(target: "E5", layout: nil, spacing: "24")
        box.reset()
        box.spokenCommand = "Space the row out more"
        #expect(box.setLayout(target: "E5", layout: nil, spacing: "40") == "E5's spacing is now 40.")
        #expect(spacing(of: login.row, in: login.model.store) == 40)
        #expect(VoiceToolbox.isRepeatRefusal(box.setLayout(target: "E5", layout: nil, spacing: "60")))
    }
}
