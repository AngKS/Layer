import CoreGraphics
import Foundation

// The image's aspect (spec §4; plan 3, Task 7): a shape it keeps as its width changes. A property beyond the seven, held
// in `content.others` and read and written as every property is.

extension PropertyKey {
    static let aspect: PropertyKey = "aspect"
}

extension PropertySpec {
    /// An image's shape (spec §4).
    static let aspect = PropertySpec(
        key: .aspect, type: .choice(["none", "square", "4:3", "16:9", "3:4"]), defaultValue: .text("none"),
        placeholder: nil, label: "Aspect", spokenName: "aspect ratio", outline: .lookWords([
            ValueWords(value: .text("none"), words: ["any aspect", "free aspect"]),
            ValueWords(value: .text("square"), words: ["square", "1:1"]),
            ValueWords(value: .text("4:3"), words: ["4:3"]),
            ValueWords(value: .text("16:9"), words: ["16:9"]),
            ValueWords(value: .text("3:4"), words: ["3:4"]),
        ])
    )

    /// Width ÷ height for an aspect word: "square" 1, "4:3" 4/3, "16:9" 16/9, "3:4" 3/4; nil for "none" or any other.
    static func ratio(ofAspect word: String) -> CGFloat? {
        switch word {
        case "square": 1
        case "4:3": CGFloat(4) / 3
        case "16:9": CGFloat(16) / 9
        case "3:4": CGFloat(3) / 4
        default: nil
        }
    }
}
