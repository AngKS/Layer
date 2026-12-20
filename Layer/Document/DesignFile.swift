import Foundation
import PencilKit
import UniformTypeIdentifiers

extension UTType {
    static let layerDesign = UTType(exportedAs: "kahshin.layer.design")
}

extension TreeContent {
    var imageIDs: Set<UUID> {
        var ids: Set<UUID> = []
        forEachNode { node in
            if let id = node.content.imageID { ids.insert(id) }
        }
        return ids
    }

    var unreadNames: Set<String> {
        var names = unknownKeys.strings.union(manifestUnknownKeys.strings)
        names.formUnion(settings.unknownKeys.strings)
        names.formUnion(settings.tokens.unknownKeys.strings)
        for device in settings.customDevices where !device.unknownKeys.values.isEmpty { names.formUnion(device.unknownKeys.strings) }
        for json in settings.unreadDevices { names.formUnion(json.strings) }
        for unread in unreadCanvas { names.formUnion(unread.raw.strings) }
        for unread in unreadScreens { names.formUnion(unread.raw.strings) }
        func visit(_ node: LayerNode) {
            if !node.unknownKeys.values.isEmpty { names.formUnion(node.unknownKeys.strings) }
            for keys in node.unknownPartKeys.values { names.formUnion(keys.strings) }
            for unread in node.unreadChildren { names.formUnion(unread.raw.strings) }
            node.children.forEach(visit)
        }
        for screen in screens {
            if !screen.unknownKeys.values.isEmpty { names.formUnion(screen.unknownKeys.strings) }
            visit(screen.root)
        }
        canvas.forEach(visit)
        return names
    }

    fileprivate func forEachNode(_ body: (LayerNode) -> Void) {
        func visit(_ node: LayerNode) {
            body(node)
            for child in node.children { visit(child) }
        }
        for screen in screens { screen.root.children.forEach(visit) }
        canvas.forEach(visit)
    }
}

struct DesignFile: Sendable {
    enum ReadError: LocalizedError, Equatable {
        case olderVersion(Int)
        case newerVersion(Int)
        case unreadable
        case missingInk

        init(_ error: TreeManifest.ReadError) {
            switch error {
            case .olderVersion(let version): self = .olderVersion(version)
            case .newerVersion(let version): self = .newerVersion(version)
            case .unreadable: self = .unreadable
            }
        }

        var errorDescription: String? {
            switch self {
            case .olderVersion: TreeManifest.ReadError.olderVersion(0).errorDescription
            case .newerVersion: TreeManifest.ReadError.newerVersion(0).errorDescription
            case .unreadable: TreeManifest.ReadError.unreadable.errorDescription
            case .missingInk: "This design is missing a drawing's ink, so it can't be opened."
            }
        }
    }

    static let currentVersion = TreeManifest.version

    var version = currentVersion
    var content = TreeContent()
    var drawing: PKDrawing { content.visibleInk }
    var images: [String: Data] = [:]
    var preview: Data?
    var fileName: String?
    var unreadInk: [String: Data] = [:]
    var unknownParts: [String: PackagePart] = [:]

    init(content: TreeContent = TreeContent(), drawing: PKDrawing = PKDrawing(), images: [String: Data] = [:]) {
        self.content = content
        self.content.adopt(drawing)
        self.images = images
    }

    init(wrapper: FileWrapper) throws {
        guard wrapper.isDirectory else { throw Self.refusal(ofSingleFile: wrapper.regularFileContents) }
        let parts = wrapper.fileWrappers ?? [:]
        guard let data = parts[DesignPackage.design]?.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.init()
        (content, fileName) = try Self.read(data)
        let ink = parts[DesignPackage.ink]?.fileWrappers ?? [:]
        for index in content.canvas.indices where content.canvas[index].kind == .drawing {
            guard let strokes = ink[content.canvas[index].id.uuidString]?.regularFileContents else { throw ReadError.missingInk }
            content.canvas[index].content.ink = strokes
        }
        let named = content.unreadNames
        for (name, strokes) in ink where named.contains(name) {
            unreadInk[name] = strokes.regularFileContents
        }
        for (name, part) in parts where !Self.knownParts.contains(name) {
            unknownParts[name] = PackagePart(part)
        }
        for (name, picture) in parts[DesignPackage.images]?.fileWrappers ?? [:] {
            images[name] = picture.regularFileContents
        }
        preview = parts[DesignPackage.quickLook]?.fileWrappers?[DesignPackage.thumbnail]?.regularFileContents
    }

    private static func read(_ data: Data) throws -> (content: TreeContent, fileName: String?) {
        do {
            var (tree, fileName) = try TreeManifest.decode(data)
            TreeRules.apply(to: &tree, after: nil)
            return (tree, fileName)
        } catch let error as TreeManifest.ReadError {
            throw ReadError(error)
        }
    }

    private static func refusal(ofSingleFile data: Data?) -> ReadError {
        guard let data, let header = try? JSONDecoder().decode(SingleFileHeader.self, from: data) else { return .unreadable }
        return .olderVersion(header.version)
    }

    private struct SingleFileHeader: Decodable {
        var version: Int
    }

    func wrapper(replacing existing: FileWrapper? = nil) throws -> FileWrapper {
        let old = existing?.isDirectory == true ? existing?.fileWrappers ?? [:] : [:]
        var parts: [String: FileWrapper] = [:]

        let design = try TreeManifest.encode(content, fileName: fileName, version: version)
        parts[DesignPackage.design] = Self.file(design, named: DesignPackage.design, onDisk: old[DesignPackage.design])

        let savedInk = old[DesignPackage.ink]?.fileWrappers ?? [:]
        var ink: [String: FileWrapper] = [:]
        content.forEachNode { drawing in
            guard drawing.kind == .drawing, let strokes = drawing.content.ink else { return }
            let name = drawing.id.uuidString
            ink[name] = Self.file(strokes, named: name, onDisk: savedInk[name])
        }
        let named = content.unreadNames
        for (name, strokes) in unreadInk where ink[name] == nil && named.contains(name) {
            ink[name] = Self.file(strokes, named: name, onDisk: savedInk[name])
        }
        if !ink.isEmpty {
            parts[DesignPackage.ink] = Self.folder(ink, named: DesignPackage.ink)
        }

        let shown = Set(content.imageIDs.map(\.uuidString)).union(named)
        let savedPictures = old[DesignPackage.images]?.fileWrappers ?? [:]
        var pictures: [String: FileWrapper] = [:]
        for (name, data) in images where shown.contains(name) {
            pictures[name] = savedPictures[name] ?? Self.file(data, named: name, onDisk: nil)
        }
        if !pictures.isEmpty {
            parts[DesignPackage.images] = Self.folder(pictures, named: DesignPackage.images)
        }

        if let preview {
            let saved = old[DesignPackage.quickLook]?.fileWrappers?[DesignPackage.thumbnail]
            parts[DesignPackage.quickLook] = Self.folder(
                [DesignPackage.thumbnail: Self.file(preview, named: DesignPackage.thumbnail, onDisk: saved)],
                named: DesignPackage.quickLook
            )
        }

        for name in Set(unknownParts.keys).union(old.keys) where !Self.knownParts.contains(name) {
            parts[name] = old[name] ?? unknownParts[name]?.wrapper(named: name)
        }
        return FileWrapper(directoryWithFileWrappers: parts)
    }

    private static let knownParts: Set<String> = [
        DesignPackage.design, DesignPackage.ink, DesignPackage.images, DesignPackage.quickLook,
    ]

    private static func file(_ data: Data, named name: String, onDisk saved: FileWrapper?) -> FileWrapper {
        if let saved, saved.isRegularFile, saved.regularFileContents == data { return saved }
        let wrapper = FileWrapper(regularFileWithContents: data)
        wrapper.preferredFilename = name
        return wrapper
    }

    private static func folder(_ children: [String: FileWrapper], named name: String) -> FileWrapper {
        let wrapper = FileWrapper(directoryWithFileWrappers: children)
        wrapper.preferredFilename = name
        return wrapper
    }

    nonisolated static func content(at url: URL) throws -> TreeContent {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw CocoaError(.fileNoSuchFile)
        }
        guard isDirectory.boolValue else { throw refusal(ofSingleFile: try Data(contentsOf: url)) }
        return try read(Data(contentsOf: url.appendingPathComponent(DesignPackage.design))).content
    }
}

enum PackagePart: Equatable, Sendable {
    case file(Data)
    case folder([String: PackagePart])

    init?(_ wrapper: FileWrapper) {
        if wrapper.isRegularFile, let data = wrapper.regularFileContents {
            self = .file(data)
        } else if wrapper.isDirectory {
            self = .folder((wrapper.fileWrappers ?? [:]).compactMapValues(PackagePart.init))
        } else {
            return nil
        }
    }

    func wrapper(named name: String) -> FileWrapper {
        let wrapper = switch self {
        case .file(let data):
            FileWrapper(regularFileWithContents: data)
        case .folder(let parts):
            FileWrapper(directoryWithFileWrappers: Dictionary(uniqueKeysWithValues: parts.map { ($0.key, $0.value.wrapper(named: $0.key)) }))
        }
        wrapper.preferredFilename = name
        return wrapper
    }
}
