import CoreGraphics
import Foundation

struct CustomDeviceDraft: Equatable {
    var name: String
    var width: CGFloat
    var height: CGFloat
    var cornerRadius: CGFloat
    var family: DeviceFrame.Family
    var safeTop, safeBottom, safeLeading, safeTrailing: CGFloat
    var hasStatusBar, hasIsland, hasHomeIndicator: Bool
    var margin: CGFloat
    var maxContentWidth: CGFloat?
    private var unknownKeys: UnknownKeys

    static let sides = DeviceFrame.sides

    init(from device: DeviceFrame, named name: String) {
        self.name = name
        width = device.size.width
        height = device.size.height
        cornerRadius = device.cornerRadius
        family = device.family
        safeTop = device.safeTop
        safeBottom = device.safeBottom
        safeLeading = device.safeLeading
        safeTrailing = device.safeTrailing
        hasStatusBar = device.hasStatusBar
        hasIsland = device.hasIsland
        hasHomeIndicator = device.hasHomeIndicator
        margin = device.margin
        maxContentWidth = device.maxContentWidth
        unknownKeys = device.unknownKeys
    }

    var problems: [String] {
        var problems: [String] = []
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            problems.append(String(localized: "Give the device a name."))
        }
        return problems + made(id: DeviceFrame.customPrefix).problems
    }

    func device(id: String?) -> DeviceFrame? {
        guard problems.isEmpty else { return nil }
        return made(id: id ?? DeviceFrame.customPrefix + UUID().uuidString)
    }

    private func made(id: String) -> DeviceFrame {
        var device = DeviceFrame(
            id: id, name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            size: CGSize(width: width, height: height), safeTop: Self.inset(safeTop), safeBottom: Self.inset(safeBottom),
            cornerRadius: Self.inset(cornerRadius), hasIsland: hasIsland, hasHomeIndicator: hasHomeIndicator, family: family,
            safeLeading: Self.inset(safeLeading), safeTrailing: Self.inset(safeTrailing), hasStatusBar: hasStatusBar,
            margin: margin.isFinite && margin >= 0 ? margin : nil)
        device.maxContentWidth = maxContentWidth.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        device.unknownKeys = unknownKeys
        return device
    }

    private static func inset(_ value: CGFloat) -> CGFloat { value.isFinite && value >= 0 ? value : 0 }
}

extension DeviceFrame {
    static let sides: ClosedRange<CGFloat> = 1...4000

    var problems: [String] {
        var problems: [String] = []
        let wide = Self.isSide(size.width), tall = Self.isSide(size.height)
        if !wide { problems.append(String(localized: "Width is 1 to 4,000 points.")) }
        if !tall { problems.append(String(localized: "Height is 1 to 4,000 points.")) }
        let lengths = [safeTop, safeBottom, safeLeading, safeTrailing, cornerRadius, margin]
        guard lengths.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            problems.append(String(localized: "Safe areas, corners and margin are 0 or more points."))
            return problems
        }
        if wide, safeLeading + safeTrailing + 2 * margin >= size.width {
            problems.append(String(localized: "The safe areas and margin leave no room across the screen."))
        }
        if tall, safeTop + safeBottom + 2 * margin >= size.height {
            problems.append(String(localized: "The safe areas and margin leave no room down the screen."))
        }
        return problems
    }

    private static func isSide(_ value: CGFloat) -> Bool { value.isFinite && sides.contains(value) }
}

extension CGFloat {
    var wholePoints: Int {
        guard isFinite else { return 0 }
        return Int(Swift.min(Swift.max(self, -LayoutEngine.maximumLength), LayoutEngine.maximumLength))
    }
}

extension DesignStore {
    @discardableResult
    func addCustomDevice(_ device: DeviceFrame, forScreen screen: TreeScreen.ID? = nil) -> String {
        addDevice(device) { added in
            if let screen { changeDevice(of: screen, to: added) }
        }
    }

    @discardableResult
    func addCustomDeviceForNewScreens(_ device: DeviceFrame) -> String {
        addDevice(device) { added in apply { $0.settings.sketchDeviceID = added.id } }
    }

    func updateCustomDevice(_ device: DeviceFrame) {
        let tree = tree
        guard device.problems.isEmpty, let old = tree.settings.customDevices.first(where: { $0.id == device.id }) else { return }
        let reflows = tree.screens.filter { tree.device(of: $0) == old }
            .map { (screen: $0.id, frames: DeviceReflow.frames(for: $0.root, from: old, to: device, tokens: tree.settings.tokens)) }
        asStep(named: String(localized: "Edit Device")) { keepingPlacementIntents {
            apply { content in
                guard let index = content.settings.customDevices.firstIndex(where: { $0.id == device.id }) else { return }
                content.settings.customDevices[index] = device
            }
            for each in reflows { reflow(each.screen, to: each.frames) }
        }
        }
    }

    func isCustomDeviceInUse(_ id: String) -> Bool {
        tree.settings.sketchDeviceID == id || tree.screens.contains { $0.deviceID == id }
    }

    @discardableResult
    func deleteCustomDevice(_ id: String) -> Bool {
        guard tree.settings.customDevices.contains(where: { $0.id == id }), !isCustomDeviceInUse(id) else { return false }
        asStep(named: String(localized: "Delete Device")) {
            apply { $0.settings.customDevices.removeAll { $0.id == id } }
        }
        return true
    }

    func setDevice(of screen: TreeScreen.ID, to deviceID: String?) {
        let device = tree.settings.device(named: deviceID)
        guard deviceID == nil || device.id == deviceID else { return }
        changeDevice(of: screen, to: device)
    }

    func changeDevice(of screenID: TreeScreen.ID, to device: DeviceFrame) {
        let tree = tree
        guard let screen = tree.screens.first(where: { $0.id == screenID }) else { return }
        let new = tree.settings.device(named: device.id)
        guard new.id == device.id, new.problems.isEmpty, new.id != (screen.deviceID ?? DeviceFrame.iPhone.id) else { return }
        let frames = DeviceReflow.frames(for: screen.root, from: tree.device(of: screen), to: new, tokens: tree.settings.tokens)
        asOneStep { keepingPlacementIntents {
            updateTreeScreen(screenID) { $0.deviceID = new.id == DeviceFrame.iPhone.id ? nil : new.id }
            reflow(screenID, to: frames)
        }
        }
    }

    private func reflow(_ screenID: TreeScreen.ID, to frames: [UUID: CGRect]) {
        guard !frames.isEmpty else { return }
        reconcile(screenID) { root in
            for index in root.children.indices {
                if let frame = frames[root.children[index].id] { root.children[index].frame = frame }
                for inner in root.children[index].children.indices {
                    if let frame = frames[root.children[index].children[inner].id] {
                        root.children[index].children[inner].frame = frame
                    }
                }
            }
        }
    }

    private func addDevice(_ device: DeviceFrame, then use: (DeviceFrame) -> Void) -> String {
        guard device.problems.isEmpty else { return "" }
        let settings = tree.settings
        let taken = Set(DeviceFrame.all.map(\.id) + settings.customDevices.map(\.id))
        let added = device.isCustom && !taken.contains(device.id) ? device : device.identified(as: DeviceFrame.customPrefix + UUID().uuidString)
        asStep(named: String(localized: "Add Device")) {
            apply { $0.settings.customDevices.append(added) }
            use(added)
        }
        return added.id
    }

    private func asStep(named name: String, _ body: () -> Void) {
        guard actingEdit == nil else {
            body()
            return
        }
        let edit = beginEdit(by: .app)
        self.name(edit, name)
        act(for: edit, body)
        endEdit(edit)
    }
}

private extension DeviceFrame {
    func identified(as id: String) -> DeviceFrame {
        var device = DeviceFrame(id: id, name: name, size: size, safeTop: safeTop, safeBottom: safeBottom,
                                 cornerRadius: cornerRadius, hasIsland: hasIsland, hasHomeIndicator: hasHomeIndicator,
                                 family: family, safeLeading: safeLeading, safeTrailing: safeTrailing,
                                 hasStatusBar: hasStatusBar, margin: margin)
        device.maxContentWidth = maxContentWidth
        device.unknownKeys = unknownKeys
        return device
    }
}
