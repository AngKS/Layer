import SwiftUI

struct FlowInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let link = model.flowLink, let node = model.store.node(link.nodeID) {
            linkSettings(node: node, link: link)
        } else if let id = model.selectedScreenID, let screen = model.store.treeScreen(id) {
            screenSettings(screen)
        } else {
            PanelHeader(symbol: "point.topleft.down.to.point.bottomright.curvepath", title: "Flow")
            PanelSection {
                Text("Drag a blue handle onto a screen to make a link.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func screenSettings(_ screen: TreeScreen) -> some View {
        let isStart = model.store.tree.resolvedStartScreenID == screen.id
        return VStack(alignment: .leading, spacing: 0) {
            PanelHeader(symbol: "iphone", title: screen.name)
            PanelSection {
                Button(isStart ? "Start Screen" : "Set as Start") {
                    model.setStartScreen(screen.id)
                }
                .disabled(isStart)
                .accessibilityLabel(isStart ? "Start screen" : "Set as start")
            }
        }
    }

    private func linkSettings(node: LayerNode, link: AppModel.FlowLink) -> some View {
        let interaction = node.interaction ?? .push(screenID: model.store.tree.screens.first { $0.id != link.sourceScreenID }?.id
                                                    ?? link.sourceScreenID)
        return VStack(alignment: .leading, spacing: 0) {
            PanelHeader(symbol: "arrow.triangle.swap", title: node.displayName, onDelete: {
                model.updateFlowInteraction(nil)
            })
            PanelSection {
                PanelRow("Action") {
                    Picker("Action", selection: actionBinding(interaction)) {
                        Text("Push").tag("push")
                        Text("Sheet").tag("sheet")
                        Text("Cover").tag("cover")
                        Text("Tab").tag("tab")
                        Text("Dismiss").tag("dismiss")
                    }
                    .pickerStyle(.menu)
                }
                if !interaction.isDismiss {
                    PanelRow("To") {
                        Picker("Destination", selection: destinationBinding(interaction)) {
                            ForEach(model.store.tree.screens) { screen in
                                Text(screen.name).tag(screen.id)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }
            }
            PanelSection {
                PanelRow("Motion") {
                    Picker("Animation", selection: animationBinding(interaction)) {
                        ForEach(FlowTransition.Animation.allCases, id: \.self) { animation in
                            Text(animation.rawValue).tag(animation)
                        }
                    }
                    .pickerStyle(.menu)
                }
                PanelRow("Speed") {
                    Slider(value: durationBinding(interaction), in: FlowTransition.durationRange)
                        .accessibilityLabel("Duration")
                        .accessibilityValue(String(format: "%.2fs", interaction.transition.duration))
                    Text(String(format: "%.2fs", interaction.transition.duration))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
                PanelRow("Ease") {
                    Picker("Easing", selection: easingBinding(interaction)) {
                        ForEach(FlowTransition.Easing.allCases, id: \.self) { easing in
                            Text(easing.rawValue).tag(easing)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
            PanelSection {
                Button("Delete Link", role: .destructive) {
                    model.updateFlowInteraction(nil)
                }
            }
        }
    }

    private func actionBinding(_ interaction: LayerInteraction) -> Binding<String> {
        Binding(
            get: {
                switch interaction {
                case .push: "push"
                case .presentSheet: "sheet"
                case .fullScreenCover: "cover"
                case .switchTab: "tab"
                case .dismiss: "dismiss"
                }
            },
            set: { choice in
                let transition = interaction.transition
                let destination = interaction.screenID ?? model.store.tree.screens.first?.id
                switch choice {
                case "dismiss":
                    model.updateFlowInteraction(.dismiss(transition: transition))
                case "sheet":
                    if let destination { model.updateFlowInteraction(.presentSheet(screenID: destination, transition: transition)) }
                case "cover":
                    if let destination { model.updateFlowInteraction(.fullScreenCover(screenID: destination, transition: transition)) }
                case "tab":
                    if let destination { model.updateFlowInteraction(.switchTab(screenID: destination, transition: transition)) }
                default:
                    if let destination { model.updateFlowInteraction(.push(screenID: destination, transition: transition)) }
                }
            }
        )
    }

    private func destinationBinding(_ interaction: LayerInteraction) -> Binding<UUID> {
        Binding(
            get: { interaction.screenID ?? model.store.tree.screens.first?.id ?? UUID() },
            set: { id in model.updateFlowInteraction(interaction.retargeted(to: id)) }
        )
    }

    private func animationBinding(_ interaction: LayerInteraction) -> Binding<FlowTransition.Animation> {
        Binding(
            get: { interaction.transition.animation },
            set: { animation in
                var transition = interaction.transition
                transition.animation = animation
                model.updateFlowInteraction(interaction.with(transition: transition))
            }
        )
    }

    private func durationBinding(_ interaction: LayerInteraction) -> Binding<Double> {
        Binding(
            get: { interaction.transition.duration },
            set: { duration in
                var transition = interaction.transition
                transition.duration = FlowTransition.clamped(duration)
                model.updateFlowInteraction(interaction.with(transition: transition))
            }
        )
    }

    private func easingBinding(_ interaction: LayerInteraction) -> Binding<FlowTransition.Easing> {
        Binding(
            get: { interaction.transition.easing },
            set: { easing in
                var transition = interaction.transition
                transition.easing = easing
                model.updateFlowInteraction(interaction.with(transition: transition))
            }
        )
    }
}
