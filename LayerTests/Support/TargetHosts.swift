import Foundation
@testable import Layer

extension TreeTargets {
    var byHost: [NodeRef.Host: [Target]] {
        Dictionary(uniqueKeysWithValues: hosts.map { ($0.key, $0.value) })
    }

    func refs(on host: NodeRef.Host) -> [NodeRef] {
        (byHost[host] ?? []).map { NodeRef(host: host, node: $0.id) }
    }
}
