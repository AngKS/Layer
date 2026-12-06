import CoreGraphics

struct LibraryEntry: Equatable, Sendable {
    var section: LibrarySection
    var position: Int
    var variants: [LibraryVariant]
}

struct LibraryVariant: Equatable, Sendable {
    var id: String
    var name: String
    var keywords: [String]
    var properties: [PropertyKey: PropertyValue] = [:]
    var cornerRadius: CGFloat? = nil
}

enum LibrarySection: String, CaseIterable, Sendable {
    case text = "Text", buttons = "Buttons", inputs = "Inputs", controls = "Controls", navigation = "Navigation"
    case media = "Media", notes = "Notes"
    case blocks = "Blocks"
}
