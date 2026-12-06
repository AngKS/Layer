struct A2UIDiagnostic: Equatable, Sendable {
    enum Reason: String, CaseIterable, Sendable {
        case notVersion1
        case parseFailed
        case duplicateID
        case noCatalog
        case invalidComponent
        case unknownComponent
        case missingRoot
        case cycle
        case unresolved
        case unreachable
        case tooDeep
        case binding
        case template
        case actionNotRun
        case functionNotRun
        case nearestKind
    }

    var reason: Reason
    var componentID: String?
    var path: String?
    var message: String
}
