import Foundation

struct RGBColor: Hashable, Codable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(hex: UInt32) {
        red = Double((hex >> 16) & 0xFF) / 255
        green = Double((hex >> 8) & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }
}

enum Theme {
    static let accent = RGBColor(hex: 0xCD6C57)
    static let inkTint = RGBColor(hex: 0x2B2A27)
    static let stickyNote = RGBColor(hex: 0xFCE38A)
}

struct ModelChoice: Hashable, Codable, Sendable {}

enum ModelPreferences {
    static let defaultChoice = ModelChoice()
}
