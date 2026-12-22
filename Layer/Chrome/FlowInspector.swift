import SwiftUI

struct FlowInspector: View {
    @Environment(AppModel.self) private var model
    @State private var lastDestinations: [AppModel.FlowLink: UUID] = [:]

    var body: some View {
        if let link = model.flowLink, let node = model.flowNode(link), let interaction = node.interaction {
            linkSettings(node: node, link: link, interaction: interaction)
        } else if let node = model.flowNodeWithoutLink {
            PanelHeader(symbol: node.kind.symbol, title: node.displayName)
            PanelSection {
                Text(ComponentResolver.resolved(node, in: model.store.tree.components).kind == .button
                    ? "Drag its blue handle onto another screen to link it."
                    : "Only buttons have a handle. To link this, turn off Flow and choose what Tap does.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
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

    private func linkSettings(node: LayerNode, link: AppModel.FlowLink, interaction: LayerInteraction) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeader(symbol: "arrow.triangle.swap", title: node.displayName, onDelete: {
                model.updateFlowInteraction(nil)
            })
            PanelSection {
                PanelRow("Action") {
                    Picker("Action", selection: actionBinding(interaction, of: link)) {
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
                            ForEach(destinations(of: interaction, from: link.sourceScreenID)) { screen in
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
                            Text(animation.title).tag(animation)
                        }
                    }
                    .pickerStyle(.menu)
                }
                PanelRow("Speed") {
                    let duration = interaction.transition.duration
                    Slider(value: Binding(get: { duration }, set: { model.slideFlowDuration(to: $0) }), in: FlowTransition.durationRange) { isEditing in
                        if !isEditing { model.finishSlidingFlowDuration() }
                    }
                    .accessibilityLabel("Duration")
                    .accessibilityValue(String(format: "%.2fs", duration))
                    Text(String(format: "%.2fs", duration))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .trailing)
                }
                PanelRow("Ease") {
                    Picker("Easing", selection: easingBinding(interaction)) {
                        ForEach(FlowTransition.Easing.allCases, id: \.self) { easing in
                            Text(easing.title).tag(easing)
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

    private func actionBinding(_ interaction: LayerInteraction, of link: AppModel.FlowLink) -> Binding<String> {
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
                let choices = destinations(of: interaction, from: link.sourceScreenID).map(\.id)
                let last = lastDestinations[link].flatMap { choices.contains($0) ? $0 : nil }
                let destination = interaction.screenID ?? last ?? choices.first
                switch choice {
                case "dismiss":
                    lastDestinations[link] = interaction.screenID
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

    private func destinations(of interaction: LayerInteraction, from sourceID: UUID) -> [TreeScreen] {
        model.store.tree.screens.filter { $0.id != sourceID || $0.id == interaction.screenID }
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

private extension FlowTransition.Animation {
    var title: LocalizedStringKey {
        switch self {
        case .system: "Automatic"
        case .slideLeft: "Slide Left"
        case .slideRight: "Slide Right"
        case .slideUp: "Slide Up"
        case .dissolve: "Dissolve"
        case .instant: "Instant"
        }
    }
}

private extension FlowTransition.Easing {
    var title: LocalizedStringKey {
        switch self {
        case .spring: "Spring"
        case .easeInOut: "Ease In and Out"
        case .easeOut: "Ease Out"
        case .easeIn: "Ease In"
        case .linear: "Linear"
        }
    }
}
