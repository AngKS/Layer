import CoreGraphics
import Foundation

extension LayerNode {
    var aspectWord: String? {
        if !content.others.isEmpty, case .text(let word)? = content.others[.aspect] {
            return kind.spec.property(.aspect) != nil ? word : nil
        }
        return PropertySpec.aspectByDefault[kind]
    }

    var aspectRatio: CGFloat? {
        aspectWord.flatMap(PropertySpec.ratio(ofAspect:))
    }

    var frameKeptToItsAspect: CGRect? {
        guard let ratio = aspectRatio else { return nil }
        let width = frame.size.width.isFinite ? frame.size.width : 0
        let height = width > 0 ? min((width / ratio + 0.5).rounded(.down), LayoutEngine.maximumLength) : 0
        let size = CGSize(width: width, height: height)
        return size == frame.size ? nil : CGRect(origin: frame.origin, size: size)
    }
}

extension LayerNode {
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
