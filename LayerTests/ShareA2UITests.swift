import Foundation
@testable import Layer
import Testing

@Suite struct ShareA2UITests {
    @Test func theSharedFileIsTheScreensA2UI() throws {
        let screen = try Self.profileScreen(named: "Profile", deviceID: "ipad-mini")
        let shared = SharedA2UI(screen: screen, typeName: "Profile")

        let result = A2UIImporter.importJSON(shared.data)
        #expect(result.diagnostics.isEmpty, "\(result.diagnostics)")
        #expect(result.screens.count == 1)
        let imported = try #require(result.screens.first)
        Self.expectSame(imported.root, screen.root, isRoot: true)
        #expect(imported.name == "Profile")
        #expect(imported.deviceID == "ipad-mini")

        let array = try JSONSerialization.jsonObject(with: shared.data)
        #expect((array as? [Any])?.count == 2)
    }

    @Test func theFileIsNamedForTheScreensView() throws {
        let screen = try Self.profileScreen(named: "Sign In", deviceID: nil)
        #expect(SharedA2UI(screen: screen, typeName: SwiftUICodeGenerator.typeName(of: screen)).fileName == "SignIn.a2ui.json")
    }

    @Test func theA2UIFileIsNamedAsTheSwiftUIViewIs() throws {
        let first = try Self.profileScreen(named: "Sign In", deviceID: nil)
        var second = try Self.profileScreen(named: "Sign-In", deviceID: nil)
        second.id = UUID()
        var tree = TreeContent()
        tree.screens = [first, second]

        let shared = SharedScreen(second, in: tree)

        #expect(shared.codeFileName == "SignIn2.swift")
        #expect(shared.a2ui.fileName == "SignIn2.a2ui.json")
        #expect(shared.code.source.contains("struct SignIn2: View"))
        #expect(SharedScreen(first, in: tree).a2ui.fileName == "SignIn.a2ui.json")
    }

    @Test func nothingIsWrittenUntilShared() throws {
        let screen = try Self.profileScreen(named: "Profile", deviceID: nil)
        let surface = "NothingIsWrittenUntilShared"
        let before = A2UIExporter.documentsWritten(for: surface)
        let shared = SharedA2UI(screen: screen, typeName: surface)
        #expect(A2UIExporter.documentsWritten(for: surface) == before)
        _ = shared.data
        #expect(A2UIExporter.documentsWritten(for: surface) == before + 1)
    }

    private static func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShareA2UITests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func contents(of folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    @MainActor private static func closeTheShareSheet(for picture: SharedPicture) {
        let sheet = ActivityView.controller(sharing: [], whenClosed: picture.whenClosed)
        sheet.completionWithItemsHandler?(nil, false, nil, nil)
    }

    @Test @MainActor func theA2UIWrittenToShareGoesWithItsFolderWhenTheSheetCloses() throws {
        let temporary = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: temporary) }
        let shared = SharedA2UI(screen: try Self.profileScreen(named: "Profile", deviceID: nil), typeName: "Profile")

        let picture = try SharedPicture.a2ui(shared, in: temporary)

        let url = try #require(picture.urls.first)
        #expect(picture.urls.count == 1)
        #expect(url.lastPathComponent == "Profile.a2ui.json")
        let written = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSArray
        let screens = try JSONSerialization.jsonObject(with: shared.data) as? NSArray
        #expect(written != nil && written == screens)
        let folder = url.deletingLastPathComponent()
        #expect(folder.lastPathComponent.hasPrefix(SharedA2UI.folderPrefix))
        #expect(Self.contents(of: temporary) == [folder.lastPathComponent])
        Self.closeTheShareSheet(for: picture)
        #expect(Self.contents(of: temporary).isEmpty)
    }

    @Test func anA2UIFileThatCantBeWrittenThrowsAndLeavesNothing() throws {
        let temporary = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: temporary) }
        let notAFolder = temporary.appendingPathComponent("taken")
        try Data().write(to: notAFolder)
        let shared = SharedA2UI(screen: try Self.profileScreen(named: "Profile", deviceID: nil), typeName: "Profile")

        #expect(throws: (any Error).self) { try SharedPicture.a2ui(shared, in: notAFolder) }

        #expect(Self.contents(of: temporary) == ["taken"])
        #expect(SharedA2UI.problem == "Layer couldn't write the screen's A2UI to share.")
    }

    @Test @MainActor func theSwiftUIFilesWrittenToShareGoWithTheirFolderWhenTheSheetCloses() throws {
        let temporary = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: temporary) }
        var second = try Self.profileScreen(named: "Settings", deviceID: nil)
        second.id = UUID()
        var tree = TreeContent()
        tree.screens = [try Self.profileScreen(named: "Profile", deviceID: nil), second]

        let picture = try #require(SharedPicture.codeFiles(for: tree, in: temporary))

        let urls = picture.urls
        #expect(Set(urls.map(\.lastPathComponent)).isSuperset(of: ["Profile.swift", "Settings.swift"]))
        let folders = Set(urls.map { $0.deletingLastPathComponent().lastPathComponent })
        #expect(folders.count == 1 && folders.first?.hasPrefix(CodeFiles.folderPrefix) == true)
        Self.closeTheShareSheet(for: picture)
        #expect(Self.contents(of: temporary).isEmpty)
    }

    @Test func onlyAFolderMadeToShareIsTakenAway() throws {
        let temporary = try Self.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: temporary) }
        let loose = temporary.appendingPathComponent("Profile.a2ui.json")
        try Data("[]".utf8).write(to: loose)

        ShareFolder.remove(holding: loose, prefix: SharedA2UI.folderPrefix)

        #expect(FileManager.default.fileExists(atPath: loose.path))
    }

    private static func profileScreen(named name: String, deviceID: String?) throws -> TreeScreen {
        let url = try #require(Bundle(for: ShareBundleMarker.self).url(forResource: "design-profile", withExtension: "json"))
        let (content, _) = try TreeManifest.decode(try Data(contentsOf: url))
        var screen = try #require(content.screens.first)
        screen.name = name
        screen.deviceID = deviceID ?? screen.deviceID
        return screen
    }

    private static func expectSame(_ got: LayerNode, _ want: LayerNode, isRoot: Bool = false, path: String = "root") {
        #expect(got.kind == want.kind, "\(path) kind")
        #expect(got.resolvedLayout == want.resolvedLayout, "\(path) layout")
        if !isRoot { #expect(got.padding == want.padding, "\(path) padding") }
        #expect(got.width == want.width, "\(path) width")
        #expect(got.height == want.height, "\(path) height")
        #expect(got.content == want.content, "\(path) content")
        #expect(got.style == want.style, "\(path) style")
        #expect(got.name == want.name, "\(path) name")
        let visible = want.children.filter { !$0.isHidden && $0.kind != .drawing }
        #expect(got.children.count == visible.count, "\(path) children")
        for (index, (a, b)) in zip(got.children, visible).enumerated() {
            if want.resolvedLayout == .free {
                #expect(a.frame == b.frame, "\(path)/\(index) frame")
                #expect(a.rotation == b.rotation, "\(path)/\(index) rotation")
            }
            expectSame(a, b, path: "\(path)/\(index)")
        }
    }
}

private final class ShareBundleMarker {}
