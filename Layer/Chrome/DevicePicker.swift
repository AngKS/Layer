import SwiftUI

struct DevicePicker: View {
    @Environment(AppModel.self) private var model
    let title: String
    let selection: String?
    var showsSizes = false
    var tintsName = true
    let choose: (String?) -> Void
    let add: (DeviceFrame) -> Void
    var present: ((CustomDeviceSheet.Purpose) -> Void)? = nil
    @State private var sheet: CustomDeviceSheet.Purpose?

    static func sections(_ settings: CanvasSettings) -> [(title: String, devices: [DeviceFrame])] {
        var sections: [(title: String, devices: [DeviceFrame])] = DeviceFrame.Family.allCases.compactMap { family in
            let devices = DeviceFrame.all.filter { $0.family == family }
            return devices.isEmpty ? nil : (family.name, devices)
        }
        if !settings.customDevices.isEmpty { sections.append(("Custom", settings.customDevices)) }
        return sections
    }

    var body: some View {
        let settings = model.store.tree.settings
        let chosen = settings.device(named: selection)
        let sections = Self.sections(settings)
        Menu {
            ForEach(sections.indices, id: \.self) { index in
                Section(sections[index].title) {
                    ForEach(sections[index].devices) { device in
                        Toggle(label(device), isOn: Binding(
                            get: { device.id == chosen.id },
                            set: { _ in choose(device.id == DeviceFrame.iPhone.id ? nil : device.id) }
                        ))
                    }
                }
            }
            Section {
                Button("Custom Size…", systemImage: "rectangle.dashed") {
                    let start = DeviceFrame.custom(name: "Custom", size: chosen.size, family: chosen.family)
                    show(.add(CustomDeviceDraft(from: start, named: "Custom")))
                }
                if !settings.customDevices.isEmpty {
                    Menu("Edit Device", systemImage: "slider.horizontal.3") {
                        ForEach(settings.customDevices) { device in
                            Button(label(device)) { show(.edit(device)) }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(label(chosen))
                    .lineLimit(1)
                    .foregroundStyle(tintsName ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tint)
            }
            .font(.body)
        }
        .accessibilityLabel(title)
        .accessibilityValue(label(chosen))
        .sheet(item: $sheet) { purpose in
            CustomDeviceSheet(purpose: purpose, add: add)
                .environment(model)
        }
    }

    private func show(_ purpose: CustomDeviceSheet.Purpose) {
        if let present { present(purpose) } else { sheet = purpose }
    }

    private func label(_ device: DeviceFrame) -> String { Self.label(device, showsSize: showsSizes) }

    static func label(_ device: DeviceFrame, showsSize: Bool) -> String {
        showsSize ? "\(device.name)  \(device.size.width.wholePoints) × \(device.size.height.wholePoints)" : device.name
    }
}
