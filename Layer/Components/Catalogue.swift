import CoreGraphics

extension ElementKind {
    /// What Layer knows about this kind.
    ///
    /// Adding a kind takes its case in `ElementKind`, its file in `Components/Kinds/` (its entry,
    /// `Catalogue.<kind>`, with its recipe) and its line in this switch. A view type its recipe is the
    /// first to use is drawn by `RecipeView` and written by `RecipePrinter`. The compiler points at
    /// each. Reading it from a sketch is separate: see `ComponentRule`.
    var spec: ComponentSpec {
        switch self {
        case .title: Catalogue.title
        case .body: Catalogue.body
        case .image: Catalogue.image
        case .button: Catalogue.button
        case .textField: Catalogue.textField
        case .divider: Catalogue.divider
        case .symbol: Catalogue.symbol
        case .text: Catalogue.text
        case .stickyNote: Catalogue.stickyNote
        case .toggle: Catalogue.toggle
        case .avatar: Catalogue.avatar
        case .checkbox: Catalogue.checkbox
        case .radio: Catalogue.radio
        case .progress: Catalogue.progress
        case .drawing: Catalogue.drawing
        case .shape: Catalogue.shape
        case .group: Catalogue.group
        case .card: Catalogue.card
        case .segmentedControl: Catalogue.segmentedControl
        case .slider: Catalogue.slider
        case .stepper: Catalogue.stepper
        case .pickerMenu: Catalogue.pickerMenu
        case .listRow: Catalogue.listRow
        case .tabBar: Catalogue.tabBar
        }
    }
}

/// Every kind of element, one entry each, in its own file under `Kinds/`. Sizes are in points on the standard phone.
enum Catalogue {}

extension Catalogue {
    /// The first kind written as `component` with `variant`. A variant no kind names reads as the kind with none.
    ///
    /// Sound only for `Image` and Layer's own components, where a component and variant are one kind's. A Basic `Text`
    /// is written for four kinds and a `CheckBox` is read as a row, so the importer reads those by its own rules.
    ///
    /// A mapping that doesn't read foreign components (`A2UIMapping.readsForeign`) is passed over: its kind is read only
    /// when Layer's trusted look names it.
    static func kind(forA2UIComponent component: String, variant: String?) -> ElementKind? {
        let written = a2uiKinds.filter { $0.component == component && $0.readsForeign }
        return (written.first { $0.variant == variant } ?? written.first { $0.variant == nil })?.kind
    }

    /// The kinds told to `audience`, in `ElementKind.allCases` order.
    static func kinds(exposedTo audience: Exposure) -> [ElementKind] {
        ElementKind.allCases.filter { $0.spec.exposure.isSuperset(of: audience) }
    }

    /// The first written name of each kind exposed to `audience` that has written names, in `allCases` order.
    static func writtenKindNames(exposedTo audience: Exposure) -> [String] {
        kinds(exposedTo: audience).compactMap { $0.spec.writtenNames.first }
    }

    /// Every variant of every kind with an entry in the Library, by section, then position, then the entry's order.
    /// Built once.
    static let libraryComponents: [(kind: ElementKind, section: LibrarySection, variant: LibraryVariant)] = {
        let sections = LibrarySection.allCases
        let entries = ElementKind.allCases
            .compactMap { kind in kind.spec.library.map { (kind: kind, entry: $0) } }
            .sorted { a, b in
                let first = sections.firstIndex(of: a.entry.section) ?? 0, second = sections.firstIndex(of: b.entry.section) ?? 0
                return first != second ? first < second : a.entry.position < b.entry.position
            }
        return entries.flatMap { kind, entry in entry.variants.map { (kind: kind, section: entry.section, variant: $0) } }
    }()

    /// Each mapped kind's component and variant, in `ElementKind.allCases` order. Built once.
    private static let a2uiKinds: [(kind: ElementKind, component: String, variant: String?, readsForeign: Bool)] =
        ElementKind.allCases.compactMap { kind in kind.spec.a2ui.map { (kind, $0.component, $0.variant, $0.readsForeign) } }

    /// Each key's first declared type, in `ElementKind.allCases` order, then `blocks`. A key is stored one way wherever
    /// it is declared (`PropertyType.storage`), and the coding reads it by that storage. Built once.
    static let propertyTypes: [PropertyKey: PropertyType] = firstDeclared.mapValues(\.type)

    /// The first spec for `key` in `ElementKind.allCases` order: the rule for a value held on a
    /// kind without that property.
    static func anyProperty(_ key: PropertyKey) -> PropertySpec? {
        firstDeclared[key]
    }

    /// Each key's first spec, in `ElementKind.allCases` order, then each block's in `blocks` order: a block's
    /// properties are held by the container it places.
    private static let firstDeclared: [PropertyKey: PropertySpec] = {
        var first: [PropertyKey: PropertySpec] = [:]
        for property in ElementKind.allCases.flatMap(\.spec.properties) + blocks.flatMap(\.propertySpecs)
        where first[property.key] == nil {
            first[property.key] = property
        }
        return first
    }()
}

/// The mappings several kinds' entries share.
extension A2UIMapping {
    /// A Basic `Text` saying the node's text.
    static let plainText = A2UIMapping(component: "Text", fields: [
        .init(name: "text", source: .property(.text), form: .plain(absent: .string(""))),
    ])

    /// Something switched on or off, written as `component`: labelled with the node's name, its value whether it is on.
    static func onOff(_ component: String) -> A2UIMapping {
        A2UIMapping(component: component, fields: [
            .init(name: "label", source: .name, form: .plain(absent: .string(""))),
            .init(name: "value", source: .property(.isOn), form: .plain(absent: .bool(true))),
        ])
    }

    /// A Basic `Image` with no address, described by the node's name when it has one.
    static func picture(variant: String? = nil) -> A2UIMapping {
        A2UIMapping(component: "Image", variant: variant, fields: [
            .init(name: "url", source: .fixed(.string(""))),
            .init(name: "description", source: .name),
        ])
    }
}
