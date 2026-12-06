enum Rotation {
    static func normalized(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0 }
        let wrapped = degrees.truncatingRemainder(dividingBy: 360)
        let kept = wrapped < 0 ? wrapped + 360 : wrapped
        return kept >= 360 ? 0 : kept
    }

    static func shown(_ degrees: Double) -> Double {
        normalized(degrees.rounded())
    }

    static func kept(_ degrees: Double) -> Double? {
        let kept = normalized(degrees)
        return kept < 0.0001 || kept > 360 - 0.0001 ? nil : kept
    }
}
