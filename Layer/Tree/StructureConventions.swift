import CoreGraphics
import Foundation

enum StructureConventions {
    static let rowCentreTolerance: CGFloat = 6
    static let rowEdgeTolerance: CGFloat = 4
    static let rowHeightRatio: CGFloat = 2
    static let rowLargestGap: CGFloat = 32
    static let columnLeast = 3
    static let columnEdgeTolerance: CGFloat = 4
    static let columnGapVariation: CGFloat = 4
    static let gridLeastRows = 2
    static let gridLeastColumns = 2
    static let gridEdgeTolerance: CGFloat = 4
    static let gridCellSizeVariation = 0.2
    static let gridMostColumns = 12
    static let enclosedShare = 0.9
    static let automatic = 0.8
    static let offered = 0.5
    static let tidyAutomatic = 0.5
    static let furthestAutomaticMove: CGFloat = 8
    static let offerLifetime: Duration = .seconds(8)
    static let reach: CGFloat = 48
    static let gridSearchedTogether = 64
    static let centredShare = 0.06
    static let proportionalShare = 0.9
    static let marginZoneShare = 0.15
}

extension LayerNode.PlacementIntent {
    static func of(_ rect: CGRect, screenWidth: CGFloat, margin: CGFloat) -> Self {
        let content = max(screenWidth - 2 * margin, 0)
        let zone = content * StructureConventions.marginZoneShare
        if rect.width >= StructureConventions.proportionalShare * content, content > 0 { return .proportional }
        if abs(rect.midX - screenWidth / 2) <= StructureConventions.centredShare * screenWidth { return .centered }
        if rect.minX < margin + zone { return .leading }
        if rect.maxX > screenWidth - margin - zone { return .trailing }
        return .fixed
    }
}
