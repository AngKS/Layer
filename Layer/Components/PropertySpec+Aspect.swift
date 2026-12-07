import CoreGraphics
import Foundation

extension PropertyKey {
    static let aspect: PropertyKey = "aspect"
}

extension PropertySpec {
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

    static let aspectByDefault: [ElementKind: String] = ElementKind.allCases.reduce(into: [:]) { found, kind in
        guard case .text(let word)? = kind.spec.property(.aspect)?.defaultValue, ratio(ofAspect: word) != nil else { return }
        found[kind] = word
    }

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
