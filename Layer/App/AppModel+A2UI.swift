import CoreGraphics
import Foundation
import SwiftUI

struct A2UIImportReport: Identifiable, Equatable, Sendable {
    struct Group: Equatable, Sendable {
        var reason: A2UIDiagnostic.Reason
        var title: String
        var diagnostics: [A2UIDiagnostic]
    }

    let id: UUID
    var screens: [TreeScreen.ID]
    var groups: [Group]
    var unfixed: [UnfixedIssue: [UUID]]

    init(id: UUID = UUID(), screens: [TreeScreen.ID], diagnostics: [A2UIDiagnostic],
         unfixed: [UnfixedIssue: [UUID]] = [:]) {
        self.id = id
        self.screens = screens
        self.unfixed = unfixed
        let byReason = Dictionary(grouping: diagnostics, by: \.reason)
        groups = A2UIDiagnostic.Reason.allCases.compactMap { reason in
            byReason[reason].map { Group(reason: reason, title: Self.title(for: reason), diagnostics: $0) }
        }
    }

    var needsShowing: Bool { screens.isEmpty || !groups.isEmpty || !unfixed.isEmpty }

    static func title(for reason: A2UIDiagnostic.Reason) -> String {
        switch reason {
        case .notVersion1: String(localized: "Only A2UI 1.0 is read")
        case .parseFailed: String(localized: "Couldn't be read as A2UI")
        case .duplicateID: String(localized: "IDs used twice")
        case .noCatalog: String(localized: "Catalogues Layer doesn't know")
        case .invalidComponent: String(localized: "Changed or left out to fit Layer")
        case .unknownComponent: String(localized: "Components Layer doesn't know")
        case .missingRoot: String(localized: "No root component")
        case .cycle: String(localized: "Components that hold themselves")
        case .unresolved: String(localized: "References to what isn't there")
        case .unreachable: String(localized: "Not reached from root")
        case .tooDeep: String(localized: "Nested too deeply")
        case .binding: String(localized: "Bound to data that wasn't sent")
        case .template: String(localized: "Repeats without their data")
        case .actionNotRun: String(localized: "Actions aren't run in Layer")
        case .functionNotRun: String(localized: "Functions aren't run in Layer")
        case .nearestKind: String(localized: "Shown as the nearest thing Layer has")
        }
    }
}

extension AppModel {
    func importA2UI(_ data: Data, near point: CGPoint? = nil) async -> A2UIImportReport {
        let settings = store.tree.settings
        let prepared = await Task.detached { Self.preparedA2UI(data, settings: settings) }.value
        return await commitA2UI(prepared, near: point)
    }

    func importA2UI(contentsOf url: URL, near point: CGPoint? = nil) async -> A2UIImportReport {
        let settings = store.tree.settings
        let read = await Task.detached { () -> FileRead in
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > A2UIImporter.maximumBytes {
                return .refused(A2UIImporter.tooLarge)
            }
            guard let data = try? Data(contentsOf: url) else {
                return .refused(A2UIDiagnostic(reason: .parseFailed, message: "\(url.lastPathComponent) couldn't be read."))
            }
            return .prepared(Self.preparedA2UI(data, settings: settings))
        }.value
        switch read {
        case .prepared(let prepared): return await commitA2UI(prepared, near: point)
        case .refused(let why): return A2UIImportReport(screens: [], diagnostics: [why])
        }
    }

    private enum FileRead: Sendable {
        case prepared(PreparedA2UI)
        case refused(A2UIDiagnostic)
    }

    struct PreparedA2UI: Sendable {
        fileprivate var imported: A2UIImport
        fileprivate var settings: CanvasSettings
        fileprivate var laidOut: [LaidOutImport]
    }

    nonisolated static func preparedA2UI(_ data: Data, settings: CanvasSettings) -> PreparedA2UI {
        let imported = A2UIImporter.importJSON(data, tokens: settings.tokens, trustsLayerLook: true)
        return PreparedA2UI(imported: imported, settings: settings, laidOut: laidOut(imported.screens, settings: settings))
    }

    func commitA2UI(_ prepared: PreparedA2UI, near point: CGPoint? = nil) async -> A2UIImportReport {
        let imported = prepared.imported
        var settings = prepared.settings
        var laidOut = prepared.laidOut
        while settings != store.tree.settings {
            settings = store.tree.settings
            laidOut = await Task.detached { [settings, screens = imported.screens] in
                Self.laidOut(screens, settings: settings)
            }.value
        }
        guard !isClosed, !laidOut.isEmpty else { return A2UIImportReport(screens: [], diagnostics: imported.diagnostics) }

        var screens: [TreeScreen] = []
        var previous: CGRect?
        for (surface, made) in zip(imported.screens, laidOut) {
            let near = previous.map { CGPoint(x: $0.maxX + 60, y: $0.minY) } ?? point
            let placement = DesignActions.placementForNewScreen(made.device, in: self, near: near)
            var screen = TreeScreen(name: Self.name(of: surface), origin: placement.origin, scale: placement.scale,
                                    deviceID: made.device == .iPhone ? nil : made.device.id)
            screen.root = made.root
            screens.append(screen)
            previous = placement.canvasRect(for: CGRect(origin: .zero, size: made.device.size))
        }

        let edit = store.beginEditOfItsOwn(by: .app)
        store.name(edit, String(localized: "Import A2UI"))
        let added = withAnimation(.smooth(duration: 0.3)) {
            store.act(for: edit) { store.addLaidOutScreens(screens) }
        }
        store.endEdit(edit)

        var diagnostics = imported.diagnostics
        var unfixed: [UnfixedIssue: [UUID]] = [:]
        for (made, screen) in zip(laidOut, screens) where added.contains(screen.id) {
            unfixed.merge(made.unfixed) { $0 + $1 }
        }
        for (surface, (made, screen)) in zip(imported.screens, zip(laidOut, screens)) where !added.contains(screen.id) {
            diagnostics.append(A2UIDiagnostic(
                reason: .invalidComponent,
                message: "Surface \(surface.surfaceID) isn't imported: \(Self.whyRefused(screen.root, on: made.device))."))
        }
        if let shown = CanvasSelection(added.map(CanvasSelection.screen)) {
            DesignActions.reveal(shown, in: self, selecting: false)
        }
        return A2UIImportReport(screens: added, diagnostics: diagnostics, unfixed: unfixed)
    }

    fileprivate struct LaidOutImport: Sendable {
        var device: DeviceFrame
        var root: LayerNode
        var unfixed: [UnfixedIssue: [UUID]]
    }

    nonisolated private static func laidOut(_ screens: [A2UIImport.Screen], settings: CanvasSettings) -> [LaidOutImport] {
        screens.map { screen in
            let named = screen.deviceID.map(settings.device(named:))
            let device = named.flatMap { $0.id == screen.deviceID ? $0 : nil } ?? settings.sketchDevice
            guard device.problems.isEmpty else { return LaidOutImport(device: device, root: screen.root, unfixed: [:]) }
            let made = TreeRules.laidOutReporting(screen.root, deviceID: device == .iPhone ? nil : device.id,
                                                  settings: settings, previous: nil)
            return LaidOutImport(device: device, root: made.root,
                                 unfixed: UnfixedIssue.found(in: made.root, on: device, diagnostics: made.diagnostics))
        }
    }

    private static func whyRefused(_ root: LayerNode, on device: DeviceFrame) -> String {
        if !device.problems.isEmpty {
            return "its screen is for the device “\(device.name)”, which can't be used"
        }
        if TreeEdit.levels(below: root) > TreeRules.maximumDepth {
            return "its screen is nested more than \(TreeRules.maximumDepth) deep, which a screen can't hold"
        }
        if TreeEdit.holds(root, where: { !$0.kind.belongsOnScreens }) {
            return "its screen holds a sticky note or a drawing, which a screen can't hold"
        }
        return "its screen would take this design to more than \(TreeRules.maximumNodes.formatted()) things"
    }

    private static func name(of screen: A2UIImport.Screen) -> String {
        screen.name.flatMap(screenName(from:)) ?? firstTitle(in: screen.root).flatMap { screenName(from: $0.content.text) }
            ?? String(localized: "A2UI Screen")
    }

    nonisolated static func screenName(from words: String) -> String? {
        let line = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let name = String(line.prefix(40)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private static func firstTitle(in node: LayerNode) -> LayerNode? {
        for child in node.children {
            if child.kind == .title { return child }
            if let found = firstTitle(in: child) { return found }
        }
        return nil
    }
}
