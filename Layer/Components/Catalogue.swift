import CoreGraphics

extension ElementKind {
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
        case .searchField: Catalogue.searchField
        case .secureField: Catalogue.secureField
        case .textArea: Catalogue.textArea
        case .datePicker: Catalogue.datePicker
        case .chips: Catalogue.chips
        case .video: Catalogue.video
        }
    }
}

enum Catalogue {}

extension Catalogue {
    static func kind(forA2UIComponent component: String, field: (String) -> String?) -> ElementKind? {
        let written = a2uiKinds.filter { _, mapping in
            mapping.component == component && mapping.readsForeign && mapping.marks.allSatisfy { field($0.key) == $0.value }
        }
        let variant = field("variant")
        return (written.first { $0.mapping.variant == variant } ?? written.first { $0.mapping.variant == nil })?.kind
    }

    static func kinds(exposedTo audience: Exposure) -> [ElementKind] {
        ElementKind.allCases.filter { $0.spec.exposure.isSuperset(of: audience) }
    }

    static func writtenKindNames(exposedTo audience: Exposure) -> [String] {
        kinds(exposedTo: audience).compactMap(\.spec.writtenNames.first)
    }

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

    private static let a2uiKinds: [(kind: ElementKind, mapping: A2UIMapping)] =
        ElementKind.allCases.compactMap { kind in kind.spec.a2ui.map { (kind, $0) } }

    static let propertyTypes: [PropertyKey: PropertyType] = firstDeclared.mapValues(\.type)

    static func anyProperty(_ key: PropertyKey) -> PropertySpec? {
        firstDeclared[key]
    }

    private static let firstDeclared: [PropertyKey: PropertySpec] = {
        var first: [PropertyKey: PropertySpec] = [:]
        for property in ElementKind.allCases.flatMap(\.spec.properties) + blocks.flatMap(\.propertySpecs)
        where first[property.key] == nil {
            first[property.key] = property
        }
        return first
    }()
}

extension A2UIMapping {
    static let plainText = A2UIMapping(component: "Text", fields: [
        .init(name: "text", source: .property(.text), form: .plain(absent: .string(""))),
    ])

    static func onOff(_ component: String) -> A2UIMapping {
        A2UIMapping(component: component, fields: [
            .init(name: "label", source: .name, form: .plain(absent: .string(""))),
            .init(name: "value", source: .property(.isOn), form: .plain(absent: .bool(true))),
        ])
    }

    static func picture(variant: String? = nil) -> A2UIMapping {
        A2UIMapping(component: "Image", variant: variant, fields: [
            .init(name: "url", source: .fixed(.string(""))),
            .init(name: "description", source: .name),
        ])
    }
}
