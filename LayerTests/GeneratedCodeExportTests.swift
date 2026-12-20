import CoreGraphics
import Foundation
@testable import Layer
import Testing

private final class CodeOutBundleMarker {}

@Suite(.enabled(if: ProcessInfo.processInfo.environment["LAYER_CODE_OUT"] != nil))
struct GeneratedCodeExportTests {
    private static let outputFolder = ProcessInfo.processInfo.environment["LAYER_CODE_OUT"]
    private typealias Generator = SwiftUICodeGenerator
    private typealias Tests = SwiftUIExportTests

    private static func fixtures() throws -> [(name: String, content: TreeContent)] {
        let bundle = Bundle(for: CodeOutBundleMarker.self)
        let urls = (bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("design-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try urls.map { url in
            var content = try TreeManifest.decode(try Data(contentsOf: url)).content
            TreeRules.apply(to: &content, after: nil)
            return (url.deletingPathExtension().lastPathComponent, content)
        }
    }

    private static func everyLeaf(frames: Bool) -> [LayerNode] {
        let kinds = ElementKind.allCases.filter { $0 != .group && $0 != .card }
        return kinds.enumerated().map { index, kind in
            var node = Tests.leaf(kind, frame: frames ? CGRect(x: 20, y: 80 + CGFloat(index) * 44, width: 300, height: 40) : nil)
            if kind == .symbol { node.content.symbol = "star.fill" }
            if kind == .shape { node.content.shape = .star }
            return node
        }
    }

    private static let column = Tests.stack(.vertical, spacing: 16)
    private static let fillColumn = Tests.stack(.vertical, spacing: 16, alignment: .fill)

    private static func screens(_ specs: [(name: String, device: String?, layout: LayerNode.Layout, children: [LayerNode])],
                                tokens: DesignTokens = .standard) -> TreeContent {
        Tests.design(specs.map { ($0.layout, $0.children) }, devices: specs.map(\.device), names: specs.map(\.name), tokens: tokens)
    }

    private static func demo() -> TreeContent {
        let frames: [(ElementKind, CGRect)] = [
            (.button, CGRect(x: 20, y: 744, width: 353, height: 50)), (.title, CGRect(x: 82, y: 112, width: 228, height: 40)),
            (.image, CGRect(x: 30, y: 184, width: 333, height: 368)), (.body, CGRect(x: 48, y: 580, width: 297, height: 44)),
        ]
        return screens([("Screen 1", nil, .free, frames.map { Tests.leaf($0.0, frame: $0.1) })])
    }

    private static func awkwardNodes(frames: Bool) -> [LayerNode] {
        func at(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect? { frames ? CGRect(x: x, y: y, width: width, height: height) : nil }
        var turned = Tests.leaf(.body, frame: at(40, 620, 200, 40))
        turned.rotation = 30
        var turnedImage = Tests.leaf(.image, frame: at(200, 560, 120, 120))
        turnedImage.rotation = 270
        var hidden = Tests.leaf(.body, "Not in the code", frame: at(20, 520, 200, 40))
        hidden.isHidden = true
        var quoted = Tests.leaf(.title, #"Say "hi" \ 👋"#, frame: at(20, 70, 300, 40))
        quoted.name = #"The "big" one 🎉"#
        var emoji = Tests.leaf(.body, "Line one\nLine two 🧪", frame: at(20, 130, 300, 40))
        emoji.name = "Cards 🃏\nsecond line"
        return [quoted, emoji, hidden, turned, turnedImage]
    }

    private static func stretching() -> [LayerNode] {
        let stretchedRow = Tests.container(.group, Tests.stack(.horizontal, spacing: 8, alignment: .fill),
                                           [Tests.text("One"), Tests.text("Two"), Tests.leaf(.button, "Go")])
        let stretchedColumn = Tests.container(.group, Tests.stack(.vertical, spacing: 4, alignment: .fill),
                                              [Tests.text("Short"), Tests.text("A longer line")], width: .fit)
        let holder = Tests.container(.group, Tests.stack(.horizontal, spacing: 12), [stretchedColumn, Tests.text("Beside")])
        var tall = Tests.container(.group, Tests.stack(.horizontal, spacing: 24, alignment: .fill), [Tests.text("Tall")], height: .fixed)
        tall.frame.size.height = 80
        let fills = Tests.container(.group, Tests.stack(.horizontal, spacing: 8, alignment: .center),
                                    [Tests.text("Left"), Tests.container(.group, Tests.stack(.vertical, spacing: 4, alignment: .fill),
                                                                         [Tests.leaf(.textField), Tests.leaf(.toggle),
                                                                          Tests.leaf(.button, "Save"), Tests.leaf(.button, "Cancel")])])
        let justified = [LayerNode.Justify.spaceBetween, .center, .end, .spaceAround, .spaceEvenly].map { justify in
            Tests.container(.group, Tests.stack(.horizontal, spacing: 8, alignment: .center, justify: justify),
                            [Tests.text("A"), Tests.text("B"), Tests.leaf(.toggle)])
        }
        let grids = [LayerNode.Edge3.start, .center, .end].map { edge in
            Tests.container(.group, .grid(LayerNode.Grid(columns: 2, columnSpacing: 12, rowSpacing: 8,
                                                         alignment: LayerNode.Alignment(horizontal: edge, vertical: edge))),
                            (1...4).map { Tests.text("Cell \($0)") })
        }
        let overlays = [LayerNode.Edge3.start, .center, .end].map { edge in
            Tests.container(.group, .overlay(LayerNode.Alignment(horizontal: edge, vertical: edge)),
                            [Tests.leaf(.image), Tests.leaf(.title, "Over")], height: .fixed)
        }
        let cards = Tests.container(.card, Tests.stack(.vertical, spacing: 8), [Tests.leaf(.title, "Card"),
                                    Tests.container(.card, Tests.stack(.horizontal, spacing: 8), [Tests.leaf(.avatar), Tests.text("Nested")])])
        let carousel = (1...5).map { index in
            var card = Tests.container(.card, Tests.stack(.vertical, spacing: 8), [Tests.leaf(.image), Tests.text("Card \(index)")],
                                       width: .fixed)
            card.frame.size.width = 160
            return card
        }
        var scrolling = Tests.container(.group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 12, alignment: .fill, scrolls: true)),
                                        carousel)
        scrolling.padding = LayerNode.Padding(top: 0, leading: 16, bottom: 8, trailing: 16)
        let chips = Tests.container(.group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 8, scrolls: true)),
                                    ["All", "Popular", "New", "Nearby", "Saved"].map { Tests.leaf(.button, $0) }, width: .fit)
        var pictures = Tests.container(.group, .stack(LayerNode.Stack(axis: .horizontal, spacing: 12, scrolls: true)),
                                       [Tests.leaf(.image), Tests.leaf(.image), Tests.container(.card, Tests.stack(.vertical, spacing: 8),
                                                                                                [Tests.leaf(.image), Tests.text("Filled")])])
        pictures.padding = LayerNode.Padding(top: 0, leading: 16, bottom: 0, trailing: 16)
        return [stretchedRow, holder, tall, fills] + justified + grids + overlays + [cards, scrolling, chips, pictures]
    }

    private static func designs() throws -> [(name: String, content: TreeContent)] {
        var designs = try fixtures()

        designs.append(("every-leaf-in-a-column", screens([("Column", nil, column, everyLeaf(frames: false) + awkwardNodes(frames: false))])))
        designs.append(("every-leaf-on-a-free-root", screens([("Free", nil, .free, everyLeaf(frames: true) + awkwardNodes(frames: true))])))
        designs.append(("demo-on-a-free-root", demo()))
        designs.append(("stretching-in-a-start-column", screens([("Start", nil, column, stretching())])))
        designs.append(("stretching-in-a-fill-column", screens([("Fill", "ipad", fillColumn, stretching())])))

        let families: [(String, String?)] = [("Phone", "iphone"), ("Tablet", "ipad"), ("Desktop", "macbook-air")]
        func familyScreens(layout: LayerNode.Layout, frames: Bool) -> TreeContent {
            screens(families.map { name, device in
                (name, device, layout, [Tests.leaf(.title, "Hello", frame: frames ? CGRect(x: 20, y: 80, width: 228, height: 40) : nil),
                                        Tests.leaf(.button, "Continue", frame: frames ? CGRect(x: 20, y: 140, width: 160, height: 50) : nil)])
            })
        }
        designs.append(("each-device-on-a-free-root", familyScreens(layout: .free, frames: true)))
        designs.append(("each-device-in-a-column", familyScreens(layout: column, frames: false)))

        let quoted = Tests.leaf(.title, #"Say "hi" \ 👋"#)
        let emoji = Tests.leaf(.body, "Line one\nLine two 🧪")
        designs.append(("clashing-names", screens([("Sign In", nil, column, [quoted]), ("Sign-In", nil, column, [emoji]),
                                                    ("Say \"hi\" 👋", nil, .free, awkwardNodes(frames: true)), ("Empty", nil, column, [])])))

        let grid = Tests.container(.group, .grid(LayerNode.Grid(columns: 2, columnSpacing: 12, rowSpacing: 8)),
                                   (1...4).map { Tests.text("Cell \($0)") })
        designs.append(("names-of-things-the-code-uses", screens([("Design Tokens", nil, column, [Tests.leaf(.title, "Tokens"), Tests.leaf(.button, "Go")]),
                                                                  ("Grid Row", nil, column, [grid])])))

        var ownSizes = DesignTokens.standard
        ownSizes.textSizes = DesignTokens.TextSizes(title: 30, body: 20, text: 21)
        let words = [Tests.leaf(.title, "Title"), Tests.leaf(.body, "Body"), Tests.text("Text")]
        let placed = zip(words, [CGRect(x: 20, y: 80, width: 300, height: 44), CGRect(x: 20, y: 140, width: 300, height: 40),
                                 CGRect(x: 20, y: 200, width: 300, height: 24)]).map { word, frame -> LayerNode in
            var node = word
            node.frame = frame
            (node.width, node.height) = (LayerNode.Sizing(.fixed), LayerNode.Sizing(.fixed))
            return node
        }
        designs.append(("own-text-sizes", screens([("Column", nil, column, words), ("Free", nil, .free, placed)], tokens: ownSizes)))

        let form = FormCodeTests.formDesign()
        designs.append(("pinned-in-a-column", screens([("Pinned", nil, column, form.screens[0].root.children)])))
        designs.append(("pinned-on-a-free-root", screens([("Pinned", nil, .free, form.screens[1].root.children)])))
        func pinnedScreens(layout: LayerNode.Layout, frames: Bool) -> [(name: String, device: String?, layout: LayerNode.Layout, children: [LayerNode])] {
            families.map { name, device in
                (name + (frames ? " Free" : " Column"), device, layout,
                 [Tests.leaf(.title, "Hello", frame: frames ? CGRect(x: 20, y: 80, width: 228, height: 40) : nil),
                  FormCodeTests.pinned(frames ? Tests.leaf(.button, "Continue", frame: CGRect(x: 20, y: 140, width: 160, height: 50))
                                              : FormCodeTests.button("Continue"))])
            }
        }
        designs.append(("pinned-on-each-device", screens(pinnedScreens(layout: column, frames: false) + pinnedScreens(layout: .free, frames: true))))

        let shapes = ["square", "4:3", "16:9", "3:4"]
        let gallery = Tests.container(.group, .grid(LayerNode.Grid(columns: 3, columnSpacing: 8, rowSpacing: 8)),
                                      shapes.map(FormCodeTests.shaped))
        let side = Tests.container(.group, Tests.stack(.horizontal, spacing: 8), [FormCodeTests.shaped("square"), Tests.text("Beside")])
        let loose = shapes.enumerated().map { index, shape -> LayerNode in
            var image = Tests.leaf(.image, frame: CGRect(x: 20, y: 80 + CGFloat(index) * 180, width: 160, height: 120))
            image.content[.aspect] = .text(shape)
            return image
        }
        designs.append(("aspect-images", screens([("Column", nil, column, shapes.map(FormCodeTests.shaped) + [gallery, side]),
                                                  ("Fill", "ipad", fillColumn, shapes.map(FormCodeTests.shaped)),
                                                  ("Free", nil, .free, loose)])))

        let blocks = Catalogue.blocks.map { LayerNode.block($0) } + [
            LayerNode.block(Catalogue.imageGallery, setting: [.columns: .number(4), .count: .number(9), .aspect: .text("4:3")]),
            LayerNode.block(Catalogue.profileHeader, setting: [.actions: .bool(false)]),
            LayerNode.block(Catalogue.statRow, setting: [.count: .number(2)]),
            LayerNode.block(Catalogue.emptyState, setting: [.symbol: .text("magnifyingglass"), .action: .bool(false)]),
            LayerNode.block(Catalogue.searchHeader, setting: [.filters: .bool(false)]),
            LayerNode.block(Catalogue.carousel, setting: [.header: .text("New \"in\" 👟"), .count: .number(8), .aspect: .text("16:9")]),
            LayerNode.block(Catalogue.hero, setting: [.caption: .bool(false)]),
            LayerNode.block(Catalogue.featureList, setting: [.count: .number(6)]),
        ]
        let freeBlocks = Catalogue.blocks.enumerated().map { index, block -> LayerNode in
            var node = LayerNode.block(block, setting: block.id == "bottomActionBar" ? [.secondary: .bool(true)] : [:])
            node.width = LayerNode.Sizing(.fixed)
            if node.height.mode != .fit { node.height = LayerNode.Sizing(.fixed) }
            node.frame = CGRect(x: 20, y: 60 + CGFloat(index) * 150, width: 353, height: 140)
            return node
        }
        designs.append(("every-block", screens([("Column", nil, column, blocks), ("Free", nil, .free, freeBlocks)])))

        func tabBar(frame: CGRect?, tint: RGBColor? = nil) -> LayerNode {
            var bar = Tests.leaf(.tabBar, frame: frame)
            bar.set(.items, to: .items([PropertyItem(title: "Home", symbol: "house"), PropertyItem(title: "Search", symbol: "magnifyingglass"),
                                        PropertyItem(title: "Profile", symbol: "person")]))
            bar.set(.selection, to: .number(1))
            bar.style.tint = tint
            return bar
        }
        func tabScreen(_ name: String, device: String?, free: Bool, tint: RGBColor? = nil)
            -> (name: String, device: String?, layout: LayerNode.Layout, children: [LayerNode]) {
            (name, device, free ? .free : column, [
                Tests.leaf(.title, "Feed", frame: free ? CGRect(x: 20, y: 80, width: 228, height: 40) : nil),
                FormCodeTests.pinned(free ? Tests.leaf(.button, "Post", frame: CGRect(x: 20, y: 500, width: 353, height: 50))
                                          : FormCodeTests.button("Post")),
                tabBar(frame: free ? CGRect(x: 20, y: 600, width: 353, height: 56) : nil, tint: tint),
            ])
        }
        designs.append(("tab-bar-in-a-column", screens([tabScreen("Tabs", device: nil, free: false),
                                                         tabScreen("Tinted", device: nil, free: false, tint: RGBColor(hex: 0xFF0000))])))
        designs.append(("tab-bar-on-a-free-root", screens([tabScreen("Tabs", device: nil, free: true)])))
        designs.append(("tab-bar-on-each-device", screens(families.flatMap { name, device in
            [tabScreen(name + " Column", device: device, free: false), tabScreen(name + " Free", device: device, free: true)]
        })))

        designs.append(("component-showcase", ComponentShowcase.design()))

        var tokenScreen = TreeScreen(name: "Tokens", origin: .zero, scale: 1, deviceID: nil)
        tokenScreen.colorScheme = .dark
        tokenScreen.root.layout = column
        var tokenTitle = Tests.leaf(.title, "Hello")
        tokenTitle.style.textStyle = .title
        tokenTitle.style.textColorToken = .label
        var tokenButton = Tests.leaf(.button, "Continue")
        tokenButton.style.tintToken = .accent
        tokenButton.style.radiusToken = .medium
        tokenScreen.root.children = [tokenTitle, tokenButton]
        var tokenDesign = TreeContent()
        tokenDesign.screens = [tokenScreen]
        designs.append(("token-bound-dark-screen", tokenDesign))
        designs.append(("wave6-components-interactions-states", Self.wave6()))
        return designs
    }

    private static func wave6() -> TreeContent {
        var home = TreeScreen(name: "Home", origin: .zero, scale: 1, deviceID: nil)
        home.root.layout = column
        var detail = TreeScreen(name: "Detail", origin: CGPoint(x: 500, y: 0), scale: 1, deviceID: nil)
        detail.root.layout = column
        var sheet = TreeScreen(name: "Sheet", origin: CGPoint(x: 1000, y: 0), scale: 1, deviceID: nil)
        sheet.root.layout = column
        var cover = TreeScreen(name: "Cover", origin: CGPoint(x: 1500, y: 0), scale: 1, deviceID: nil)
        cover.root.layout = column
        var tab = TreeScreen(name: "Tab", origin: CGPoint(x: 2000, y: 0), scale: 1, deviceID: nil)
        tab.root.layout = column
        var title = Tests.leaf(.title, "Welcome")
        var open = Tests.leaf(.button, "Open")
        open.interaction = .push(screenID: detail.id)
        var more = Tests.leaf(.button, "More")
        more.interaction = .presentSheet(screenID: sheet.id)
        var rise = Tests.leaf(.button, "Rise")
        rise.interaction = .fullScreenCover(screenID: cover.id)
        var jump = Tests.leaf(.button, "Jump")
        jump.interaction = .switchTab(screenID: tab.id)
        var disabled = Tests.leaf(.button, "Wait")
        disabled.controlState = .disabled
        var selected = Tests.leaf(.button, "Pick")
        selected.controlState = .selected
        var failed = Tests.leaf(.textField, "Email")
        failed.controlState = .error
        var close = Tests.leaf(.button, "Close")
        close.interaction = .dismiss()
        home.root.children = [title, open, more, rise, jump, disabled, selected, failed]
        detail.root.children = [Tests.leaf(.title, "Detail"), close]
        sheet.root.children = [Tests.leaf(.body, "Sheet")]
        cover.root.children = [Tests.leaf(.body, "Cover")]
        tab.root.children = [Tests.leaf(.body, "Tab")]
        var label = Tests.leaf(.title, "Card")
        var root = LayerNode(kind: .group)
        root.layout = column
        root.children = [label]
        let component = UserComponent(name: "Info Card", root: root)
        var instance = LayerNode(kind: .group)
        instance.instance = ComponentInstance(componentID: component.id, overrides: [ComponentOverride(nodeID: label.id, text: "Hello")])
        instance.frame = CGRect(x: 20, y: 360, width: 300, height: 80)
        home.root.children.append(instance)
        var content = TreeContent()
        content.screens = [home, detail, sheet, cover, tab]
        content.components = [component]
        return content
    }

    private static func write(_ files: [(name: String, source: String)], to folder: URL) throws -> Int {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for file in files {
            try file.source.write(to: folder.appendingPathComponent(file.name), atomically: true, encoding: .utf8)
        }
        return files.count
    }

    @Test
    func writesGeneratedCodeForTheCheck() throws {
        let root = URL(fileURLWithPath: try #require(Self.outputFolder), isDirectory: true)
        let designs = try Self.designs()
        #expect(designs.count >= 12)
        var written = 0
        var expected = 0
        for (name, content) in designs {
            let context = Generator.Context(content)
            for layout in CodeSettings.Layout.allCases {
                for usesNavigationTitle in [false, true] {
                    for includesPreview in [true, false] {
                        let settings = CodeSettings(layout: layout, includesPreview: includesPreview, usesNavigationTitle: usesNavigationTitle)
                        let variant = "\(layout.rawValue)-\(usesNavigationTitle ? "title" : "plain")-\(includesPreview ? "preview" : "bare")"
                        let together = root.appendingPathComponent("\(name)--together--\(variant)", isDirectory: true)
                        let files = Generator.files(for: content, settings: settings)
                        written += try Self.write(files, to: together)
                        expected += content.screens.count + (files.contains { $0.name == "DesignTokens.swift" } ? 1 : 0)
                            + (files.contains { $0.name == "UserComponents.swift" } ? 1 : 0)
                        for (index, screen) in content.screens.enumerated() {
                            let source = Generator.code(for: screen, in: context, settings: settings)
                            let alone = root.appendingPathComponent("\(name)--alone-\(index + 1)--\(variant)", isDirectory: true)
                            written += try Self.write([(Generator.fileName(for: screen, in: context), source)], to: alone)
                            expected += 1
                        }
                    }
                }
            }
        }
        written += try Self.write([("ViewTypes.swift", HandMadeRecipes.viewTypesFile())],
                                  to: root.appendingPathComponent("view-types--alone", isDirectory: true))
        expected += 1
        #expect(written == expected)
        #expect(written >= 100)

        let demo = try #require(designs.first { $0.name == "demo-on-a-free-root" })
        #expect(!Generator.files(for: demo.content, settings: CodeSettings()).contains { $0.name == "DesignTokens.swift" })
    }
}
