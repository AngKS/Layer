import Foundation

struct NodeRef: Hashable, Sendable {
    typealias Host = TreeIndex.Host
    var host: Host
    var node: UUID
}
