import Foundation

extension TreeContent {
    func device(of screen: TreeScreen) -> DeviceFrame { settings.device(named: screen.deviceID) }
}

extension CanvasSettings {
    func customDevice(named name: String) -> DeviceFrame? {
        let wanted = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        return customDevices.first {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(wanted) == .orderedSame
        }
    }
}
