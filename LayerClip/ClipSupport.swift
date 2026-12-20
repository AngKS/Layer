import Foundation
import SwiftUI

struct ModelChoice: Codable, Hashable, Sendable {
    var provider: String
    var model: String?

    static let appleIntelligence = ModelChoice(provider: "appleIntelligence", model: nil)
}

enum ModelPreferences {
    static var defaultChoice: ModelChoice { .appleIntelligence }
}

extension EnvironmentValues {
    @Entry var isCanvasZooming = false
}

enum SketchConventions {
    static let radioFraction: CGFloat = 0.085
    static var radioPoints: Int { Int((radioFraction * DeviceFrame.iPhone.size.width).rounded(.down)) }
}

extension TreeScreen {
    var placement: Placement { Placement(origin: origin, scale: scale) }

    func canvasFrame(on device: DeviceFrame) -> CGRect {
        CGRect(origin: origin, size: CGSize(width: device.size.width * scale, height: device.size.height * scale))
    }
}

extension Array {
    func isShared(with other: [Element]) -> Bool {
        count == other.count
            && withUnsafeBufferPointer { mine in other.withUnsafeBufferPointer { theirs in mine.baseAddress == theirs.baseAddress } }
    }
}

#if DEBUG
@MainActor
enum CanvasWork {}
#endif
