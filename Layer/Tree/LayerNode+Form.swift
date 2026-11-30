import CoreGraphics
import Foundation

// A node's form: the shape an image keeps (plan 3, Task 7), and the alignment a container gives its text (Task 10).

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

extension LayerNode {
    /// The alignment this container gives text with none of its own (calls 3, 10): a column's start or fill leading,
    /// centre centre, end trailing; a row's leading; a grid's or overlay's by its horizontal edge. Nil when it is free
    /// or a leaf.
    var textAlignmentForChildren: TextAlignmentChoice? {
        guard isContainer else { return nil }
        switch resolvedLayout {
        case .free:
            return nil
        case .stack(let stack):
            guard stack.axis == .vertical else { return .leading }
            switch stack.alignment {
            case .start, .fill: return .leading
            case .center: return .center
            case .end: return .trailing
            }
        case .grid(let grid):
            return Self.textAlignment(of: grid.alignment.horizontal)
        case .overlay(let alignment):
            return Self.textAlignment(of: alignment.horizontal)
        }
    }

    /// Gives every leaf below this node whose kind `alignsWithItsContainer`, has no alignment of its own and isn't in
    /// `kept`, its container's `textAlignmentForChildren`. Free containers' text is left as it is.
    mutating func alignTextWithContainers(leaving kept: Set<UUID> = []) {
        let given = textAlignmentForChildren
        for index in children.indices {
            if children[index].isContainer {
                children[index].alignTextWithContainers(leaving: kept)
            } else if let given, children[index].style.textAlignment == nil,
                      children[index].kind.spec.alignsWithItsContainer, !kept.contains(children[index].id) {
                children[index].style.textAlignment = given
            }
        }
    }

    private static func textAlignment(of edge: Edge3) -> TextAlignmentChoice {
        switch edge {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }
}
