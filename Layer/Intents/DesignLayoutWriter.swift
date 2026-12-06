import CoreGraphics
import Foundation

enum DesignLayoutWriter {
    static func json(for snapshot: DesignSnapshot, ink: (count: Int, bounds: CGRect?)? = nil, hasUnreadSketch: Bool = false) -> String {
        let content = snapshot.content
        let writer = Writer(design: snapshot.id, index: TreeIndex(content))
        let canvas = writer.held(content.canvas, on: .canvas)
        var root: [String: Any] = [
            "design": snapshot.name,
            "id": snapshot.id,
            "canvas": settings(content.settings),
            "screens": content.screens.map { writer.screen($0, on: content.device(of: $0)) },
            "canvasElements": canvas.leaves,
            "canvasContainers": canvas.containers,
        ]
        if let ink {
            var drawing: [String: Any] = ["strokes": ink.count]
            if let bounds = ink.bounds { drawing["bounds"] = rect(bounds) }
            root["ink"] = drawing
        }
        if hasUnreadSketch { root["unreadMagicPenSketch"] = true }
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func settings(_ settings: CanvasSettings) -> [String: Any] {
        [
            "background": settings.resolvedBackground.hex,
            "showsGrid": settings.showsGrid,
            "gridStyle": settings.gridStyle.rawValue,
            "gridSpacing": tenthWithinReach(settings.gridSpacing),
            "snapsToGuides": settings.snapsToGuides,
            "snapsToGrid": settings.snapsToGrid,
            "showsMeasurements": settings.showsMeasurements,
            "showsFrameNames": settings.showsFrameNames,
            "newScreenDevice": settings.sketchDevice.id,
            "newScreenDeviceName": DeviceChoice.displayName(of: settings.sketchDevice),
            "codeLayout": CodeLayoutOption(settings.code.layout).rawValue,
            "codeIncludesPreview": settings.code.includesPreview,
            "codeUsesNavigationTitle": settings.code.usesNavigationTitle,
        ]
    }

    private static func rect(_ rect: CGRect) -> [String: Double] {
        ["x": tenthWithinReach(rect.minX), "y": tenthWithinReach(rect.minY),
         "width": tenthWithinReach(rect.width), "height": tenthWithinReach(rect.height)]
    }

    fileprivate static func tenthWithinReach(_ value: CGFloat) -> Double {
        guard value.isFinite else { return 0 }
        return (min(max(Double(value), -farthest), farthest) * 10).rounded() / 10
    }

    private static let farthest: Double = 1_000_000_000_000

    fileprivate static func turn(_ degrees: Double) -> Double? {
        let tenth = (Rotation.normalized(degrees) * 10).rounded() / 10
        return tenth == 0 || tenth == 360 ? nil : tenth
    }
}

private struct Writer {
    typealias Host = NodeRef.Host

    struct Held {
        var leaves: [[String: Any]] = []
        var containers: [[String: Any]] = []
    }

    let design: String
    let index: TreeIndex

    init(design: String, index: TreeIndex) {
        self.design = design
        self.index = index
    }

    func screen(_ screen: TreeScreen, on device: DeviceFrame) -> [String: Any] {
        let contents = held(screen.root.children, on: .screen(screen.id))
        return [
            "id": EntityKey.screen(design: design, screen: screen.id),
            "name": screen.name,
            "device": device.id,
            "deviceName": DeviceChoice.displayName(of: device),
            "width": DesignLayoutWriter.tenthWithinReach(device.size.width),
            "height": DesignLayoutWriter.tenthWithinReach(device.size.height),
            "x": DesignLayoutWriter.tenthWithinReach(screen.origin.x),
            "y": DesignLayoutWriter.tenthWithinReach(screen.origin.y),
            "scale": DesignLayoutWriter.tenthWithinReach(screen.scale * 100),
            "locked": screen.isLocked == true,
            "safeAreaTop": DesignLayoutWriter.tenthWithinReach(device.safeTop),
            "safeAreaBottom": DesignLayoutWriter.tenthWithinReach(device.safeBottom),
            "layout": Self.written(screen.root.layout ?? .free),
            "padding": Self.written(screen.root.padding),
            "elements": contents.leaves,
            "containers": contents.containers,
        ]
    }

    func held(_ nodes: [LayerNode], on host: Host) -> Held {
        var held = Held()
        add(nodes, in: nil, on: host, to: &held)
        return held
    }

    private func add(_ nodes: [LayerNode], in parent: UUID?, on host: Host, to held: inout Held) {
        for node in nodes {
            if node.isContainer {
                held.containers.append(container(node, in: parent, on: host))
                add(node.children, in: node.id, on: host, to: &held)
            } else {
                held.leaves.append(leaf(node, in: parent, on: host))
            }
        }
    }

    private func id(_ node: UUID, on host: Host) -> String {
        EntityKey.element(design: design, host: host, element: node)
    }

    private func placed(_ node: LayerNode, in parent: UUID?, on host: Host) -> [String: Any] {
        let entry = index[node.id]
        let frame = entry?.hostShape.rect ?? node.frame
        var info: [String: Any] = [
            "id": id(node.id, on: host),
            "kind": node.kind.rawValue,
            "name": node.displayName,
            "x": DesignLayoutWriter.tenthWithinReach(frame.minX),
            "y": DesignLayoutWriter.tenthWithinReach(frame.minY),
            "width": DesignLayoutWriter.tenthWithinReach(frame.width),
            "height": DesignLayoutWriter.tenthWithinReach(frame.height),
            "sizing": Self.written(width: node.width, height: node.height),
        ]
        if let parent { info["parent"] = id(parent, on: host) }
        if let turn = DesignLayoutWriter.turn(entry?.hostShape.degrees ?? node.rotation ?? 0) { info["rotation"] = turn }
        if entry?.isLockedWithAncestors ?? node.isLocked { info["locked"] = true }
        if entry?.isHiddenWithAncestors ?? node.isHidden { info["hidden"] = true }
        if let pin = node.pin { info["pin"] = pin.rawValue }
        return info
    }

    private func container(_ node: LayerNode, in parent: UUID?, on host: Host) -> [String: Any] {
        var info = placed(node, in: parent, on: host)
        info["layout"] = Self.written(node.layout ?? .free)
        info["padding"] = Self.written(node.padding)
        info["children"] = node.children.map { id($0.id, on: host) }
        return info
    }

    private func leaf(_ node: LayerNode, in parent: UUID?, on host: Host) -> [String: Any] {
        var info = placed(node, in: parent, on: host)
        let style = node.style, content = node.content
        let spec = node.kind.spec
        info["colour"] = node.resolvedTint.hex
        if node.kind.hasText { info["text"] = content.text }
        if let symbol = content.symbol { info["symbol"] = symbol }
        if let shape = spec.property(.shape), case .shape(let kind)? = content.value(of: shape) { info["shape"] = kind.rawValue }
        if content.imageID != nil { info["hasPicture"] = true }
        if let fontSize = style.fontSize { info["fontSize"] = DesignLayoutWriter.tenthWithinReach(fontSize) }
        if let weight = style.fontWeight { info["fontWeight"] = weight.rawValue }
        if let textColor = style.textColor { info["textColour"] = textColor.hex }
        if let alignment = style.textAlignment { info["textAlignment"] = alignment.rawValue }
        if let radius = style.cornerRadius { info["cornerRadius"] = DesignLayoutWriter.tenthWithinReach(radius) }
        if let opacity = style.opacity { info["opacity"] = opacity }
        if let width = style.borderWidth, width > 0 {
            info["borderWidth"] = DesignLayoutWriter.tenthWithinReach(width)
            if let colour = style.borderColor { info["borderColour"] = colour.hex }
        }
        if style.hasShadow { info["shadow"] = true }
        if let on = spec.property(.isOn), case .bool(let isOn)? = content.value(of: on) { info["on"] = isOn }
        if let progress = spec.property(.value), progress.type == .fraction, case .number(let amount)? = content.value(of: progress) {
            info["progress"] = amount
        }
        if let look = spec.property(.buttonLook), case .text(let word)? = content.value(of: look) { info["buttonStyle"] = word }
        for property in spec.properties where property.key != "aspect"
            && (!PropertyKey.slots.contains(property.key) || property.key == .value && property.isNumber) {
            if let value = content.value(of: property).flatMap(property.kept), let written = Self.written(value) {
                info[property.key.rawValue] = written
            }
        }
        if node.aspectRatio != nil, case .text(let word)? = content[.aspect] { info["aspect"] = word }
        return info
    }

    private static func written(_ value: PropertyValue) -> Any? {
        switch value {
        case .text(let words): words
        case .bool(let on): on
        case .number(let amount): amount.isFinite ? amount : 0
        case .texts(let words): words
        case .items(let items): items.map { ["title": $0.title, "symbol": $0.symbol] }
        case .shape, .image: nil
        }
    }

    private static func written(_ layout: LayerNode.Layout) -> [String: Any] {
        switch layout {
        case .free:
            return ["type": "free"]
        case .stack(let stack):
            guard let spacing = finiteOrNil(stack.spacing) else { return [:] }
            return ["type": "stack", "axis": stack.axis.rawValue, "spacing": spacing, "alignment": stack.alignment.rawValue,
                    "justify": stack.justify.rawValue]
        case .grid(let grid):
            guard let columnSpacing = finiteOrNil(grid.columnSpacing), let rowSpacing = finiteOrNil(grid.rowSpacing) else {
                return [:]
            }
            return ["type": "grid", "columns": grid.columns, "columnSpacing": columnSpacing, "rowSpacing": rowSpacing,
                    "horizontal": grid.alignment.horizontal.rawValue, "vertical": grid.alignment.vertical.rawValue]
        case .overlay(let alignment):
            return ["type": "overlay", "horizontal": alignment.horizontal.rawValue, "vertical": alignment.vertical.rawValue]
        }
    }

    private static func written(_ padding: LayerNode.Padding) -> [String: Any] {
        guard let top = finiteOrNil(padding.top), let leading = finiteOrNil(padding.leading),
              let bottom = finiteOrNil(padding.bottom), let trailing = finiteOrNil(padding.trailing) else { return [:] }
        return ["top": top, "leading": leading, "bottom": bottom, "trailing": trailing]
    }

    private static func written(width: LayerNode.Sizing, height: LayerNode.Sizing) -> [String: Any] {
        guard let width = written(width), let height = written(height) else { return [:] }
        return ["width": width, "height": height]
    }

    private static func written(_ sizing: LayerNode.Sizing) -> [String: Any]? {
        var fields: [String: Any]
        switch sizing.mode {
        case .fit:
            fields = ["mode": "fit"]
        case .fill(let weight):
            guard let weight = finiteOrNil(weight) else { return nil }
            fields = ["mode": "fill", "weight": weight]
        case .fixed:
            fields = ["mode": "fixed"]
        }
        if let minimum = sizing.minimum {
            guard let minimum = finiteOrNil(minimum) else { return nil }
            fields["min"] = minimum
        }
        if let maximum = sizing.maximum {
            guard let maximum = finiteOrNil(maximum) else { return nil }
            fields["max"] = maximum
        }
        return fields
    }

    private static func finiteOrNil(_ value: CGFloat) -> Double? {
        guard value.isFinite else { return nil }
        return value == 0 ? 0 : Double(value)
    }
}

private extension PropertySpec {
    var isNumber: Bool {
        if case .number = type { true } else { false }
    }
}
