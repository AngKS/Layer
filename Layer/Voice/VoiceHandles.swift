import Foundation

@MainActor
final class VoiceHandles {
    private var screenNumbers: [TreeScreen.ID: Int] = [:]
    private var nodeNumbers: [UUID: Int] = [:]
    private var screens: [Int: TreeScreen.ID] = [:]
    private var nodes: [Int: UUID] = [:]

    func handle(forScreen id: TreeScreen.ID) -> String {
        if let number = screenNumbers[id] { return "S\(number)" }
        let number = screenNumbers.count + 1
        screenNumbers[id] = number
        screens[number] = id
        return "S\(number)"
    }

    func handle(forNode id: UUID) -> String {
        if let number = nodeNumbers[id] { return "E\(number)" }
        let number = nodeNumbers.count + 1
        nodeNumbers[id] = number
        nodes[number] = id
        return "E\(number)"
    }

    func screen(_ handle: String) -> TreeScreen.ID? {
        Self.number(in: handle, after: "S").flatMap { screens[$0] }
    }

    func node(_ handle: String) -> UUID? {
        Self.number(in: handle, after: "E").flatMap { nodes[$0] }
    }

    static func tidied(_ handle: String) -> String? {
        for letter in ["S", "E"] {
            if let number = number(in: handle, after: letter) { return "\(letter)\(number)" }
        }
        return nil
    }

    private static func number(in handle: String, after letter: String) -> Int? {
        let cleaned = handle.uppercased().filter { !$0.isWhitespace && $0 != "#" }
        guard cleaned.hasPrefix(letter) else { return nil }
        let digits = cleaned.dropFirst()
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
        return Int(digits)
    }
}
