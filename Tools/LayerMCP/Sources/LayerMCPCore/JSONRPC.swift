import Foundation

public enum JSONRPC {
    static func readMessage(from handle: FileHandle) throws -> Data? {
        var header = Data()
        while true {
            let byte = handle.readData(ofLength: 1)
            if byte.isEmpty { return header.isEmpty ? nil : header }
            header.append(byte)
            if header.count >= 4, header.suffix(4) == Data([13, 10, 13, 10]) { break }
            if header.count >= 2, header.suffix(2) == Data([10, 10]), !header.contains(13) { break }
        }
        let text = String(decoding: header, as: UTF8.self)
        let lengthLine = text.split(whereSeparator: \.isNewline).first { $0.lowercased().hasPrefix("content-length:") }
        guard let lengthLine, let length = Int(lengthLine.split(separator: ":")[1].trimmingCharacters(in: .whitespaces)) else {
            throw Failure(code: -32700, message: "The request wasn't a JSON-RPC message.")
        }
        var body = Data()
        while body.count < length {
            let chunk = handle.readData(ofLength: length - body.count)
            if chunk.isEmpty { break }
            body.append(chunk)
        }
        return body
    }

    static func writeMessage(_ data: Data, to handle: FileHandle) {
        let header = "Content-Length: \(data.count)\r\n\r\n"
        handle.write(Data(header.utf8))
        handle.write(data)
    }

    public static func parse(_ data: Data) throws -> [String: Any] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure(code: -32700, message: "The request wasn't a JSON object.")
        }
        return object
    }

    public static func encode(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    static func result(id: Any?, _ result: Any) -> [String: Any] {
        var object: [String: Any] = ["jsonrpc": "2.0", "result": result]
        if let id { object["id"] = id }
        return object
    }

    static func error(id: Any?, code: Int, message: String) -> [String: Any] {
        var object: [String: Any] = ["jsonrpc": "2.0", "error": ["code": code, "message": message]]
        if let id { object["id"] = id } else { object["id"] = NSNull() }
        return object
    }

    struct Failure: Error {
        var code: Int
        var message: String
    }
}
