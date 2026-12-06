import CoreGraphics
import Foundation
@testable import Layer
import PencilKit
import Testing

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

        #expect(handles.node("S1") == nil)
        #expect(handles.screen("E1") == nil)
        #expect(handles.node("E9") == nil)
        #expect(handles.node("the button") == nil)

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
        #expect(handles.node("E4") == nil)
    }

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
        #expect(picture.text(.full).contains("Edit profile"))
    }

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

    @Test func aGroupsMembersAreToldInItsPlace() {
        let board = OrderBoard()
        board.group(board.b, board.d)
        board.group(board.note1, board.note2, named: "N")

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

        @MainActor func node(_ handle: String) -> LayerNode? {
            guard let id = handles.node(handle) else { return nil }
            return app.store.tree.screens.flatMap(\.root.leaves).first { $0.id == id }
        }

        @MainActor func frame(_ handle: String) -> CGRect? {
            node(handle).flatMap { app.store.ownFrame($0.id) }
        }
    }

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
        #expect(bench.app.selection == .element(.init(host: .screen(bench.screen), node: button.id)))
        #expect(!line.isEmpty)
        #expect(bench.box.lines == [line])
        #expect(bench.box.failures.isEmpty)
    }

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
        #expect(try #require(bench.frame("E3")).minX == 97)
        _ = bench.box.alignElement(element: "E3", alignment: "Right")
        #expect(try #require(bench.frame("E3")).maxX == 393)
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

        _ = bench.box.setText(element: "E2", text: "Blue")
        #expect(try #require(bench.node("E2")).content.text == "Blue")
        _ = bench.box.setText(element: "E2", text: "blue skies ahead")
        #expect(try #require(bench.node("E2")).content.text == "blue skies ahead")
    }

    @Test func theTextColourHasAnArgumentOfItsOwn() {
        #expect(StyleElementTool.look("bold, 18pt", textColour: "blue") == "bold, 18pt, text blue")
        #expect(StyleElementTool.look(nil, textColour: "white") == "text white")
        #expect(StyleElementTool.look("green", textColour: nil) == "green")
        #expect(StyleElementTool.look(nil, textColour: " ").isEmpty)
    }

    @Test func addingAnElementPutsItBelowTheRest() throws {
        let bench = bench()
        let line = bench.box.addElement(screen: nil, kind: "text field", text: "Email", look: "radius 12")
        let added = try #require(bench.app.store.screenLeaves(bench.screen).last)
        #expect(added.kind == .textField)
        #expect(added.content.text == "Email")
        #expect(added.style.cornerRadius == 12)
        #expect(try #require(bench.app.store.ownFrame(added.id)).minY > 700)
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

    @Test func theViewPansByDirection() throws {
        let down = try #require(VoiceToolbox.pan(named: "down"))
        #expect(down.name == "down")
        #expect(down.shift == CGVector(dx: 0, dy: 0.6))
        #expect(VoiceToolbox.pan(named: "Up a bit")?.shift == CGVector(dx: 0, dy: -0.3))
        #expect(VoiceToolbox.pan(named: "pan left")?.shift == CGVector(dx: -0.6, dy: 0))
        #expect(VoiceToolbox.pan(named: "scroll right a little")?.shift == CGVector(dx: 0.3, dy: 0))
        #expect(VoiceToolbox.pan(named: "S2") == nil)
        #expect(VoiceToolbox.pan(named: "all") == nil)
        #expect(VoiceToolbox.pan(named: "the left button") == nil)
        let view = CGRect(x: 100, y: 200, width: 400, height: 600)
        #expect(VoiceToolbox.centre(of: view, panned: down.shift) == CGPoint(x: 300, y: 860))
    }

    @Test func panningChangesNothingInTheDesign() {
        let bench = bench()
        let before = bench.app.store.content
        #expect(bench.box.pan(direction: "down") == "Moved the view down.")
        #expect(bench.box.pan(direction: "Up a bit") == "Moved the view up a little.")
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
        #expect(bench.app.selectedThings.count == 3)
        undo.undo()
        #expect(bench.app.store.content == before)
        #expect(!undo.canUndo)
    }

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

    @Test func placingByAScreenIsAligningToItsEdge() throws {
        let bench = bench()
        #expect(bench.box.placeElement(element: "E3", relation: "above", target: "S1").hasPrefix("Aligned the image to the top"))
        #expect(bench.box.placeElement(element: "E3", relation: "left of", target: "S1").hasPrefix("Aligned the image to the left"))
        #expect(bench.box.failures.isEmpty)
    }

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

    @Test func aligningSeveralLinesThemUpWithOneAnother() throws {
        let bench = bench()
        let line = bench.box.alignElement(element: "E1, E3", alignment: "centre")
        #expect(abs(try #require(bench.frame("E3")).midX - 196.5) <= 1)
        #expect(try #require(bench.frame("E1")).minX == 20)
        #expect(line == "Lined up 2 elements by their centres.")
        _ = bench.box.alignElement(element: "E2 E3", alignment: "top")
        #expect(try #require(bench.frame("E3")).minY == 420)
        #expect(bench.box.failures.isEmpty)
    }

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

    @Test func whatIsShownToThePersonHasNoHandles() throws {
        let bench = bench()
        let made = bench.box.duplicateElement(element: "E2")
        #expect(made == "Duplicated the button “Sign in” as E4.")
        #expect(bench.box.lines.last == "Duplicated the button “Sign in”.")
        let added = bench.box.addElement(screen: "S1", kind: "image", text: nil, look: nil)
        #expect(added == "Added an image as E5.")
        #expect(bench.box.lines.last == "Added an image.")
    }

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

    @Test func aHandleInQuotesOrAfterItsKindReadsNaturally() {
        let bench = bench()
        #expect(bench.box.inWords("New screen “S1” created.") == "New screen “Login” created.")
        #expect(bench.box.inWords("New screen \"S1\" created.") == "New screen “Login” created.")
        #expect(bench.box.inWords("Screen S1 is now shown.") == "Screen “Login” is now shown.")
        #expect(bench.box.inWords("I changed “E2”.") == "I changed the button “Sign in”.")
    }

    @Test func aShareOfTheScreenIsRefusedPlainlyForSomethingOnNoScreen() throws {
        let bench = bench()
        let note = LayerNode.leaf(.stickyNote, frame: CGRect(x: 0, y: 0, width: 200, height: 120), text: "A note", tint: Theme.accent)
        bench.app.store.addCanvasNode(note, scale: 1)
        let handle = bench.handles.handle(forNode: note.id)
        let line = bench.box.moveElement(element: handle, x: nil, y: nil, width: "50%", height: nil)
        #expect(line == "That isn't on a screen, so it can't be a share of one. Give its size in points, such as 180.")
        #expect(bench.app.store.ownFrame(note.id)?.width == 200)
        _ = bench.box.moveElement(element: handle, x: nil, y: nil, width: "150", height: nil)
        #expect(bench.app.store.ownFrame(note.id)?.width == 150)
    }

    @Test func whatAModelSaysIsPutInThePersonsWords() {
        let bench = bench()
        #expect(bench.box.inWords("Which element should I change—E1, E2, or E3?")
            == "Which element should I change—the title “Welcome back”, the button “Sign in”, or the image?")
        #expect(bench.box.inWords("S1 has three elements.") == "The screen “Login” has three elements.")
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
        #expect(!VoiceNaming.fits("dropdown", names: button, words: "Sign in"))
        #expect(!VoiceNaming.fits("dropdown button", names: button, words: "Sign in"))
        #expect(!VoiceNaming.fits("slider", names: ["image", "photo", "picture"], words: ""))
        #expect(!VoiceNaming.fits("title", names: button, words: "Sign in"))
    }

    @Test func describingWordsAndNumbersDoNotStopARightDelete() {
        let button = ["button", "primary button", "cta"]
        #expect(VoiceNaming.fits("blue button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("the big button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("left button", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("button 2", names: button, words: "Sign in"))
        #expect(VoiceNaming.fits("screen two", names: [], words: "Settings"))
        #expect(VoiceNaming.fits("screen 2", names: [], words: "Settings"))
        #expect(VoiceNaming.fits("the fourth screen", names: [], words: "Settings"))
        #expect(!VoiceNaming.fits("blue dropdown", names: button, words: "Sign in"))
        #expect(!VoiceNaming.fits("second map", names: ["image", "photo"], words: ""))
    }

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

    @Test func anUnknownHandleChangesNothing() {
        let bench = bench()
        let before = bench.app.store.content
        #expect(bench.box.styleElement(element: "E99", look: "blue") == "There is no E99.")
        #expect(bench.box.moveElement(element: "the button", x: nil, y: nil, width: "50%", height: nil).contains("isn't a handle"))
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
        #expect(handles.node("E5") == note)
        #expect(box.setText(element: "E5", text: "Hello").contains("isn't on S1"))
        #expect(app.store.node(note)?.content.text != "Hello")

        #expect(box.renameScreen(screen: "S2", name: "Settings") == scopeLine)
        #expect(box.deleteScreen(screen: "S2", named: nil) == scopeLine)
        #expect(app.store.treeScreen(profile)?.name == "Profile")

        #expect(try await box.createScreen(name: nil, description: "a settings screen", device: nil) == scopeLine)
        #expect(app.store.tree.screens.count == 2)

        app.selection = .screen(profile)
        _ = box.addElement(screen: nil, kind: "button", text: "Next", look: nil, relation: nil, target: nil)
        #expect(app.store.screenLeaves(login).contains { $0.content.text == "Next" } == true)
        #expect(app.store.screenLeaves(profile).contains { $0.content.text == "Next" } == false)
        app.selection = .screen(profile)
        #expect(box.tidyScreen(screen: nil) == "Tidied the layout of S1.")

        #expect(box.show(target: "S2") == scopeLine)
        #expect(box.lastFailed)

        box.reset()
        #expect(box.scope == nil)
    }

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

        box.reset()
        let button = try #require(handles.node("E2"))
        _ = box.styleElement(element: "E2", look: "red")
        #expect(app.selection == .element(.init(host: .screen(login), node: button)))
    }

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

    @Test func noScreenIsMadeOnceTheDesignHasClosed() async throws {
        let bench = bench()
        bench.app.close()
        let line = try await bench.box.createScreen(name: "Settings", description: "a settings screen")
        #expect(line == AppModel.closedProblem)
        #expect(bench.app.generation == nil && bench.app.store.tree.screens.count == 1)
    }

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

    @Test func aRefusedScreenIsNeverTheLastOneMade() async throws {
        let bench = bench()
        let store = bench.app.store
        let (stream, feed) = AsyncThrowingStream<ScreenGenerator.Update, any Error>.makeStream()
        bench.app.screenStream = { _ in stream }
        bench.app.generationOutcomePause = .seconds(600)
        let last = try #require(bench.app.generateScreen(from: "a settings screen"))
        feed.yield(.screen(Outline.parse("title: Settings\n", isComplete: true)))
        feed.finish()
        await bench.app.waitForGeneration()
        try #require(!bench.app.isGenerating)
        #expect(bench.app.generation?.screenID == last)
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

    @Test func rotateElementTurnsToAnAngleOrByAnAmount() throws {
        let bench = bench()
        let line = bench.box.rotateElement(element: "E2", angle: "30", by: nil)
        #expect(try #require(bench.node("E2")).rotation == 30)
        #expect(line == "Turned E2 to 30°.")
        _ = bench.box.rotateElement(element: "E2", angle: nil, by: "-45")
        #expect(try #require(bench.node("E2")).rotation == 345)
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

    @Test func aHeldEditIsOneUndoStep() throws {
        let bench = bench()
        let before = bench.app.store.content
        let undo = try #require(bench.app.store.undoManager)
        bench.app.store.beginHeldEdit()
        _ = bench.box.styleElement(element: "E2", look: "green")
        let mark = bench.app.store.historyMark
        _ = bench.box.setText(element: "E2", text: "Continue")
        _ = bench.box.alignElement(element: "E3", alignment: "centre")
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

    @Test func aDragBegunDuringACommandIsOneStepWhenTheCommandEndsFirst() throws {
        let bench = bench()
        let store = bench.app.store
        let undo = try #require(store.undoManager)
        let before = store.content
        let image = NodeRef(host: .screen(bench.screen), node: try #require(bench.node("E3")).id)
        let startX = try #require(bench.frame("E3")).origin.x
        store.beginHeldEdit()
        _ = bench.box.styleElement(element: "E2", look: "green")
        let green = try #require(bench.node("E2")).resolvedTint
        store.beginEdit()
        store.update(image.node) { $0.frame.origin.x = 40 }
        store.endHeldEdit()
        let mark = store.historyMark
        store.update(image.node) { $0.frame.origin.x = 60 }
        store.update(image.node) { $0.frame.origin.x = 80 }
        #expect(store.historyMark == mark)
        store.endEdit()
        undo.undo()
        #expect(try #require(bench.frame("E3")).origin.x == startX)
        #expect(try #require(bench.node("E2")).resolvedTint == green)
        #expect(green != Theme.accent)
        undo.undo()
        #expect(store.content == before)
        #expect(!undo.canUndo)
    }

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
        bench.app.store.beginHeldEdit()
        _ = bench.box.setText(element: "E2", text: "Continue")
        bench.app.store.endHeldEdit()
        bench.app.store.beginHeldEdit()
        #expect(bench.box.undo() == "Undid the last change.")
        #expect(try #require(bench.node("E2")).content.text == "Sign in")
        _ = bench.box.styleElement(element: "E2", look: "green")
        bench.app.store.endHeldEdit()
        #expect(try #require(bench.node("E2")).resolvedTint == ColourWords.parse("green"))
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

@Suite("Repeats in one command")
@MainActor
struct VoiceRepeatGuardTests {
    private func login(_ command: String?) -> (app: AppModel, handles: VoiceHandles, box: VoiceToolbox) {
        let (app, _) = VoiceFixture.undoableLogin()
        let handles = VoiceHandles()
        _ = CanvasPicture.capture(from: app, handles: handles)
        let box = VoiceToolbox(model: app, handles: handles)
        box.guardsRepeats = true
        box.spokenCommand = command
        return (app, handles, box)
    }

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
            ("make it twice as wide", 1),
            ("Rotate it 15 degrees three times", 3),
            ("turn it ten degrees, and two more times", 3),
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
        login.undo.undo()
        #expect(spacing(of: login.row, in: login.model.store) == 12)
    }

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

    @Test func twoAlignmentsOnTwoAxesAreBothMade() throws {
        let (app, handles, box) = login("Align it left and to the top")
        let image = try #require(handles.node("E3"))
        app.store.update(image) { $0.frame.origin = CGPoint(x: 100, y: 500) }
        _ = box.alignElement(element: "E3", alignment: "left")
        _ = box.alignElement(element: "E3", alignment: "top")
        #expect(app.store.ownFrame(image)?.origin == .zero)
        #expect(box.lines.count == 2)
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

    @Test func aRefusedCallDoesNotCount() {
        let (login, box) = withARow("Take the toggle out of the row")
        let refused = box.moveElement(element: "E7", x: nil, y: nil, width: nil, height: nil, takeOut: "yes")
        #expect(refused == "Say where E7 goes: x and y.")
        #expect(box.moveElement(element: "E7", x: "20", y: "600", width: nil, height: nil, takeOut: "yes") == "Took E7 out of E5.")
        #expect(login.model.store.parent(of: login.toggle) == .screen(login.screen))
    }

    @Test func theGuardIsOffUnlessTheAgentTurnsItOn() {
        let (login, box) = withARow("Space the row out more")
        box.guardsRepeats = false
        for spacing in ["24", "40", "60"] { _ = box.setLayout(target: "E5", layout: nil, spacing: spacing) }
        #expect(spacing(of: login.row, in: login.model.store) == 60)
        #expect(box.lines.count == 3)
    }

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

        let image = try #require(handles.node("E3"))
        _ = moving.moveElement(element: "E3", x: "60", y: nil, width: nil, height: "250", takeOut: nil)
        _ = moving.moveElement(element: "E3", x: "40", y: nil, width: nil, height: "220", takeOut: nil)
        #expect(app.store.ownFrame(image) == CGRect(x: 40, y: 500, width: 200, height: 220))
        #expect(VoiceToolbox.isRepeatRefusal(moving.moveElement(element: "E3", x: "30", y: nil, width: nil, height: "210", takeOut: nil)))
        #expect(app.store.ownFrame(image) == CGRect(x: 40, y: 500, width: 200, height: 220))
    }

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
