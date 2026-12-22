import PencilKit
import SwiftUI
import UIKit

struct ShareMenu: View {
    @Environment(AppModel.self) private var model
    @State private var picture: SharedPicture?
    @State private var problem: String?
    @State private var isPreparing = false

    var body: some View {
        Menu {
            let tree = model.store.tree
            if model.canvasMode == .flow || model.isPreviewing {
                Section {
                    Button("Test on Device", systemImage: "qrcode") { model.testFlowOnDevice() }
                        .disabled(tree.screens.isEmpty)
                }
            }
            if let screen = sharedScreen(in: tree) {
                let shared = SharedScreen(screen, in: tree)
                ShareLink(item: shared.code, preview: SharePreview(shared.codeFileName)) {
                    Label("SwiftUI Code", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Button {
                    do {
                        picture = try SharedPicture.a2ui(shared.a2ui)
                    } catch {
                        problem = SharedA2UI.problem
                    }
                } label: {
                    Label("A2UI JSON", systemImage: "curlybraces")
                }
            }
            if tree.screens.count > 1 {
                Button("SwiftUI Files for All Screens", systemImage: "doc.on.doc") {
                    if let files = SharedPicture.codeFiles(for: model.store.tree) { picture = files }
                }
            }
            ForEach(ShareItem.offered(for: model), id: \.self) { item in
                Button(item.title, systemImage: item.symbol) { share(item) }
            }
        } label: {
            ToolIcon(symbol: "square.and.arrow.up")
                .opacity(isPreparing ? 0 : 1)
                .overlay { if isPreparing { ProgressView() } }
        }
        .disabled(isPreparing)
        .accessibilityLabel("Share")
        .popover(item: $picture) { picture in
            ActivityView(items: picture.urls, whenClosed: picture.whenClosed)
        }
        .alert(problem ?? "", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            Button("OK", role: .cancel) {}
        }
    }

    private func sharedScreen(in tree: TreeContent) -> TreeScreen? {
        if case .screen(let id) = model.selection, let screen = tree.screens.first(where: { $0.id == id }) { return screen }
        return tree.screens.first
    }

    private func share(_ item: ShareItem) {
        Task {
            isPreparing = true
            defer { isPreparing = false }
            do {
                guard let url = try await item.file(for: model) else {
                    problem = item.problem
                    return
                }
                picture = SharedPicture(urls: [url]) { item.cleanUp(url) }
            } catch {
                problem = item.problem
            }
        }
    }
}

struct SharedScreen {
    let code: SharedSwiftUICode
    let codeFileName: String
    let a2ui: SharedA2UI

    init(_ screen: TreeScreen, in tree: TreeContent) {
        let context = SwiftUICodeGenerator.Context(tree)
        code = SharedSwiftUICode(screen: screen, context: context, settings: tree.settings.code)
        codeFileName = SwiftUICodeGenerator.fileName(for: screen, in: context)
        a2ui = SharedA2UI(screen: screen, typeName: context.typeName(of: screen))
    }
}

struct SharedSwiftUICode: Transferable, Sendable {
    let screen: TreeScreen
    let context: SwiftUICodeGenerator.Context
    let settings: CodeSettings

    init(screen: TreeScreen, context: SwiftUICodeGenerator.Context, settings: CodeSettings) {
        self.screen = screen
        self.context = context
        self.settings = settings
    }

    var source: String {
        SwiftUICodeGenerator.code(for: screen, in: context, settings: settings)
    }

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: \.source)
    }
}

struct SharedA2UI: Sendable {
    let screen: TreeScreen
    let typeName: String

    init(screen: TreeScreen, typeName: String) {
        self.screen = screen
        self.typeName = typeName
    }

    var data: Data { A2UIExporter.document(for: screen, surfaceID: typeName) }

    var fileName: String { typeName + ".a2ui.json" }

    static let folderPrefix = "A2UI-"

    static let problem = "Layer couldn't write the screen's A2UI to share."

    func write(in temporary: URL = FileManager.default.temporaryDirectory) throws -> URL {
        let folder = try ShareFolder.make(Self.folderPrefix, in: temporary)
        do {
            let url = folder.appendingPathComponent(fileName)
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}

enum ShareFolder {
    static func make(_ prefix: String, in temporary: URL) throws -> URL {
        let folder = temporary.appendingPathComponent(prefix + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func remove(holding file: URL, prefix: String) {
        let folder = file.deletingLastPathComponent()
        guard folder.lastPathComponent.hasPrefix(prefix) else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}

enum ShareItem: Hashable {
    case picture, designFile

    var title: String {
        switch self {
        case .picture: "Image of Board"
        case .designFile: "Design File"
        }
    }

    var symbol: String {
        switch self {
        case .picture: "photo"
        case .designFile: "doc"
        }
    }

    var problem: String {
        switch self {
        case .picture: "Nothing on the board to share."
        case .designFile: "Couldn't copy the design."
        }
    }

    @MainActor static func offered(for model: AppModel) -> [ShareItem] {
        model.fileURL == nil ? [.picture] : [.picture, .designFile]
    }

    @MainActor func file(for model: AppModel) async throws -> URL? {
        switch self {
        case .picture: await BoardSnapshot.file(of: model)
        case .designFile: try await model.fileToShare()
        }
    }

    func cleanUp(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        guard self == .designFile, folder.lastPathComponent.hasPrefix(Self.copyPrefix) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    static let copyPrefix = "Design-"

    static func clearOldCopies(in temporary: URL) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let folders = (try? FileManager.default.contentsOfDirectory(at: temporary, includingPropertiesForKeys: Array(keys))) ?? []
        let cutoff = Date.now.addingTimeInterval(-600)
        for folder in folders where folder.lastPathComponent.hasPrefix(copyPrefix) {
            guard let made = try? folder.resourceValues(forKeys: keys).contentModificationDate, made < cutoff else { continue }
            try? FileManager.default.removeItem(at: folder)
        }
    }
}

struct SharedPicture: Identifiable {
    let urls: [URL]
    let id = UUID()
    var whenClosed: (@Sendable () -> Void)?

    static func a2ui(_ shared: SharedA2UI, in temporary: URL = FileManager.default.temporaryDirectory) throws -> SharedPicture {
        let url = try shared.write(in: temporary)
        return SharedPicture(urls: [url]) { ShareFolder.remove(holding: url, prefix: SharedA2UI.folderPrefix) }
    }

    static func codeFiles(for design: TreeContent, in temporary: URL = FileManager.default.temporaryDirectory) -> SharedPicture? {
        guard let urls = CodeFiles.write(design, in: temporary) else { return nil }
        return SharedPicture(urls: urls) {
            if let file = urls.first { ShareFolder.remove(holding: file, prefix: CodeFiles.folderPrefix) }
        }
    }
}

enum CodeFiles {
    static let folderPrefix = "SwiftUI-"

    static func write(_ design: TreeContent, in temporary: URL = FileManager.default.temporaryDirectory) -> [URL]? {
        guard let folder = try? ShareFolder.make(folderPrefix, in: temporary) else { return nil }
        do {
            return try SwiftUICodeGenerator.files(for: design, settings: design.settings.code).map { file in
                let url = folder.appendingPathComponent(file.name)
                try Data(file.source.utf8).write(to: url, options: .atomic)
                return url
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    var whenClosed: (@Sendable () -> Void)?

    func makeUIViewController(context: Context) -> UIActivityViewController {
        Self.controller(sharing: items, whenClosed: whenClosed)
    }

    static func controller(sharing items: [Any], whenClosed: (@Sendable () -> Void)?) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in whenClosed?() }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

@MainActor
enum BoardSnapshot {
    static func thumbnail(of model: AppModel) async -> Data? {
        guard let parts = await thumbnailParts(of: model) else { return nil }
        return await Task.detached(priority: .utility) { parts.thumbnail() }.value
    }

    static func thumbnailParts(of model: AppModel) async -> Parts? {
        await parts(of: model, longestSide: 480, aspect: 0.8...1.25)
    }

    nonisolated struct Capture: @unchecked Sendable {
        let tree: TreeContent
        let images: ImageLibrary
        let contentBounds: CGRect?
        let background: RGBColor
        let longestSide: CGFloat
        let aspect: ClosedRange<CGFloat>?
    }

    nonisolated struct InkLayout: Sendable {
        let drawing: PKDrawing?
        let area: CGRect
        let scale: CGFloat
    }

    nonisolated struct Parts: @unchecked Sendable {
        let design: UIImage
        let drawing: PKDrawing?
        let area: CGRect
        let scale: CGFloat

        func image() -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = true
            return UIGraphicsImageRenderer(size: area.size, format: format).image { _ in
                design.draw(in: CGRect(origin: .zero, size: area.size))
                drawing?.image(from: area, scale: scale).draw(in: CGRect(origin: .zero, size: area.size))
            }
        }

        func thumbnail() -> Data? {
            image().jpegData(compressionQuality: 0.8)
        }

        func png() -> Data? {
            image().pngData()
        }
    }

    static func capture(of model: AppModel, longestSide: CGFloat, aspect: ClosedRange<CGFloat>?) -> Capture {
        Capture(
            tree: model.store.tree,
            images: model.images,
            contentBounds: model.store.contentBounds,
            background: model.store.canvas.resolvedBackground,
            longestSide: longestSide,
            aspect: aspect
        )
    }

    nonisolated static func inkLayout(of capture: Capture) -> InkLayout? {
        let drawing = capture.tree.visibleInk
        let ink = drawing.strokes.isEmpty ? nil : drawing.bounds
        guard var area = (capture.contentBounds.map { ink?.union($0) ?? $0 } ?? ink)?.insetBy(dx: -40, dy: -40).integral else { return nil }
        if let aspect = capture.aspect {
            let width = max(area.width, area.height * aspect.lowerBound)
            let height = max(area.height, area.width / aspect.upperBound)
            area = area.insetBy(dx: (area.width - width) / 2, dy: (area.height - height) / 2).integral
        }
        let scale = min(2, capture.longestSide / max(area.width, area.height))
        return InkLayout(drawing: ink == nil ? nil : drawing, area: area, scale: scale)
    }

    static func png(of model: AppModel, offTheMainThread: @escaping @Sendable () async -> Void = {}) async -> Data? {
        guard let parts = await parts(of: model, longestSide: 4096, aspect: nil) else { return nil }
        return await Task.detached(priority: .userInitiated) {
            await offTheMainThread()
            return parts.png()
        }.value
    }

    private static func parts(of model: AppModel, longestSide: CGFloat, aspect: ClosedRange<CGFloat>?) async -> Parts? {
        let capture = capture(of: model, longestSide: longestSide, aspect: aspect)
        guard let layout = await Task.detached(priority: .userInitiated, operation: { inkLayout(of: capture) }).value else { return nil }
        guard let design = render(capture, layout: layout) else { return nil }
        return Parts(design: design, drawing: layout.drawing, area: layout.area, scale: layout.scale)
    }

    private static func render(_ capture: Capture, layout: InkLayout) -> UIImage? {
        let tree = capture.tree
        let tokens = tree.settings.tokens
        let board = ZStack(alignment: .topLeading) {
            ForEach(tree.screens) { screen in
                ScreenView(screen: screen, device: tree.device(of: screen), tokens: tokens, showsName: tree.settings.showsFrameNames,
                           components: tree.components)
                    .equatable()
                    .offset(x: screen.origin.x, y: screen.origin.y)
            }
            ForEach(tree.canvas) { node in
                CanvasNodeView(node: node, tokens: tokens, components: tree.components)
                    .equatable()
                    .zIndex(node.kind == .drawing ? 1 : 0)
            }
        }
        .offset(x: -layout.area.minX, y: -layout.area.minY)
        .frame(width: layout.area.width, height: layout.area.height, alignment: .topLeading)
        .background(capture.background.color)
        .environment(capture.images)

        let renderer = ImageRenderer(content: board)
        renderer.scale = layout.scale
        return renderer.uiImage
    }

    static func file(of model: AppModel) async -> URL? {
        guard let data = await png(of: model) else { return nil }
        let name = (model.chosenName ?? "Board").replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name).appendingPathExtension("png")
        return await Task.detached(priority: .userInitiated) { () -> URL? in
            do {
                try data.write(to: url, options: .atomic)
                return url
            } catch {
                return nil
            }
        }.value
    }
}
