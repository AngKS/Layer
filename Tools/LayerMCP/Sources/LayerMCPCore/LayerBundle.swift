import Foundation

struct LayerBundle {
    var url: URL
    var content: TreeContent
    var fileName: String?
    var ink: [String: Data]
    var images: [String: Data]
    var extras: [String: Data]

    static func load(from url: URL) throws -> LayerBundle {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw BundleError.notABundle
        }
        let designURL = url.appendingPathComponent(DesignPackage.design)
        let data = try Data(contentsOf: designURL)
        var (content, fileName) = try TreeManifest.decode(data)
        var ink: [String: Data] = [:]
        let inkFolder = url.appendingPathComponent(DesignPackage.ink)
        if let names = try? FileManager.default.contentsOfDirectory(atPath: inkFolder.path) {
            for name in names {
                ink[name] = try Data(contentsOf: inkFolder.appendingPathComponent(name))
            }
        }
        for index in content.canvas.indices where content.canvas[index].kind == .drawing {
            let key = content.canvas[index].id.uuidString
            guard let strokes = ink[key] else { throw BundleError.missingInk }
            content.canvas[index].content.ink = strokes
        }
        TreeRules.apply(to: &content, after: nil)
        var images: [String: Data] = [:]
        let imageFolder = url.appendingPathComponent(DesignPackage.images)
        if let names = try? FileManager.default.contentsOfDirectory(atPath: imageFolder.path) {
            for name in names {
                images[name] = try Data(contentsOf: imageFolder.appendingPathComponent(name))
            }
        }
        return LayerBundle(url: url, content: content, fileName: fileName, ink: ink, images: images, extras: [:])
    }

    func save() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let data = try TreeManifest.encode(content, fileName: fileName)
        try data.write(to: url.appendingPathComponent(DesignPackage.design), options: .atomic)
        var drawings: [String: Data] = [:]
        func visit(_ node: LayerNode) {
            if node.kind == .drawing, let strokes = node.content.ink {
                drawings[node.id.uuidString] = strokes
            }
            node.children.forEach(visit)
        }
        content.screens.forEach { visit($0.root) }
        content.canvas.forEach(visit)
        let inkFolder = url.appendingPathComponent(DesignPackage.ink)
        if drawings.isEmpty {
            try? FileManager.default.removeItem(at: inkFolder)
        } else {
            try FileManager.default.createDirectory(at: inkFolder, withIntermediateDirectories: true)
            for (name, strokes) in drawings {
                try strokes.write(to: inkFolder.appendingPathComponent(name), options: .atomic)
            }
        }
        if !images.isEmpty {
            let imageFolder = url.appendingPathComponent(DesignPackage.images)
            try FileManager.default.createDirectory(at: imageFolder, withIntermediateDirectories: true)
            for (name, picture) in images {
                try picture.write(to: imageFolder.appendingPathComponent(name), options: .atomic)
            }
        }
    }

    static func writeSample(to url: URL) throws -> LayerBundle {
        var content = TreeContent()
        var screen = TreeScreen(name: "Login", origin: CGPoint(x: 4000, y: 4000), scale: 0.6, deviceID: nil)
        screen.root.id = screen.id
        var title = LayerNode(kind: .title)
        title.frame = CGRect(x: 20, y: 75, width: 353, height: 41)
        title.content.text = "Welcome back"
        var button = LayerNode(kind: .button)
        button.frame = CGRect(x: 20, y: 420, width: 353, height: 50)
        button.content.text = "Sign in"
        var image = LayerNode(kind: .image)
        image.frame = CGRect(x: 20, y: 500, width: 200, height: 200)
        screen.root.children = [title, button, image]
        content.screens = [screen]
        TreeRules.apply(to: &content, after: nil)
        var bundle = LayerBundle(url: url, content: content, fileName: "Sample", ink: [:], images: [:], extras: [:])
        try bundle.save()
        bundle = try load(from: url)
        return bundle
    }

    enum BundleError: Error, Equatable {
        case notABundle
        case missingInk
    }
}
