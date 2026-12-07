import UIKit
import XCTest

@MainActor
final class A2UIImportUITests: XCTestCase {
    private var app: XCUIApplication!

    private static let loginForm = #"""
        {"name":"Simple Login Form","messages":[
          {"version":"1.0","createSurface":{"surfaceId":"gallery-simple-login-form","catalogId":"https://a2ui.org/specification/v1_0/catalogs/basic/catalog.json","sendDataModel":true}},
          {"version":"1.0","updateComponents":{"surfaceId":"gallery-simple-login-form","components":[
            {"id":"root","component":"Column","children":["form_title","username_field","password_field","submit_button"],"justify":"start","align":"stretch"},
            {"id":"form_title","component":"Text","text":"## Login"},
            {"id":"username_field","component":"TextField","label":"Username","value":{"@path":"/username"},"variant":"shortText"},
            {"id":"password_field","component":"TextField","label":"Password","value":{"@path":"/password"},"variant":"obscured"},
            {"id":"submit_button","component":"Button","child":"submit_label","variant":"primary",
             "action":{"event":{"name":"login_submitted","context":{"user":{"@path":"/username"},"pass":{"@path":"/password"}}}}},
            {"id":"submit_label","component":"Text","text":"Sign In"}]}}]}
        """#

    private static let browseAndBooking = [
        surface("browse",
                #"{"id":"root","component":"Column","children":["heading","finder","picks","story"]}"#,
                ###"{"id":"heading","component":"Text","text":"## Explore Porto"}"###,
                #"{"id":"finder","component":"LayerSearchHeader","filters":true,"children":["search","filters"]}"#,
                #"{"id":"search","component":"LayerSearchField","label":"Search Porto"}"#,
                #"{"id":"filters","component":"ChoicePicker","label":"Filter","displayStyle":"chips","variant":"mutuallyExclusive","options":[{"label":"All","value":"all"},{"label":"Riverside","value":"riverside"},{"label":"Wine cellars","value":"wine"},{"label":"Tiles","value":"tiles"}],"value":["all"]}"#,
                #"{"id":"picks","component":"LayerCarousel","count":3,"children":["picks_heading","bridge","bridge_note","market","market_note","tram","tram_note"]}"#,
                #"{"id":"picks_heading","component":"Text","text":"Weekend picks"}"#,
                #"{"id":"bridge","component":"Text","text":"Luís I Bridge"}"#,
                #"{"id":"bridge_note","component":"Text","text":"Best at sunset","variant":"caption"}"#,
                #"{"id":"market","component":"Text","text":"Bolhão Market"}"#,
                #"{"id":"market_note","component":"Text","text":"Fresh fish and flowers","variant":"caption"}"#,
                #"{"id":"tram","component":"Text","text":"Tram 1"}"#,
                #"{"id":"tram_note","component":"Text","text":"Along the river to the sea","variant":"caption"}"#,
                #"{"id":"story","component":"LayerHero","caption":true,"children":["story_title","story_caption"]}"#,
                #"{"id":"story_title","component":"Text","text":"Walks along the Douro"}"#,
                #"{"id":"story_caption","component":"Text","text":"Six routes from the old town to the coast."}"#),
        surface("booking",
                #"{"id":"root","component":"Column","children":["heading","when","details","perks","rooms","reserve"]}"#,
                ###"{"id":"heading","component":"Text","text":"## Book a table"}"###,
                #"{"id":"when","component":"Column","children":["arrival","seating"]}"#,
                #"{"id":"arrival","component":"DateTimeInput","label":"Arrival","value":"","enableDate":true,"enableTime":true}"#,
                #"{"id":"seating","component":"ChoicePicker","label":"Seating","displayStyle":"chips","variant":"mutuallyExclusive","options":[{"label":"Inside","value":"inside"},{"label":"Terrace","value":"terrace"},{"label":"Bar","value":"bar"}],"value":["terrace"]}"#,
                #"{"id":"details","component":"Column","children":["code","notes","tour"]}"#,
                #"{"id":"code","component":"TextField","label":"Booking code","value":"","variant":"obscured"}"#,
                #"{"id":"notes","component":"TextField","label":"Allergies or requests","value":"","variant":"longText"}"#,
                #"{"id":"tour","component":"Video","url":""}"#,
                #"{"id":"perks","component":"LayerFeatureList","count":2,"children":["cancel_symbol","cancel_title","cancel_body","window_symbol","window_title","window_body"]}"#,
                #"{"id":"cancel_symbol","component":"LayerSymbol","name":"calendar.badge.checkmark"}"#,
                #"{"id":"cancel_title","component":"Text","text":"Free cancellation"}"#,
                #"{"id":"cancel_body","component":"Text","text":"Change plans up to two hours before."}"#,
                #"{"id":"window_symbol","component":"LayerSymbol","name":"sun.max"}"#,
                #"{"id":"window_title","component":"Text","text":"River views"}"#,
                #"{"id":"window_body","component":"Text","text":"Ask for a window table."}"#,
                #"{"id":"rooms","component":"List","direction":"horizontal","children":["room_one","room_two","room_three"]}"#,
                #"{"id":"room_one","component":"Image","url":"","description":"The dining room by the window"}"#,
                #"{"id":"room_two","component":"Image","url":"","description":"The terrace over the river"}"#,
                #"{"id":"room_three","component":"Image","url":"","description":"The wine bar"}"#,
                #"{"id":"reserve","component":"Button","child":"reserve_label","variant":"primary","action":{"event":{"name":"reserveTable"}}}"#,
                #"{"id":"reserve_label","component":"Text","text":"Reserve table"}"#),
    ].joined(separator: "\n")

    private static func surface(_ id: String, _ components: String...) -> String {
        let create = #"{"version":"1.0","createSurface":{"surfaceId":"\#(id)","catalogId":"urn:layer:a2ui:catalog:1"}}"#
        let updates = components.map { #"{"version":"1.0","updateComponents":{"surfaceId":"\#(id)","components":[\#($0)]}}"# }
        return ([create] + updates).joined(separator: "\n")
    }

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-convertsAutomatically", "NO"]
    }

    func testPastingA2UIMakesAScreenAndSaysWhatWasLeftOut() {
        openNewDesign()
        UIPasteboard.general.string = Self.loginForm

        control("Add Image or A2UI").tap()
        let paste = app.buttons["Paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "the paperclip should offer Paste in its A2UI section")
        XCTAssertTrue(app.buttons["Import A2UI…"].exists, "and Import A2UI… beside it")
        paste.tap()

        let actions = app.staticTexts["Actions aren't run in Layer"]
        XCTAssertTrue(actions.waitForExistence(timeout: 15), "the sheet should say the button's action isn't run")
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "A2UI import sheet"
        screenshot.lifetime = .keepAlways
        add(screenshot)

        app.buttons["Done"].tap()
        XCTAssertTrue(waitForDisappearance(of: actions), "Done should close the sheet")
        XCTAssertTrue(app.staticTexts["Login"].firstMatch.waitForExistence(timeout: 5), "the screen should be named from its title")
    }

    func testPastingA2UIWithBlocksAndNewKindsMakesTwoShapedScreens() {
        openNewDesign()
        UIPasteboard.general.string = Self.browseAndBooking

        control("Add Image or A2UI").tap()
        let paste = app.buttons["Paste"].firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "the paperclip should offer Paste in its A2UI section")
        paste.tap()

        let actions = app.staticTexts["Actions aren't run in Layer"]
        XCTAssertTrue(actions.waitForExistence(timeout: 15), "the sheet should say the button's action isn't run")
        XCTAssertTrue(app.staticTexts["Imported 2 Screens"].exists, "both surfaces should become screens")
        XCTAssertFalse(app.staticTexts["Components Layer doesn't know"].exists, "every component should be one Layer knows")
        XCTAssertFalse(app.staticTexts["Shown as the nearest thing Layer has"].exists, "no component should stand in for another")
        let sheet = XCTAttachment(screenshot: app.screenshot())
        sheet.name = "A2UI import sheet, browse and booking"
        sheet.lifetime = .keepAlways
        add(sheet)

        app.buttons["Done"].tap()
        XCTAssertTrue(waitForDisappearance(of: actions), "Done should close the sheet")

        for words in ["Explore Porto", "Riverside", "Weekend picks", "Luís I Bridge", "Walks along the Douro",
                      "Book a table", "Arrival", "Terrace", "Free cancellation", "Reserve table"] {
            XCTAssertTrue(app.staticTexts[words].firstMatch.waitForExistence(timeout: 5), "the canvas should show “\(words)”")
        }

        control("Zoom").tap()
        let half = app.buttons["50%"].firstMatch
        XCTAssertTrue(half.waitForExistence(timeout: 5), "the zoom's menu should offer 50%")
        half.tap()
        sleep(2)

        let whole = uprightScreenshot()
        let browse = leftEdge(of: "Explore Porto") - 12
        let booking = leftEdge(of: "Book a table") - 12
        let both = XCTAttachment(image: whole)
        both.name = "A2UI browse and booking screens"
        both.lifetime = .keepAlways
        add(both)
        for (name, left) in [("browse", browse), ("booking", booking)] {
            let shot = XCTAttachment(image: crop(whole, left: left, width: booking - browse))
            shot.name = "A2UI \(name) screen"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    func testImportA2UIOpensFiles() {
        openNewDesign()
        control("Add Image or A2UI").tap()
        let importA2UI = app.buttons["Import A2UI…"].firstMatch
        XCTAssertTrue(importA2UI.waitForExistence(timeout: 5), "the paperclip should offer Import A2UI…")
        importA2UI.tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 10) || app.buttons["Cancel"].waitForExistence(timeout: 5),
                      "Files should open to pick A2UI")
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
    }

    private func uprightScreenshot() -> UIImage {
        let shot = app.screenshot().image
        guard let image = shot.cgImage else { return shot }
        let upright = UIImage(cgImage: image, scale: shot.scale, orientation: .left)
        let format = UIGraphicsImageRendererFormat()
        format.scale = shot.scale
        return UIGraphicsImageRenderer(size: upright.size, format: format).image { _ in
            upright.draw(at: .zero)
        }
    }

    private func leftEdge(of words: String) -> CGFloat {
        let texts = app.staticTexts.matching(NSPredicate(format: "label == %@", words))
        return (0..<texts.count).map { texts.element(boundBy: $0).frame.minX }.min() ?? 0
    }

    private func crop(_ image: UIImage, left: CGFloat, width: CGFloat) -> UIImage {
        let scale = image.scale
        let window = app.frame.height
        let top = image.size.height - window
        let area = CGRect(x: max(left, 0) * scale, y: top * scale, width: width * scale, height: window * scale)
        guard let cropped = image.cgImage?.cropping(to: area) else { return image }
        return UIImage(cgImage: cropped, scale: scale, orientation: .up)
    }

    private func control(_ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }
}
