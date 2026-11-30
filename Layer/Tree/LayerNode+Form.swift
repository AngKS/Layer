import CoreGraphics
import Foundation

// A node's form: the shape an image keeps (plan 3, Task 7).

extension LayerNode {
    /// Its aspect's width ÷ height when its kind has the property and it holds one but none; nil otherwise. Returns at
    /// once when `content.others` is empty (call 19), so layout looks no key up on a node that holds none.
    var aspectRatio: CGFloat? {
        guard !content.others.isEmpty, case .text(let word)? = content.others[.aspect],
              kind.spec.property(.aspect) != nil else { return nil }
        return PropertySpec.ratio(ofAspect: word)
    }

    /// Its frame with its height its width ÷ ratio, on whole points (half up), its top-left kept; nil when it has no
    /// aspect or already has that height. A width that isn't a positive finite number gives a height of 0.
    var frameKeptToItsAspect: CGRect? {
        guard let ratio = aspectRatio else { return nil }
        let width = frame.size.width.isFinite ? frame.size.width : 0
        let height = width > 0 ? min((width / ratio + 0.5).rounded(.down), LayoutEngine.maximumLength) : 0
        let size = CGSize(width: width, height: height)
        return size == frame.size ? nil : CGRect(origin: frame.origin, size: size)
    }
}
