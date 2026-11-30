import CoreGraphics

/// A kind's place in the Library's Components tab (spec §11).
struct LibraryEntry: Equatable, Sendable {
    var section: LibrarySection
    /// Its place in its section, smallest first.
    var position: Int
    /// Its variants, in the order the tab lists them.
    var variants: [LibraryVariant]
}

/// One thing the Components tab offers: a new node of its kind, with its words and look.
struct LibraryVariant: Equatable, Sendable {
    /// What a drag carries after "component:". It never changes: older drags still read.
    var id: String
    var name: String
    /// What a search finds it by, besides its name.
    var keywords: [String]
    /// Set on a new node through `LayerNode.set(_:to:)`.
    var properties: [PropertyKey: PropertyValue] = [:]
    var cornerRadius: CGFloat? = nil
}

/// The Components tab's headings, in the order they are shown. Blocks (`Catalogue.blocks`) are listed last.
enum LibrarySection: String, CaseIterable, Sendable {
    case text = "Text", buttons = "Buttons", inputs = "Inputs", controls = "Controls", navigation = "Navigation"
    case media = "Media", notes = "Notes"
    case blocks = "Blocks"
}
