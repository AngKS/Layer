import SwiftUI

struct NodeView: View, Equatable {
    let node: LayerNode
    let isLaidOut: Bool
    let tokens: DesignTokens
    let scheme: ColorSchemeChoice
    let components: [UserComponent]

    init(node: LayerNode, isLaidOut: Bool = false, tokens: DesignTokens = .standard, scheme: ColorSchemeChoice = .light,
         components: [UserComponent] = []) {
        self.node = node
        self.isLaidOut = isLaidOut
        self.tokens = tokens
        self.scheme = scheme
        self.components = components
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.isLaidOut == b.isLaidOut && a.tokens == b.tokens && a.node == b.node && a.scheme == b.scheme && a.components == b.components
    }

    var body: some View {
        #if DEBUG
        let _ = CanvasWork.builtNodeView(node.id)
        #endif
        if let instance = node.instance, ComponentResolver.component(instance.componentID, in: components) != nil {
            NodeView(node: ComponentResolver.resolved(node, in: components), isLaidOut: isLaidOut, tokens: tokens, scheme: scheme,
                     components: components)
                .equatable()
        } else if node.isContainer {
            ZStack(alignment: .topLeading) {
                if node.kind == .card {
                    ElementView(node: node, tokens: tokens, scheme: scheme)
                }
                if node.scrolls {
                    ZStack(alignment: .topLeading) { children }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .clipped()
                } else {
                    children
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            ElementView(node: node, isLaidOut: isLaidOut, tokens: tokens, scheme: scheme)
        }
    }

    private var children: some View {
        let laysOut = node.resolvedLayout != .free
        return ForEach(node.children.filter { !$0.isHidden }) { child in
            NodeView(node: child, isLaidOut: laysOut, tokens: tokens, scheme: scheme, components: components)
                .equatable()
                .placed(as: child)
                .transition(.blurReplace)
        }
    }
}

struct ScreenView: View, Equatable {
    @Environment(\.isCanvasZooming) private var isZooming
    let screen: TreeScreen
    let device: DeviceFrame
    let tokens: DesignTokens
    var showsName = true
    var showsDevice = true
    var components: [UserComponent] = []

    init(screen: TreeScreen, device: DeviceFrame, tokens: DesignTokens, showsName: Bool = true,
         showsDevice: Bool = true, components: [UserComponent] = []) {
        self.screen = screen
        self.device = device
        self.tokens = tokens
        self.showsName = showsName
        self.showsDevice = showsDevice
        self.components = components
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.showsName == b.showsName && a.showsDevice == b.showsDevice && a.device == b.device && a.tokens == b.tokens && a.screen == b.screen
            && a.components == b.components
    }

    var body: some View {
        let size = device.size
        ZStack(alignment: .topLeading) {
            if showsDevice {
                RoundedRectangle(cornerRadius: device.cornerRadius, style: .continuous)
                    .fill(tokens.background(for: screen.resolvedColorScheme).color)
                    .shadow(color: .black.opacity(isZooming ? 0 : 0.08), radius: isZooming ? 0 : 16, y: isZooming ? 0 : 8)
                    .overlay {
                        RoundedRectangle(cornerRadius: device.cornerRadius, style: .continuous)
                            .strokeBorder(.black.opacity(0.05), lineWidth: 0.5)
                    }

                if device.family == .desktop {
                    menuBar
                } else {
                    statusBar
                }
            }

            NodeView(node: screen.root, isLaidOut: false, tokens: tokens, scheme: screen.resolvedColorScheme, components: components)
                .equatable()
                .placed(as: screen.root)

            if showsDevice, device.hasHomeIndicator {
                let width: CGFloat = size.width > 600 ? 260 : 134
                Capsule()
                    .fill(Theme.homeIndicator)
                    .frame(width: width, height: 5)
                    .offset(x: (size.width - width) / 2, y: size.height - 13)
            }

            if showsName {
                Text(screen.name)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.label)
                    .fixedSize()
                    .offset(x: 4, y: -30)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .environment(\.colorScheme, screen.resolvedColorScheme == .dark ? .dark : .light)
        .scaleEffect(screen.scale, anchor: .topLeading)
        .frame(width: size.width * screen.scale, height: size.height * screen.scale, alignment: .topLeading)
    }

    private var menuBar: some View {
        HStack(spacing: 20) {
            Image(systemName: "apple.logo")
                .font(.system(size: 15, weight: .medium))
            Text("App").font(.system(size: 13, weight: .bold))
            ForEach(["File", "Edit", "View", "Window", "Help"], id: \.self) { menu in
                Text(menu).font(.system(size: 13))
            }
            Spacer()
            HStack(spacing: 14) {
                Image(systemName: "wifi")
                Image(systemName: "battery.100")
                Text("Mon 9:41")
            }
            .font(.system(size: 13, weight: .medium))
        }
        .foregroundStyle(screen.resolvedColorScheme == .dark ? Color.white.opacity(0.7) : Theme.statusGlyph)
        .padding(.horizontal, 18)
        .frame(width: device.size.width, height: device.safeTop)
        .background(screen.resolvedColorScheme == .dark ? Color.white.opacity(0.06) : .black.opacity(0.03))
    }

    private var statusBar: some View {
        ZStack {
            if device.hasIsland {
                Capsule()
                    .fill(Theme.island)
                    .frame(width: 112, height: 33)
            }
            HStack {
                Text("9:41")
                    .font(.system(size: device.hasIsland ? 16 : 13, weight: .semibold))
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "cellularbars")
                    Image(systemName: "wifi")
                    Image(systemName: "battery.100")
                }
                .font(.system(size: device.hasIsland ? 14 : 12, weight: .semibold))
            }
            .foregroundStyle(screen.resolvedColorScheme == .dark ? Color.white.opacity(0.7) : Theme.statusGlyph)
            .padding(.horizontal, device.hasIsland ? 48 : 20)
        }
        .frame(width: device.size.width, height: device.hasIsland ? 33 : 18)
        .offset(y: device.hasIsland ? 15 : 3)
    }
}

struct CanvasNodeView: View, Equatable {
    let node: LayerNode
    let tokens: DesignTokens
    var scheme: ColorSchemeChoice = .light
    var components: [UserComponent] = []

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.tokens == b.tokens && a.node == b.node && a.scheme == b.scheme && a.components == b.components
    }

    var body: some View {
        if !node.isHidden {
            let frame = node.frame
            let scale = node.scale.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1
            NodeView(node: node, isLaidOut: false, tokens: tokens, scheme: scheme, components: components)
                .equatable()
                .frame(width: frame.width, height: frame.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: frame.width * scale, height: frame.height * scale, alignment: .topLeading)
                .rotationEffect(.degrees(node.drawnDegrees))
                .offset(x: frame.minX * scale, y: frame.minY * scale)
        }
    }
}

private extension LayerNode {
    var drawnDegrees: Double { rotation.flatMap { $0.isFinite ? $0 : nil } ?? 0 }
}

private extension View {
    func placed(as node: LayerNode) -> some View {
        frame(width: node.frame.width, height: node.frame.height)
            .rotationEffect(.degrees(node.drawnDegrees))
            .offset(x: node.frame.minX, y: node.frame.minY)
    }
}

#if DEBUG
extension CanvasWork {
    private static var nodeViews: [UUID: Int] = [:]

    static func nodeViewsBuilt(of id: UUID) -> Int { nodeViews[id] ?? 0 }

    static func builtNodeView(_ id: UUID) {
        nodeViews[id, default: 0] += 1
    }
}
#endif
