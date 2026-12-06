import CoreGraphics
import Foundation

enum UnfixedIssue: String, CaseIterable, Sendable {
    case runsOffTheScreen, overflowsItsContainer, textTooSmall, controlTooSmall

    var title: String {
        switch self {
        case .runsOffTheScreen: String(localized: "Runs off the screen")
        case .overflowsItsContainer: String(localized: "Doesn't fit its row, column or grid")
        case .textTooSmall: String(localized: "Text too small")
        case .controlTooSmall: String(localized: "Control too small")
        }
    }

    static func found(in laidOut: LayerNode, on device: DeviceFrame, diagnostics: [LayoutDiagnostic] = [],
                      among generated: Set<UUID>? = nil) -> [UnfixedIssue: [UUID]] {
        var found: [UnfixedIssue: [UUID]] = [:]
        func note(_ issue: UnfixedIssue, _ node: UUID?) {
            guard let node, generated.map({ $0.contains(node) }) ?? true, found[issue]?.contains(node) != true else { return }
            found[issue, default: []].append(node)
        }
        for issue in TreeValidator.check(laidOut, on: device) {
            switch issue.kind {
            case .clipped: note(.runsOffTheScreen, issue.node)
            case .smallText: note(.textTooSmall, issue.node)
            case .smallControl: note(.controlTooSmall, issue.node)
            case .notAllowedHere, .tooDeep, .tooMany, .badGeometry, .tabBarsMerged: break
            }
        }
        for diagnostic in diagnostics where diagnostic.kind == .overflow { note(.overflowsItsContainer, diagnostic.node) }
        return found
    }

    static func counts(_ found: [UnfixedIssue: [UUID]]) -> [(issue: UnfixedIssue, count: Int)] {
        allCases.compactMap { issue in found[issue].map { (issue, $0.count) } }
    }

    static func nodes(in found: [UnfixedIssue: [UUID]]) -> Int { Set(found.values.joined()).count }

    func clause(_ count: Int) -> String {
        let one = count == 1
        switch self {
        case .runsOffTheScreen: return one ? "1 thing runs off the screen" : "\(count) things run off the screen"
        case .overflowsItsContainer:
            return one ? "1 thing doesn't fit its row, column or grid" : "\(count) things don't fit their row, column or grid"
        case .textTooSmall: return one ? "1 text is too small" : "\(count) texts are too small"
        case .controlTooSmall: return one ? "1 control is too small" : "\(count) controls are too small"
        }
    }

    static func sentence(_ found: [UnfixedIssue: [UUID]]) -> String {
        let clauses = counts(found).map { $0.issue.clause($0.count) }
        guard let last = clauses.last else { return "" }
        return clauses.count == 1 ? last : clauses.dropLast().joined(separator: ", ") + " and " + last
    }

    static func report(leftOut: Int, _ found: [UnfixedIssue: [UUID]]) -> String? {
        var sentences: [String] = []
        if leftOut > 0 { sentences.append("\(leftOut == 1 ? "1 part" : "\(leftOut) parts") couldn't be brought in.") }
        if nodes(in: found) > 0 { sentences.append("\(sentence(found)).") }
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}
