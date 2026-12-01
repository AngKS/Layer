import SwiftUI

// A block's live properties in the Format panel (spec §11): shown for a block's container, above its layout, one control
// for each, each set through `AppModel.setBlockProperty` in the panel's run of changes. A block whose container has been
// laid out another way than its template lays it shows none (spec, Edge cases).

/// One live property's control.
enum BlockControl: Equatable {
    /// A whole number, moved one at a time within `range`.
    case stepper(label: String, range: ClosedRange<Int>)
    case toggle(label: String)

    /// The control for `property`; nil for a type a block's live property doesn't have yet.
    init?(_ property: BlockProperty) {
        switch property.spec.type {
        case .number(let range, _):
            self = .stepper(label: property.spec.label,
                            range: Int(range.lowerBound.rounded(.up))...Int(range.upperBound.rounded(.down)))
        case .bool:
            self = .toggle(label: property.spec.label)
        default:
            return nil
        }
    }
}

struct BlockControls: View {
    @Environment(AppModel.self) private var model
    let node: LayerNode

    var body: some View {
        let live = node.liveBlockProperties(tokens: model.store.canvas.tokens)
        if let block = node.block, !live.isEmpty {
            PanelSection {
                ForEach(live, id: \.spec.key) { property in
                    control(for: property, of: block)
                }
            }
        }
    }

    @ViewBuilder
    private func control(for property: BlockProperty, of block: BlockSpec) -> some View {
        let key = property.spec.key
        switch BlockControl(property) {
        case .stepper(let label, let range)?:
            let count = block.count(key, in: node.content)
            PanelRow(label) {
                Text("\(count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Spacer()
                Stepper(label, value: Binding(
                    get: { count },
                    set: { model.setBlockProperty(key, to: .number(Double($0)), of: node.id) }
                ), in: range)
                .labelsHidden()
                .accessibilityValue("\(count)")
            }
        case .toggle(let label)?:
            Toggle(label, isOn: Binding(
                get: { block.isOn(key, in: node.content) },
                set: { model.setBlockProperty(key, to: .bool($0), of: node.id) }
            ))
        case nil:
            EmptyView()
        }
    }
}
