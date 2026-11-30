import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// A screen holding a tab bar is written as a `TabView` (plan 4, Task 10, call 9): `Tab(_:systemImage:value:)` for each
/// item, the screen's other content in the chosen tab, every other tab a `Text` of its title, in both layouts.
@Suite struct TabViewCodeTests {
    private typealias Tests = SwiftUIExportTests

    private static func bar(_ titles: [String] = ["Home", "Search"], selection: Int = 0, tint: RGBColor? = nil,
                            frame: CGRect? = nil) -> LayerNode {
        var node = Tests.leaf(.tabBar, frame: frame)
        node.set(.items, to: .items(titles.map { PropertyItem(title: $0, symbol: TabSymbols.guess($0) ?? TabSymbols.fallback) }))
        node.set(.selection, to: .number(Double(selection)))
        if let tint { node.style.tint = tint }
        return node
    }

    private static let column = Tests.stack(.vertical, spacing: 16)

    private static func columnScreen(_ children: [LayerNode]) -> TreeContent {
        Tests.design(column, children)
    }

    private static func lines(_ content: TreeContent, settings: CodeSettings = CodeSettings()) -> [String] {
        Tests.lines(Tests.code(content, settings: settings))
    }

    /// The lines of the body, from its first.
    private static func body(_ lines: [String]) -> ArraySlice<String> {
        guard let start = lines.firstIndex(of: "var body: some View {") else { return [] }
        return lines[(start + 1)...]
    }

    /// The lines inside the tab opened at `line`, to its closing brace.
    private static func tab(_ opening: String, in lines: [String]) -> [String] {
        guard let start = lines.firstIndex(of: opening) else { return [] }
        var depth = 0
        var held: [String] = []
        for line in lines[start...] {
            depth += line.filter { $0 == "{" }.count - line.filter { $0 == "}" }.count
            held.append(line)
            if depth == 0 { break }
        }
        return held
    }

    @Test func aColumnScreenWithATabBarIsATabView() {
        let lines = Self.lines(Self.columnScreen([Tests.leaf(.title, "Feed"), Self.bar()]))
        #expect(Self.body(lines).first == "TabView(selection: .constant(0)) {")
        let home = Self.tab(#"Tab("Home", systemImage: "house", value: 0) {"#, in: lines)
        #expect(home.dropFirst().first?.hasPrefix("VStack(") == true, "\(home)")
        #expect(home.contains(#"Text("Feed")"#))
        let search = Self.tab(#"Tab("Search", systemImage: "magnifyingglass", value: 1) {"#, in: lines)
        #expect(search == [#"Tab("Search", systemImage: "magnifyingglass", value: 1) {"#, #"Text("Search")"#, "}"])
        #expect(!lines.contains { $0.contains("HStack(spacing: 0)") || $0.contains(".safeAreaInset") })
    }

    /// Each tab's symbol is written as the canvas draws it (`SystemSymbol.resolve`): a loose name as the symbol it names,
    /// one SF Symbols doesn't have as the placeholder.
    @Test func aTabsSymbolIsWrittenAsDrawn() {
        var bar = Tests.leaf(.tabBar)
        bar.set(.items, to: .items([PropertyItem(title: "Down", symbol: "arrow down"), PropertyItem(title: "Odd", symbol: "nope.nope")]))
        let lines = Self.lines(Self.columnScreen([Tests.leaf(.title, "Feed"), bar]))
        let down = SystemSymbol.resolve("arrow down"), odd = SystemSymbol.resolve("nope.nope")
        #expect(down != "arrow down" && odd != "nope.nope")
        #expect(lines.contains("Tab(\"Down\", systemImage: \"\(down)\", value: 0) {"), "\(lines)")
        #expect(lines.contains("Tab(\"Odd\", systemImage: \"\(odd)\", value: 1) {"), "\(lines)")
    }

    @Test func theChosenTabHoldsTheContent() {
        let lines = Self.lines(Self.columnScreen([Tests.leaf(.title, "Feed"), Self.bar(selection: 1)]))
        #expect(Self.body(lines).first == "TabView(selection: .constant(1)) {")
        #expect(Self.tab(#"Tab("Home", systemImage: "house", value: 0) {"#, in: lines)
            == [#"Tab("Home", systemImage: "house", value: 0) {"#, #"Text("Home")"#, "}"])
        #expect(Self.tab(#"Tab("Search", systemImage: "magnifyingglass", value: 1) {"#, in: lines).contains(#"Text("Feed")"#))
    }

    @Test func otherPinsStayInTheirInsetAboveTheBar() {
        let pay = FormCodeTests.pinned(FormCodeTests.button("Pay"))
        let lines = Self.lines(Self.columnScreen([Tests.leaf(.title, "Checkout"), pay, Self.bar()]))
        let home = Self.tab(#"Tab("Home", systemImage: "house", value: 0) {"#, in: lines)
        #expect(home.contains { $0.hasPrefix(".safeAreaInset(edge: .bottom") }, "\(home)")
        #expect(home.contains(#"Text("Pay")"#))
    }

    @Test func aFreeScreenWithATabBarIsATabView() {
        let title = Tests.leaf(.title, "Feed", frame: CGRect(x: 20, y: 80, width: 228, height: 40))
        let content = Tests.design(.free, [title, Self.bar(frame: CGRect(x: 20, y: 600, width: 353, height: 56))])
        let lines = Self.lines(content)
        #expect(Self.body(lines).first == "TabView(selection: .constant(0)) {")
        #expect(Self.tab(#"Tab("Home", systemImage: "house", value: 0) {"#, in: lines).contains(#"Text("Feed")"#))
        let writer = SwiftUICodeGenerator.ScreenWriter(screen: content.screens[0], context: SwiftUICodeGenerator.Context(content),
                                                       settings: CodeSettings())
        #expect(writer.items(of: content.screens[0].root).map(\.node.id) == [title.id])
        #expect(writer.tabBar(of: content.screens[0].root)?.kind == .tabBar)
    }

    @Test func exactPositionsAreATabViewToo() {
        let content = Self.columnScreen([Tests.leaf(.title, "Feed"), Self.bar()])
        let bar = content.screens[0].root.children.last!
        let lines = Self.lines(content, settings: CodeSettings(layout: .absolute))
        #expect(Self.body(lines).first == "TabView(selection: .constant(0)) {")
        let offset = ".offset(x: \(SwiftUICodeGenerator.number(bar.frame.minX)), y: \(SwiftUICodeGenerator.number(bar.frame.minY)))"
        #expect(!lines.contains(offset), "\(lines)")
        #expect(!lines.contains { $0.contains("HStack(spacing: 0)") })
    }

    @Test func aNavigationTitleIsInsideTheChosenTab() {
        let lines = Self.lines(Self.columnScreen([Tests.leaf(.title, "Feed"), Self.bar()]),
                               settings: CodeSettings(usesNavigationTitle: true))
        let home = Self.tab(#"Tab("Home", systemImage: "house", value: 0) {"#, in: lines)
        #expect(home.dropFirst().first == "NavigationStack {", "\(home)")
        #expect(home.contains(#".navigationTitle("Feed")"#))
    }

    @Test func aTintedBarTintsTheTabView() {
        let red = Self.lines(Self.columnScreen([Tests.leaf(.title, "Feed"), Self.bar(tint: RGBColor(hex: 0xFF0000))]))
        let body = Array(Self.body(red))
        let close = Self.tab("TabView(selection: .constant(0)) {", in: body).count
        #expect(body.indices.contains(close) && body[close] == ".tint(\(SwiftUICodeGenerator.color(RGBColor(hex: 0xFF0000))))",
                "\(body)")
        let own = Self.lines(Self.columnScreen([Tests.leaf(.title, "Feed"), Self.bar(tint: ElementKind.tabBar.spec.tint)]))
        #expect(!own.contains { $0.hasPrefix(".tint(") })
    }

    @Test func aHiddenTabBarWritesNoTabView() {
        var hidden = Self.bar()
        hidden.isHidden = true
        let lines = Self.lines(Self.columnScreen([Tests.leaf(.title, "Feed"), hidden]))
        #expect(!lines.contains { $0.contains("TabView") || $0.hasPrefix("Tab(") })
    }
}
