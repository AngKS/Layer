import CoreGraphics

enum ElementLayout {
    enum Corner: CaseIterable, Sendable {
        case topLeft, topRight, bottomLeft, bottomRight

        var opposite: Corner {
            switch self {
            case .topLeft: .bottomRight
            case .topRight: .bottomLeft
            case .bottomLeft: .topRight
            case .bottomRight: .topLeft
            }
        }
    }

    static func size(for kind: ElementKind, sketch: CGRect) -> CGSize {
        kind.spec.size.size(sketched: sketch)
    }

    static func keepsSketchedPosition(_ kind: ElementKind) -> Bool {
        kind.spec.keepsSketchedPosition
    }

    static func runsAcross(_ kind: ElementKind) -> Bool {
        kind.spec.runsAcross
    }

    static func frame(for kind: ElementKind, sketch: CGRect, on device: DeviceFrame = .iPhone) -> CGRect {
        var size = size(for: kind, sketch: sketch)
        if runsAcross(kind) {
            size.width += device.size.width - DeviceFrame.iPhone.size.width
        }
        let top = device.safeTop + 8
        let bottom = device.size.height - device.safeBottom - 8 - size.height
        let y = min(max(snap(sketch.midY - size.height / 2, to: 4), top), max(top, bottom))
        var x = (device.size.width - size.width) / 2
        if keepsSketchedPosition(kind) {
            x = min(max(snap(sketch.midX - size.width / 2, to: 4), 16), max(16, device.size.width - 16 - size.width))
        }
        return CGRect(x: x, y: y, width: size.width, height: size.height)
    }

    static func newElementFrame(for kind: ElementKind, on device: DeviceFrame, below visible: [CGRect]) -> CGRect {
        let lowest = visible.map(\.maxY).max()
        let top = (lowest.map { $0 + 16 } ?? device.safeTop + 16)
        var frame = ElementLayout.frame(for: kind, sketch: CGRect(x: device.size.width / 2, y: top, width: 0, height: 0), on: device)
        frame.origin.y = min(top, max(device.safeTop, device.size.height - device.safeBottom - frame.height - 8))
        if keepsSketchedPosition(kind) {
            frame.origin.x = ((device.size.width - frame.width) / 2).rounded()
        }
        return frame
    }

    static let margin: CGFloat = 20
    static let gutter: CGFloat = 12
    static let rhythm: [CGFloat] = DesignTokens.standard.rhythm

    static let titleTwoSize: CGFloat = 22
    static let largeTitleSize: CGFloat = 34

    static func sketchedTitleSize(height: CGFloat, tokens: DesignTokens) -> CGFloat? {
        let size: CGFloat? = switch height {
        case 32: titleTwoSize
        case 48: largeTitleSize
        default: nil
        }
        return size == tokens.textSizes.title ? nil : size
    }

    static func sketched(
        _ kind: ElementKind, sketch: CGRect, on device: DeviceFrame = .iPhone, among others: [CGRect] = []
    ) -> (frame: CGRect, alignment: TextAlignmentChoice?) {
        var frame = Self.frame(for: kind, sketch: sketch, on: device)
        var alignment: TextAlignmentChoice?
        let width = device.size.width
        let isDrawnLeading = sketch.minX < margin + (width - margin * 2) * 0.15 && width / 2 - sketch.midX > width * 0.08

        switch kind.spec.sketchFit {
        case .words(let sizedByHeight):
            if sizedByHeight {
                let height: CGFloat = sketch.height < 34 ? 32 : sketch.height <= 52 ? 40 : 48
                frame.origin.y += (frame.height - height) / 2
                frame.size.height = height
            }
            let rowStart = others
                .filter { $0.minY < sketch.maxY && sketch.minY < $0.maxY && $0.maxX <= sketch.minX + 8 }
                .map(\.maxX).max()
            if let rowStart, width - margin - (rowStart + gutter) >= 60 {
                frame.origin.x = rowStart + gutter
                frame.size.width = width - margin - frame.origin.x
                alignment = .leading
            } else if isDrawnLeading {
                frame.origin.x = margin
                frame.size.width = width - margin * 2
                alignment = .leading
            }
        case .box(let minimum):
            let full = frame.width
            if sketch.width < full * 0.7, sketch.width > 0 {
                let left = (width - full) / 2
                if sketch.width >= full * 0.3 {
                    let half = ((full - gutter) / 2).rounded(.down)
                    frame.size.width = half
                    frame.origin.x = sketch.midX < width / 2 ? left : left + full - half
                } else {
                    frame.size.width = max(snap(sketch.width, to: 4), minimum)
                    frame.origin.x = abs(sketch.midX - width / 2) < width * 0.06
                        ? ((width - frame.width) / 2).rounded()
                        : min(max(snap(sketch.midX - frame.width / 2, to: 4), left), width - left - frame.width)
                }
            }
        case .standard:
            break
        }

        let beside = others.filter { abs($0.midY - frame.midY) < max(12, min($0.height, frame.height) / 2) && !overlapsAcross($0, frame) }
        if let neighbour = beside.min(by: { abs($0.midY - frame.midY) < abs($1.midY - frame.midY) }) {
            frame.origin.y = (neighbour.midY - frame.height / 2).rounded()
        } else if let above = others.filter({ $0.maxY <= frame.minY + 4 && overlapsAcross($0, frame) }).max(by: { $0.maxY < $1.maxY }) {
            let gap = frame.minY - above.maxY
            if let tidy = rhythm.min(by: { abs($0 - gap) < abs($1 - gap) }), abs(tidy - gap) <= 6 {
                frame.origin.y = above.maxY + tidy
            }
        }
        if !isCentered(frame, in: width), let edge = others.map(\.minX).min(by: { abs($0 - frame.minX) < abs($1 - frame.minX) }),
           abs(edge - frame.minX) <= 8 {
            frame.origin.x = edge
        }
        return (frame, alignment)
    }

    private static func overlapsAcross(_ a: CGRect, _ b: CGRect) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX
    }

    static func screenPlacement(for sketch: CGRect, device: DeviceFrame = .iPhone) -> Placement {
        let scale = min(max(sketch.height / device.size.height, 0.15), 3)
        let size = CGSize(width: device.size.width * scale, height: device.size.height * scale)
        return Placement(
            origin: CGPoint(x: (sketch.midX - size.width / 2).rounded(), y: (sketch.midY - size.height / 2).rounded()),
            scale: scale
        )
    }

    static func moved(_ frame: CGRect, by translation: CGSize, snapsToCenter: Bool, in screen: CGSize = DeviceFrame.iPhone.size) -> CGRect {
        var result = frame.offsetBy(dx: translation.width, dy: translation.height)
        result.origin.x.round()
        result.origin.y.round()
        if snapsToCenter, abs(result.midX - screen.width / 2) < 5, result.midY > 0, result.midY < screen.height {
            result.origin.x = (screen.width - result.width) / 2
        }
        return result
    }

    static func resized(_ frame: CGRect, from corner: Corner, by translation: CGSize, kind: ElementKind) -> CGRect {
        let minimum = kind.spec.minimumSize
        var minX = frame.minX, maxX = frame.maxX, minY = frame.minY, maxY = frame.maxY
        switch corner {
        case .topLeft, .bottomLeft: minX = min(frame.minX + translation.width, maxX - minimum.width)
        case .topRight, .bottomRight: maxX = max(frame.maxX + translation.width, minX + minimum.width)
        }
        if !kind.spec.hasFixedHeight {
            switch corner {
            case .topLeft, .topRight: minY = min(frame.minY + translation.height, maxY - minimum.height)
            case .bottomLeft, .bottomRight: maxY = max(frame.maxY + translation.height, minY + minimum.height)
            }
        }
        return CGRect(
            x: minX.rounded(),
            y: minY.rounded(),
            width: (maxX - minX).rounded(),
            height: max((maxY - minY).rounded(), minimum.height)
        )
    }

    static func resizedKeepingShape(_ frame: CGRect, from corner: Corner, by translation: CGSize, kind: ElementKind) -> CGRect {
        var result = resized(frame, from: corner, by: translation, kind: kind)
        guard kind.spec.staysSquare else { return result }
        let side = max(result.width, result.height)
        if corner == .topLeft || corner == .bottomLeft { result.origin.x = result.maxX - side }
        if corner == .topLeft || corner == .topRight { result.origin.y = result.maxY - side }
        result.size = CGSize(width: side, height: side)
        return result
    }

    static func resizedTurned(_ frame: CGRect, degrees: Double, from corner: Corner, by translation: CGSize, kind: ElementKind) -> CGRect {
        guard Rotation.normalized(degrees) != 0 else {
            return resizedKeepingShape(frame, from: corner, by: translation, kind: kind)
        }
        let along = Rotation.rotate(CGPoint(x: translation.width, y: translation.height), about: .zero, by: -degrees)
        let sized = resizedKeepingShape(frame, from: corner, by: CGSize(width: along.x, height: along.y), kind: kind)
        let fixed = TurnedRect(rect: frame, degrees: degrees).corner(corner.opposite)
        let resized = TurnedRect(rect: sized, degrees: degrees)
        let reach = resized.corner(corner.opposite)
        let centre = CGPoint(x: fixed.x - (reach.x - resized.centre.x), y: fixed.y - (reach.y - resized.centre.y))
        return CGRect(x: centre.x - sized.width / 2, y: centre.y - sized.height / 2, width: sized.width, height: sized.height)
    }

    static func resizedProportionally(_ frame: CGRect, degrees: Double, from corner: Corner, by translation: CGSize) -> CGRect {
        guard frame.width > 0, frame.height > 0 else { return frame }
        let along = Rotation.rotate(CGPoint(x: translation.width, y: translation.height), about: .zero, by: -degrees)
        let wider = corner == .topLeft || corner == .bottomLeft ? -along.x : along.x
        let taller = corner == .topLeft || corner == .topRight ? -along.y : along.y
        let across = (frame.width + wider) / frame.width, down = (frame.height + taller) / frame.height
        let scale = max(abs(across - 1) >= abs(down - 1) ? across : down, 8 / min(frame.width, frame.height))
        guard scale != 1 else { return frame }
        let size = CGSize(width: frame.width * scale, height: frame.height * scale)
        let fixed = TurnedRect(rect: frame, degrees: degrees).corner(corner.opposite)
        let resized = TurnedRect(rect: CGRect(origin: .zero, size: size), degrees: degrees)
        let reach = resized.corner(corner.opposite)
        let centre = CGPoint(x: fixed.x - (reach.x - resized.centre.x), y: fixed.y - (reach.y - resized.centre.y))
        return CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
    }

    static func snapThreshold(zoom: CGFloat, placementScale: CGFloat = 1, points: CGFloat = 6) -> CGFloat {
        points / max(placementScale * zoom, 0.01)
    }

    static func snapped(_ frame: CGRect, to others: [CGRect], in container: CGRect?, threshold: CGFloat) -> (frame: CGRect, guides: [SnapGuide]) {
        let targets = others + (container.map { [$0] } ?? [])
        var result = frame
        var guides: [SnapGuide] = []

        for axis in [SnapGuide.Axis.vertical, .horizontal] {
            let aligned = alignmentSnap(frame, among: targets, axis: axis, threshold: threshold)
            let spaced = spacingSnap(frame, among: others, axis: axis, threshold: threshold)
            let chosen: (delta: CGFloat, guide: SnapGuide)?
            switch (aligned, spaced) {
            case let (aligned?, spaced?):
                chosen = abs(aligned.delta) <= abs(spaced.delta) ? aligned : spaced
            case let (aligned?, nil):
                chosen = aligned
            case let (nil, spaced?):
                chosen = spaced
            case (nil, nil):
                chosen = nil
            }
            guard let chosen else { continue }
            if axis == .vertical { result.origin.x += chosen.delta } else { result.origin.y += chosen.delta }
            guides.append(chosen.guide)
        }
        if !guides.isEmpty {
            guides = guides.map { guide in
                let sharing = targets.filter { lines($0, guide.axis).contains { abs($0 - guide.position) < 0.5 } }
                let span = sharing.reduce(result) { $0.union($1) }
                return guide.axis == .vertical
                    ? SnapGuide(axis: .vertical, position: guide.position, start: min(guide.start, span.minY), end: max(guide.end, span.maxY))
                    : SnapGuide(axis: .horizontal, position: guide.position, start: min(guide.start, span.minX), end: max(guide.end, span.maxX))
            }
        }
        return (result, guides)
    }

    static func snappedResize(
        _ frame: CGRect, movingMinX: Bool, movingMaxX: Bool, movingMinY: Bool, movingMaxY: Bool,
        to others: [CGRect], in container: CGRect?, threshold: CGFloat, minimum: CGSize
    ) -> (frame: CGRect, guides: [SnapGuide]) {
        let targets = others + (container.map { [$0] } ?? [])
        var result = frame
        var guides: [SnapGuide] = []

        func snap(_ edge: CGFloat, moving: Bool, axis: SnapGuide.Axis) -> (CGFloat, SnapGuide)? {
            guard moving else { return nil }
            var best: (delta: CGFloat, position: CGFloat)?
            for target in targets {
                for line in lines(target, axis) {
                    let delta = line - edge
                    if abs(delta) <= threshold, abs(delta) < abs(best?.delta ?? .infinity) {
                        best = (delta, line)
                    }
                }
            }
            guard let best else { return nil }
            let sharing = targets.filter { lines($0, axis).contains { abs($0 - best.position) < 0.5 } }
            let span = sharing.reduce(result) { $0.union($1) }
            let guide = axis == .vertical
                ? SnapGuide(axis: .vertical, position: best.position, start: span.minY, end: span.maxY)
                : SnapGuide(axis: .horizontal, position: best.position, start: span.minX, end: span.maxX)
            return (best.position, guide)
        }

        if let (x, guide) = snap(result.minX, moving: movingMinX && !movingMaxX, axis: .vertical),
           result.maxX - x >= minimum.width {
            let maxX = result.maxX
            result.origin.x = x
            result.size.width = maxX - x
            guides.append(guide)
        }
        if let (x, guide) = snap(result.maxX, moving: movingMaxX && !movingMinX, axis: .vertical),
           x - result.minX >= minimum.width {
            result.size.width = x - result.minX
            guides.append(guide)
        }
        if let (y, guide) = snap(result.minY, moving: movingMinY && !movingMaxY, axis: .horizontal),
           result.maxY - y >= minimum.height {
            let maxY = result.maxY
            result.origin.y = y
            result.size.height = maxY - y
            guides.append(guide)
        }
        if let (y, guide) = snap(result.maxY, moving: movingMaxY && !movingMinY, axis: .horizontal),
           y - result.minY >= minimum.height {
            result.size.height = y - result.minY
            guides.append(guide)
        }
        return (result, guides)
    }

    private static func lines(_ rect: CGRect, _ axis: SnapGuide.Axis) -> [CGFloat] {
        axis == .vertical ? [rect.minX, rect.midX, rect.maxX] : [rect.minY, rect.midY, rect.maxY]
    }

    private static func alignmentSnap(
        _ frame: CGRect, among targets: [CGRect], axis: SnapGuide.Axis, threshold: CGFloat
    ) -> (delta: CGFloat, guide: SnapGuide)? {
        var best: (delta: CGFloat, position: CGFloat)?
        for target in targets {
            for line in lines(target, axis) {
                for own in lines(frame, axis) {
                    let delta = line - own
                    if abs(delta) <= threshold, abs(delta) < abs(best?.delta ?? .infinity) {
                        best = (delta, line)
                    }
                }
            }
        }
        guard let best else { return nil }
        let guide = axis == .vertical
            ? SnapGuide(axis: .vertical, position: best.position, start: frame.minY, end: frame.maxY)
            : SnapGuide(axis: .horizontal, position: best.position, start: frame.minX, end: frame.maxX)
        return (best.delta, guide)
    }

    private static func spacingSnap(
        _ frame: CGRect, among others: [CGRect], axis: SnapGuide.Axis, threshold: CGFloat
    ) -> (delta: CGFloat, guide: SnapGuide)? {
        let vertical = axis == .vertical
        func start(_ rect: CGRect) -> CGFloat { vertical ? rect.minX : rect.minY }
        func end(_ rect: CGRect) -> CGFloat { vertical ? rect.maxX : rect.maxY }
        func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
            vertical ? a.maxY > b.minY && a.minY < b.maxY : a.maxX > b.minX && a.minX < b.maxX
        }
        let row = others.filter { overlaps($0, frame) }.sorted { start($0) < start($1) }
        guard !row.isEmpty else { return nil }
        var best: (delta: CGFloat, position: CGFloat)?

        func consider(_ delta: CGFloat, position: CGFloat) {
            guard abs(delta) <= threshold, abs(delta) < abs(best?.delta ?? .infinity) else { return }
            best = (delta, position)
        }

        let left = row.last { end($0) <= start(frame) + threshold }
        let right = row.first { start($0) >= end(frame) - threshold }
        if let left, let right {
            let room = start(right) - end(left) - (end(frame) - start(frame))
            if room >= 0 {
                let target = end(left) + room / 2
                consider(target - start(frame), position: target)
            }
        }
        for (index, neighbor) in row.enumerated() {
            if end(neighbor) <= start(frame) + threshold, index > 0 {
                let gap = start(neighbor) - end(row[index - 1])
                if gap >= 0 {
                    let target = end(neighbor) + gap
                    consider(target - start(frame), position: target)
                }
            }
            if start(neighbor) >= end(frame) - threshold, index + 1 < row.count {
                let gap = start(row[index + 1]) - end(neighbor)
                if gap >= 0 {
                    let target = start(neighbor) - gap
                    consider(target - end(frame), position: target)
                }
            }
        }
        guard let best else { return nil }
        let guide = axis == .vertical
            ? SnapGuide(axis: .vertical, position: best.position, start: frame.minY, end: frame.maxY)
            : SnapGuide(axis: .horizontal, position: best.position, start: frame.minX, end: frame.maxX)
        return (best.delta, guide)
    }

    static func snappedToGrid(_ frame: CGRect, spacing: CGFloat, placement: Placement) -> CGRect {
        guard spacing > 0 else { return frame }
        let canvas = placement.canvasRect(for: frame)
        let origin = CGPoint(x: (canvas.minX / spacing).rounded() * spacing, y: (canvas.minY / spacing).rounded() * spacing)
        var result = frame
        result.origin = placement.localPoint(for: origin)
        result.origin.x = (result.origin.x * 10).rounded() / 10
        result.origin.y = (result.origin.y * 10).rounded() / 10
        return result
    }

    static func aligned(_ frame: CGRect, _ alignment: Alignment, in screen: CGSize) -> CGRect {
        var result = frame
        switch alignment {
        case .left: result.origin.x = 0
        case .centerX: result.origin.x = ((screen.width - frame.width) / 2).rounded()
        case .right: result.origin.x = screen.width - frame.width
        case .top: result.origin.y = 0
        case .centerY: result.origin.y = ((screen.height - frame.height) / 2).rounded()
        case .bottom: result.origin.y = screen.height - frame.height
        }
        return result
    }

    static func aligned(_ frames: [CGRect], _ alignment: Alignment) -> [CGRect] {
        guard let area = frames.dropFirst().reduce(frames.first, { $0?.union($1) }) else { return frames }
        return frames.map { frame in
            var result = frame
            switch alignment {
            case .left: result.origin.x = area.minX
            case .centerX: result.origin.x = area.midX - frame.width / 2
            case .right: result.origin.x = area.maxX - frame.width
            case .top: result.origin.y = area.minY
            case .centerY: result.origin.y = area.midY - frame.height / 2
            case .bottom: result.origin.y = area.maxY - frame.height
            }
            return result
        }
    }

    static func distributed(_ frames: [CGRect], _ distribution: Distribution) -> [CGRect] {
        guard frames.count >= 3 else { return frames }
        func start(_ frame: CGRect) -> CGFloat { distribution == .horizontal ? frame.minX : frame.minY }
        func length(_ frame: CGRect) -> CGFloat { distribution == .horizontal ? frame.width : frame.height }

        let order = frames.indices.sorted { start(frames[$0]) < start(frames[$1]) }
        guard let first = order.first, let last = order.last else { return frames }
        let span = start(frames[last]) + length(frames[last]) - start(frames[first])
        let gap = (span - frames.map(length).reduce(0, +)) / CGFloat(frames.count - 1)

        var result = frames
        var next = start(frames[first])
        for index in order {
            if distribution == .horizontal { result[index].origin.x = next } else { result[index].origin.y = next }
            next += length(frames[index]) + gap
        }
        return result
    }

    enum Distribution: CaseIterable, Sendable {
        case horizontal, vertical

        var name: String {
            switch self {
            case .horizontal: "Distribute Horizontally"
            case .vertical: "Distribute Vertically"
            }
        }

        var symbol: String {
            switch self {
            case .horizontal: "distribute.horizontal.center"
            case .vertical: "distribute.vertical.center"
            }
        }
    }

    enum Alignment: CaseIterable, Sendable {
        case left, centerX, right, top, centerY, bottom

        var name: String {
            switch self {
            case .left: "Align Left"
            case .centerX: "Align Centres"
            case .right: "Align Right"
            case .top: "Align Top"
            case .centerY: "Align Middles"
            case .bottom: "Align Bottom"
            }
        }

        var symbol: String {
            switch self {
            case .left: "align.horizontal.left"
            case .centerX: "align.horizontal.center"
            case .right: "align.horizontal.right"
            case .top: "align.vertical.top"
            case .centerY: "align.vertical.center"
            case .bottom: "align.vertical.bottom"
            }
        }
    }

    static func isCentered(_ frame: CGRect, in width: CGFloat = DeviceFrame.iPhone.size.width) -> Bool {
        abs(frame.midX - width / 2) <= 1
    }

    private static func snap(_ value: CGFloat, to step: CGFloat) -> CGFloat {
        (value / step).rounded() * step
    }
}

struct SnapGuide: Equatable, Sendable {
    enum Axis: Sendable { case vertical, horizontal }
    var axis: Axis
    var position: CGFloat
    var start: CGFloat
    var end: CGFloat
}

struct SpacingGuides: Equatable, Sendable {
    struct Gap: Equatable, Sendable {
        var start: CGPoint
        var end: CGPoint
        var distance: CGFloat { (abs(end.x - start.x) + abs(end.y - start.y)).rounded() }
    }

    var top: Gap
    var left: Gap
    var bottom: Gap
    var right: Gap
    var isCentered: Bool

    var gaps: [Gap] { [top, left, bottom, right] }

    static func measure(_ frame: CGRect, among others: [CGRect], in container: CGRect?) -> SpacingGuides {
        let beside = others.filter { $0.maxY > frame.minY && $0.minY < frame.maxY }
        let stacked = others.filter { $0.maxX > frame.minX && $0.minX < frame.maxX }

        let above = stacked.filter { $0.maxY <= frame.minY }.map(\.maxY).max() ?? container?.minY ?? frame.minY
        let below = stacked.filter { $0.minY >= frame.maxY }.map(\.minY).min() ?? container?.maxY ?? frame.maxY
        let before = beside.filter { $0.maxX <= frame.minX }.map(\.maxX).max() ?? container?.minX ?? frame.minX
        let after = beside.filter { $0.minX >= frame.maxX }.map(\.minX).min() ?? container?.maxX ?? frame.maxX

        return SpacingGuides(
            top: Gap(start: CGPoint(x: frame.midX, y: above), end: CGPoint(x: frame.midX, y: frame.minY)),
            left: Gap(start: CGPoint(x: before, y: frame.midY), end: CGPoint(x: frame.minX, y: frame.midY)),
            bottom: Gap(start: CGPoint(x: frame.midX, y: frame.maxY), end: CGPoint(x: frame.midX, y: below)),
            right: Gap(start: CGPoint(x: frame.maxX, y: frame.midY), end: CGPoint(x: after, y: frame.midY)),
            isCentered: container.map { abs(frame.midX - $0.midX) <= 1 } ?? false
        )
    }
}

extension TurnedRect {
    func corner(_ corner: ElementLayout.Corner) -> CGPoint {
        switch corner {
        case .topLeft: corners[0]
        case .topRight: corners[1]
        case .bottomRight: corners[2]
        case .bottomLeft: corners[3]
        }
    }
}
