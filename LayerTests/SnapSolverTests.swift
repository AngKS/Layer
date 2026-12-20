import CoreGraphics
@testable import Layer
import Testing

struct SnapSolverTests {
    @Test func thresholdShrinksWithZoomAndScreenScale() {
        #expect(ElementLayout.snapThreshold(zoom: 1) == 6)
        #expect(ElementLayout.snapThreshold(zoom: 2) == 3)
        #expect(ElementLayout.snapThreshold(zoom: 1, placementScale: 0.5) == 12)
        #expect(ElementLayout.snapThreshold(zoom: 0, placementScale: 0) == 600)
    }

    @Test func aMoveSnapsLeadingCentreAndTrailingToASibling() {
        let neighbour = CGRect(x: 40, y: 80, width: 100, height: 40)
        let leading = ElementLayout.snapped(CGRect(x: 43, y: 200, width: 80, height: 30), to: [neighbour], in: nil, threshold: 5)
        #expect(leading.frame.minX == 40)
        #expect(leading.guides.contains { $0.axis == .vertical && $0.position == 40 })

        let centre = ElementLayout.snapped(CGRect(x: 52, y: 200, width: 80, height: 30), to: [neighbour], in: nil, threshold: 5)
        #expect(centre.frame.midX == neighbour.midX)

        let trailing = ElementLayout.snapped(CGRect(x: 63, y: 200, width: 80, height: 30), to: [neighbour], in: nil, threshold: 5)
        #expect(trailing.frame.maxX == neighbour.maxX)
    }

    @Test func aMoveSnapsToTheScreenEdgesAndCentres() {
        let screen = CGRect(x: 0, y: 0, width: 390, height: 844)
        let leading = ElementLayout.snapped(CGRect(x: 3, y: 100, width: 80, height: 30), to: [], in: screen, threshold: 5)
        #expect(leading.frame.minX == 0)

        let centre = ElementLayout.snapped(CGRect(x: 152, y: 400, width: 80, height: 30), to: [], in: screen, threshold: 5)
        #expect(centre.frame.midX == screen.midX)
        #expect(centre.guides.contains { $0.axis == .vertical && $0.position == screen.midX })

        let trailing = ElementLayout.snapped(CGRect(x: 308, y: 100, width: 80, height: 30), to: [], in: screen, threshold: 5)
        #expect(trailing.frame.maxX == screen.maxX)

        let top = ElementLayout.snapped(CGRect(x: 40, y: 2, width: 80, height: 30), to: [], in: screen, threshold: 5)
        #expect(top.frame.minY == 0)

        let middle = ElementLayout.snapped(CGRect(x: 40, y: 405, width: 80, height: 30), to: [], in: screen, threshold: 5)
        #expect(middle.frame.midY == screen.midY)

        let bottom = ElementLayout.snapped(CGRect(x: 40, y: 812, width: 80, height: 30), to: [], in: screen, threshold: 5)
        #expect(bottom.frame.maxY == screen.maxY)
    }

    @Test func equalSpacingSnapsAFrameBetweenTwoNeighbours() {
        let left = CGRect(x: 20, y: 100, width: 40, height: 40)
        let right = CGRect(x: 140, y: 100, width: 40, height: 40)
        let dragged = CGRect(x: 76, y: 104, width: 40, height: 32)
        let (frame, guides) = ElementLayout.snapped(dragged, to: [left, right], in: nil, threshold: 6)
        #expect(frame.minX == 80)
        #expect(frame.minX - left.maxX == right.minX - frame.maxX)
        #expect(!guides.isEmpty)
    }

    @Test func equalSpacingMatchesANeighboursGap() {
        let first = CGRect(x: 10, y: 40, width: 30, height: 20)
        let second = CGRect(x: 50, y: 40, width: 30, height: 20)
        let dragged = CGRect(x: 93, y: 42, width: 30, height: 20)
        let (frame, _) = ElementLayout.snapped(dragged, to: [first, second], in: nil, threshold: 5)
        #expect(frame.minX == 90)
        #expect(frame.minX - second.maxX == second.minX - first.maxX)
    }

    @Test func aResizeSnapsTheMovingEdgeAndKeepsTheOppositeEdge() {
        let neighbour = CGRect(x: 40, y: 80, width: 120, height: 40)
        let grown = CGRect(x: 40, y: 200, width: 117, height: 30)
        let (frame, guides) = ElementLayout.snappedResize(
            grown, movingMinX: false, movingMaxX: true, movingMinY: false, movingMaxY: false,
            to: [neighbour], in: nil, threshold: 5, minimum: CGSize(width: 32, height: 16)
        )
        #expect(frame.minX == 40)
        #expect(frame.maxX == 160)
        #expect(guides.contains { $0.axis == .vertical && $0.position == 160 })
    }

    @Test func aResizeDoesNotSnapAStillEdge() {
        let neighbour = CGRect(x: 10, y: 10, width: 50, height: 50)
        let frame = CGRect(x: 12, y: 80, width: 40, height: 20)
        let snapped = ElementLayout.snappedResize(
            frame, movingMinX: false, movingMaxX: true, movingMinY: false, movingMaxY: false,
            to: [neighbour], in: nil, threshold: 5, minimum: CGSize(width: 20, height: 10)
        )
        #expect(snapped.frame.minX == 12)
    }

    @Test func farFromEveryCandidateNothingSnaps() {
        let dragged = CGRect(x: 117, y: 413, width: 50, height: 20)
        let (frame, guides) = ElementLayout.snapped(dragged, to: [CGRect(x: 0, y: 0, width: 30, height: 30)], in: nil, threshold: 4)
        #expect(frame == dragged)
        #expect(guides.isEmpty)
    }
}
