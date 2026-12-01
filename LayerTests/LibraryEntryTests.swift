import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// The Library's Components tab, read from each kind's catalogue entry (spec §11). `AssetLibraryTests` holds the tab
/// itself to what it was before the entries.
@Suite struct LibraryEntryTests {
    @Test func everyVariantIsAsTheTableSays() {
        #expect(Catalogue.libraryComponents.map { "\($0.variant.id) \($0.section.rawValue)" } == [
            "title Text", "body Text", "label Text",
            "button Buttons", "button.bordered Buttons", "button.plain Buttons",
            "textField Inputs", "searchField Inputs", "pickerMenu Inputs",
            "toggle Controls", "checkbox Controls", "radio Controls", "progress Controls", "divider Controls",
            "segmentedControl Controls", "slider Controls", "stepper Controls",
            "listRow Navigation", "tabBar Navigation",
            "image Media", "avatar Media",
            "stickyNote Notes",
        ])
    }

    @Test func aVariantSetsOnlyWhatItsKindHolds() {
        for (kind, _, variant) in Catalogue.libraryComponents {
            for (key, value) in variant.properties {
                let property = kind.spec.property(key)
                #expect(property != nil, "\(variant.id) sets \(key.rawValue), which a \(kind.rawValue) doesn't hold")
                #expect(property?.kept(value) == value, "\(variant.id)'s \(key.rawValue) isn't kept as it is")
            }
        }
    }

    @Test func noTwoComponentsShareAnIDOrAPlace() {
        let ids = Catalogue.libraryComponents.map(\.variant.id)
        #expect(Set(ids).count == ids.count, "two variants share an id")
        let places = ElementKind.allCases.compactMap { kind in kind.spec.library.map { "\($0.section.rawValue) \($0.position)" } }
        #expect(Set(places).count == places.count, "two kinds share a place")
    }

    /// Review Focus 5: an id from an older drag, or one no kind has.
    @Test func aComponentIDIsReadAsBefore() throws {
        let label = try #require(AssetLibrary.element(forComponent: "label"))
        #expect(label.kind == .text)
        #expect(label.content.text == "Label")
        #expect(AssetLibrary.element(forComponent: "symbol") == nil)
        #expect(AssetLibrary.element(forComponent: "nothing") == nil)
        #expect(AssetLibrary.element(forComponent: "") == nil)
    }
}
