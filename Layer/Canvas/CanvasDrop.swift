import CoreTransferable
import Foundation
import UniformTypeIdentifiers

enum CanvasDrop {
    enum Payload: Equatable {
        case assets([String])
        case a2ui(Data)
        case tooLarge
    }

    static func payload(of strings: [String]) -> Payload? {
        let assets = strings.filter { AssetLibrary.asset(id: $0) != nil }
        if !assets.isEmpty { return .assets(assets) }
        return strings.first(where: A2UIImporter.looksLikeA2UI).map { .a2ui(Data($0.utf8)) }
    }

    static func payload(ofDropped items: [DroppedText]) -> Payload? {
        if let payload = payload(of: items.compactMap(\.text)) { return payload }
        return items.contains(where: \.isTooLarge) ? .tooLarge : nil
    }

    struct DroppedText: Transferable {
        let text: String?

        var isTooLarge: Bool { text == nil }

        init(text: String) {
            self.text = text
        }

        init(file: URL) throws {
            if let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > A2UIImporter.maximumBytes {
                text = nil
            } else {
                text = try String(contentsOf: file, encoding: .utf8)
            }
        }

        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .json) { received in
                try DroppedText(file: received.file)
            }
            ProxyRepresentation(importing: { (text: String) in DroppedText(text: text) })
        }
    }
}
