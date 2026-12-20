import Foundation
import Combine

/// 节点列表（预设 + 自定义，N-03/N-08）。
final class RelayNodeStore: JSONStore<RelayNode> {
    init() {
        super.init(location: Paths.relayNodesIndex)
        if items.isEmpty {
            items = Self.defaultNodes
            try? persist()
        }
    }

    func list() -> [RelayNode] {
        items.sorted {
            if $0.kind != $1.kind { return $0.kind.rawValue < $1.kind.rawValue }
            return $0.displayName < $1.displayName
        }
    }

    func addCustom(_ node: RelayNode) throws {
        var newNode = node
        newNode.kind = .custom
        items.append(newNode)
        try persist()
    }

    func updateLatency(identifier: String, value: Int) throws {
        guard let index = items.firstIndex(where: { $0.identifier == identifier }) else { return }
        items[index].latencyMs = value
        items[index].isAvailable = value >= 0
        try persist()
    }

    func remove(identifier: String) throws {
        guard let target = items.first(where: { $0.identifier == identifier }), target.kind == .custom else { return }
        items.removeAll { $0.identifier == identifier }
        try persist()
    }

    private static let defaultNodes: [RelayNode] = [
        RelayNode(
            identifier: "seed-primary",
            host: "relay.fclce.example",
            port: 25565,
            kind: .seed,
            displayName: "社区主节点（示例）"
        )
    ]
}
