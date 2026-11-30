import CoreGraphics

extension Catalogue {
    /// Told to the full screen prompt, not the compact one.
    static let tabBar = ComponentSpec(
        name: "Tab Bar", symbol: "rectangle.bottomthird.inset.filled", promptName: "tabBar",
        writtenNames: ["tab bar", "tabs", "tab view", "bottom navigation"],
        exposure: [.screenPrompt, .hostedVoice, .onDeviceVoice, .siri],
        modelDescription: "A tab bar: up to five tabs, each a title and an SF Symbol, one chosen. It sits at the bottom of a screen.",
        screenRule: "an app's main sections, switched between at the bottom, are a tab bar",
        properties: [
            .items(default: [
                PropertyItem(title: "Home", symbol: "house"),
                PropertyItem(title: "Search", symbol: "magnifyingglass"),
                PropertyItem(title: "Profile", symbol: "person"),
            ], maximum: 5, label: "Tabs", spokenName: "tabs", outline: .words)
                .described("Its tabs, left to right, each a title and an SF Symbol."),
            .selection(into: .items, label: "Selected", spokenName: "selected tab", outline: .selected)
                .described("Which tab is chosen, counted from 0."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 56)),
        minimumSize: CGSize(width: 120, height: 44),
        hasFixedHeight: true,
        natural: .widthOffered(ideal: 353, height: 56),
        runsAcross: true,
        fillsWrittenWidth: true,
        staysPinned: true,
        traits: [.fill],
        library: LibraryEntry(section: .navigation, position: 20, variants: [
            LibraryVariant(id: "tabBar", name: "Tab Bar", keywords: ["tabs", "tab view", "bottom navigation", "navigation", "dock"]),
        ]),
        a2ui: A2UIMapping(component: "LayerTabBar", fields: [
            .init(name: "items", source: .property(.items), form: .items),
            .init(name: "selection", source: .property(.selection), form: .integer),
        ]),
        recipe: Recipe(
            root: .init(view: .tabBar(items: .property(.items), selection: .property(.selection)), modifiers: [
                .tintIfNotItsKinds,
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
