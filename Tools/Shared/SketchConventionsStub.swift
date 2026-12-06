import CoreGraphics

enum SketchConventions {
    static let radioFraction: CGFloat = 0.085
    static var radioPoints: Int { Int((radioFraction * DeviceFrame.iPhone.size.width).rounded(.down)) }
}
