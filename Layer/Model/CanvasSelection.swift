import Foundation

enum CanvasSelection: Hashable, Sendable {
    case element(NodeRef)
    case screen(TreeScreen.ID)
    case several(Set<CanvasSelection>)
}

extension CanvasSelection {
    init?(_ things: some Sequence<CanvasSelection>) {
        var single = Set(things.flatMap(\.things))
        let screens = Set(single.compactMap { thing -> TreeScreen.ID? in
            if case .screen(let id) = thing { id } else { nil }
        })
        if !screens.isEmpty {
            single = single.filter { thing in
                guard case .element(let ref) = thing, case .screen(let id) = ref.host else { return true }
                return !screens.contains(id)
            }
        }
        switch single.count {
        case 0: return nil
        case 1: self = single[single.startIndex]
        default: self = .several(single)
        }
    }

    var things: Set<CanvasSelection> {
        if case .several(let things) = self { things } else { [self] }
    }

    var isSeveral: Bool {
        if case .several = self { true } else { false }
    }

    func contains(_ thing: CanvasSelection) -> Bool {
        self == thing || things.contains(thing)
    }

    func toggling(_ thing: CanvasSelection) -> CanvasSelection? {
        CanvasSelection(things.symmetricDifference(thing.things))
    }

    func removing(_ thing: CanvasSelection) -> CanvasSelection? {
        CanvasSelection(things.subtracting(thing.things))
    }
}
