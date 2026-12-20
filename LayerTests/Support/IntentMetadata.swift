import Foundation

enum IntentMetadata {
    enum Missing: Error, CustomStringConvertible {
        case file, intent(String), parameter(String, String), enumeration(String)

        var description: String {
            switch self {
            case .file: "Metadata.appintents/extract.actionsdata isn't in the app"
            case .intent(let intent): "no action \(intent)"
            case .parameter(let intent, let parameter): "\(intent) has no parameter \(parameter)"
            case .enumeration(let identifier): "no enum \(identifier)"
            }
        }
    }

    static func intentDescription(_ intent: String) throws -> String {
        let action = try self.action(intent)
        guard let metadata = action["descriptionMetadata"] as? [String: Any],
              let text = metadata["descriptionText"] as? [String: Any],
              let key = text["key"] as? String else { throw Missing.intent(intent) }
        return key
    }

    static func parameterDescription(_ intent: String, _ parameter: String) throws -> String {
        let parameters = try action(intent)["parameters"] as? [[String: Any]] ?? []
        guard let found = parameters.first(where: { $0["name"] as? String == parameter }),
              let description = found["parameterDescription"] as? [String: Any],
              let key = description["key"] as? String else { throw Missing.parameter(intent, parameter) }
        return key
    }

    static func enumCases(_ identifier: String) throws -> [(identifier: String, title: String)] {
        let enums = try metadata()["enums"] as? [[String: Any]] ?? []
        guard let found = enums.first(where: { $0["identifier"] as? String == identifier }),
              let cases = found["cases"] as? [[String: Any]] else { throw Missing.enumeration(identifier) }
        return try cases.map { item in
            guard let id = item["identifier"] as? String,
                  let representation = item["displayRepresentation"] as? [String: Any],
                  let title = representation["title"] as? [String: Any],
                  let key = title["key"] as? String else { throw Missing.enumeration(identifier) }
            return (id, key)
        }
    }

    static func userFacingText() throws -> [(place: String, text: String)] {
        var found: [(place: String, text: String)] = []
        collect(try metadata(), path: "", into: &found)
        return found
    }

    static func listedNames(in text: String, after opening: String) -> [String] {
        guard let start = text.range(of: opening) else { return [] }
        var names = [String(text[start.upperBound...].prefix { $0 != "." })]
        for separator in [", ", " or ", " and "] {
            names = names.flatMap { $0.components(separatedBy: separator) }
        }
        return names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private static func action(_ intent: String) throws -> [String: Any] {
        guard let action = (try metadata()["actions"] as? [String: Any])?[intent] as? [String: Any] else {
            throw Missing.intent(intent)
        }
        return action
    }

    private static func collect(_ any: Any, path: String, into found: inout [(place: String, text: String)]) {
        if let dict = any as? [String: Any] {
            if let key = dict["key"] as? String, isUserFacing(path) {
                found.append((path, key))
            }
            for (name, value) in dict {
                collect(value, path: path.isEmpty ? name : "\(path).\(name)", into: &found)
            }
        } else if let array = any as? [Any] {
            for (index, value) in array.enumerated() {
                collect(value, path: "\(path)[\(index)]", into: &found)
            }
        } else if let text = any as? String, isUserFacing(path) {
            found.append((path, text))
        }
    }

    private static func isUserFacing(_ path: String) -> Bool {
        let lowered = path.lowercased()
        return lowered.contains("title")
            || lowered.contains("description")
            || lowered.contains("phrase")
            || lowered.contains("displayrepresentation")
    }

    private static func metadata() throws -> [String: Any] {
        guard let url = Bundle.main.url(forResource: "extract", withExtension: "actionsdata", subdirectory: "Metadata.appintents")
        else { throw Missing.file }
        guard let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] else {
            throw Missing.file
        }
        return object
    }
}
