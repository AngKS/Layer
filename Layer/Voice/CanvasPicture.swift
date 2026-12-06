import CoreGraphics
import Foundation

struct CanvasPicture: Sendable, Equatable {
    enum Detail: Sendable {
        case full
        case compact
    }

    struct Element: Sendable, Equatable {
        var handle: String
        var kind: String
        var text: String
        var frame: CGRect?
        var rotation: Double = 0
        var look: [String] = []
        var isPinned = false
        var isSelected = false
        var isLocked = false
        var isHidden = false
        var layout: String? = nil
        var isContainer = false
        var children: [Element] = []
    }

    struct Screen: Sendable, Equatable {
        var handle: String
        var name: String
        var size: CGSize
        var visibleShare: Double = 0
        var isSelected = false
        var isLocked = false
        var elements: [Element] = []
        var layout: String? = nil
    }

    var screens: [Screen] = []
    var loose: [Element] = []
    var scope: String?
    var devices: [String] = []

    static let empty = CanvasPicture()

    var hasScreens: Bool { !screens.isEmpty }

    func text(_ detail: Detail) -> String {
        guard hasScreens || !loose.isEmpty || !devices.isEmpty else { return "The canvas has no screens yet." }
        var lines: [String] = []
        if hasScreens {
            lines.append("Screens in order (S1 is the first, the last is the newest):")
            let tellsAll = scope == nil && detail == .full
            let focus = scope ?? (detail == .compact ? focusedScreen : nil)
            for screen in screens {
                let isBrief = !tellsAll && screen.handle != focus
                lines.append(Self.line(for: screen, isBrief: isBrief))
                if !isBrief { Self.tell(screen.elements, indent: "  ", into: &lines) }
            }
        } else {
            lines.append("The canvas has no screens yet.")
        }
        if !loose.isEmpty, scope == nil {
            lines.append("Loose on the canvas:")
            Self.tell(loose, indent: "  ", into: &lines)
        }
        if !devices.isEmpty { lines.append("This design's own devices: \(devices.joined(separator: ", ")).") }
        if let scope { lines.append(Self.alone(scope)) }
        return lines.joined(separator: "\n")
    }

    static func alone(_ handle: String) -> String {
        "This change is for \(handle) alone: no new screen can be made and nothing elsewhere can change; if one is asked for, call no tool and say it can't be done here."
    }

    private var focusedScreen: String? {
        if let selected = screens.first(where: { $0.isSelected || Self.everything(in: $0.elements).contains(where: \.isSelected) }) {
            return selected.handle
        }
        if let inView = screens.filter({ $0.visibleShare > 0.3 }).max(by: { $0.visibleShare < $1.visibleShare }) {
            return inView.handle
        }
        return screens.last?.handle
    }

    var selectionInWords: String? {
        var things: [String] = []
        for screen in screens {
            if screen.isSelected { things.append(Self.words(for: screen)) }
            for element in Self.everything(in: screen.elements) where element.isSelected {
                things.append(Self.words(for: element) + " on \(screen.handle)")
            }
        }
        things += Self.everything(in: loose).filter(\.isSelected).map(Self.words(for:))
        return things.isEmpty ? nil : things.joined(separator: "; ")
    }

    func screenInWords(_ handle: String) -> String? {
        screens.first { $0.handle == handle }.map(Self.words(for:))
    }

    private static func everything(in elements: [Element]) -> [Element] {
        elements.flatMap { [$0] + everything(in: $0.children) }
    }

    private static func words(for screen: Screen) -> String {
        "\(screen.handle), the screen \"\(screen.name)\""
    }

    private static func words(for element: Element) -> String {
        let text = element.text.replacingOccurrences(of: "\n", with: " ")
        guard !text.isEmpty else { return "\(element.handle), the \(noun(for: element))" }
        return "\(element.handle), the \(noun(for: element)) \"\(text.count > 48 ? text.prefix(45) + "…" : text)\""
    }

    private static func noun(for element: Element) -> String {
        guard element.isContainer, element.kind == "group", let layout = element.layout,
              let first = layout.split(whereSeparator: { $0 == " " || $0 == "," }).first else { return element.kind }
        return String(first)
    }

    private static func tell(_ elements: [Element], indent: String, into lines: inout [String]) {
        for element in elements {
            lines.append(indent + line(for: element))
            tell(element.children, indent: indent + "  ", into: &lines)
        }
    }

    private static func line(for screen: Screen, isBrief: Bool) -> String {
        var line = "\(screen.handle) \"\(screen.name)\" \(number(screen.size.width))x\(number(screen.size.height))"
        if let layout = screen.layout { line += " \(layout)" }
        if screen.visibleShare > 0.3 { line += " [in view]" }
        if screen.isSelected { line += " [selected]" }
        if screen.isLocked { line += " [locked]" }
        if isBrief {
            let count = everything(in: screen.elements).filter { !$0.isContainer }.count
            line += ", \(count == 1 ? "1 element" : "\(count) elements")"
        } else if screen.elements.isEmpty {
            line += ", empty"
        }
        return line
    }

    private static func line(for element: Element) -> String {
        var parts = [element.handle, element.isContainer ? kindWords(for: element) : element.kind]
        if !element.text.isEmpty {
            let words = element.text.replacingOccurrences(of: "\n", with: " ")
            parts.append("\"\(words.count > 48 ? words.prefix(45) + "…" : words)\"")
        }
        if let frame = element.frame {
            parts.append("x\(number(frame.minX)) y\(number(frame.minY)) w\(number(frame.width)) h\(number(frame.height))")
        }
        if element.rotation != 0 { parts.append("turned \(number(CGFloat(Rotation.shown(element.rotation))))°") }
        parts += element.look
        if element.isPinned { parts.append("[pinned]") }
        if element.isSelected { parts.append("[selected]") }
        if element.isLocked { parts.append("[locked]") }
        if element.isHidden { parts.append("[hidden]") }
        let line = parts.joined(separator: " ")
        guard element.isContainer else { return line }
        return line + (element.children.isEmpty ? ", empty" : ":")
    }

    private static func kindWords(for element: Element) -> String {
        guard let layout = element.layout else { return element.kind }
        return element.kind == "group" ? layout : "\(element.kind), \(layout)"
    }

    private static func number(_ value: CGFloat) -> String {
        guard value.isFinite else { return "0" }
        return String(Int(min(max(value.rounded(), -farthest), farthest)))
    }

    private static let farthest: CGFloat = 1_000_000_000_000
}
