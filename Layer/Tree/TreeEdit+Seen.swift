import CoreGraphics

extension TreeEdit {
    struct Seen {
        private let shapes: [CGRect]
        private let drawn: [Bool]
        private var known: [Bool?]

        init(shapes: [CGRect], drawn: [Bool]) {
            self.shapes = shapes
            self.drawn = drawn
            known = Array(repeating: nil, count: shapes.count)
        }

        mutating func callAsFunction(_ at: Int) -> Bool {
            if let seen = known[at] { return seen }
            let seen = drawn[at] && !shapes.indices.contains { over in
                over > at && drawn[over] && shapes[over].contains(shapes[at])
            }
            known[at] = seen
            return seen
        }
    }

    static func slot(_ ruled: Int, movedInto lowest: Int, _ highest: Int) -> Int {
        lowest <= highest ? min(max(ruled, lowest), highest) : ruled
    }
}
