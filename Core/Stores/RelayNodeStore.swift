import Foundation
import Combine

/// 节点列表（官方 + 内置种子 + 自定义，N-03/N-04/N-08）。
/// v0.3.3 对齐安卓 `HongshiRelay`：
/// - 内置种子节点为真实中继 `hongshi.site:4396` / `cn.hongshi.site:4396`（替换 v0.3.2 的示例地址）；
/// - 官方接口节点（`.official`）由 `HongshiNodeService` 刷新后整体替换；
/// - 自定义节点（`.custom`）置顶；
/// - 同类别内按 TCP 延迟升序，不可达（`latencyMs < 0`）排后不丢弃。
final class RelayNodeStore: JSONStore<RelayNode> {
    /// 内置种子节点（官方接口不可达或返回空时的兜底；对齐安卓 `HongshiRelay.SEED_NODES`）。
    static let seedNodes: [RelayNode] = [
        RelayNode(
            identifier: "seed-primary",
            host: "hongshi.site",
            port: RelayNode.defaultPort,
            kind: .seed,
            displayName: "官方 (hongshi.site)"
        ),
        RelayNode(
            identifier: "seed-backup",
            host: "cn.hongshi.site",
            port: RelayNode.defaultPort,
            kind: .seed,
            displayName: "备用 (cn.hongshi.site)"
        )
    ]

    /// v0.3.2 及以前内置的示例地址（占位假地址，v0.3.3 迁移时移除）。
    static let legacyExampleHost = "relay.fclce.example"

    init() {
        super.init(location: Paths.relayNodesIndex)
        let migrated = Self.migrateLegacyNodes(items)
        if migrated != items {
            items = migrated
            try? persist()
        }
    }

    /// 迁移规则（纯函数）：
    /// 1. 移除旧示例节点（`relay.fclce.example`）；
    /// 2. 按 identifier 去重（保留先出现的条目）；
    /// 3. 若不存在任何种子节点（`.seed`），补齐内置种子节点；官方与自定义节点原样保留。
    static func migrateLegacyNodes(_ input: [RelayNode]) -> [RelayNode] {
        let withoutLegacy = input.filter { $0.host.lowercased() != legacyExampleHost }
        var seen = Set<String>()
        var result: [RelayNode] = []
        for node in withoutLegacy where seen.insert(node.identifier).inserted {
            result.append(node)
        }
        if !result.contains(where: { $0.kind == .seed }) {
            result.append(contentsOf: seedNodes)
        }
        return result
    }

    /// 展示顺序：自定义置顶 → 官方 → 种子；同组按延迟升序（不可达排后），再按显示名。
    func list() -> [RelayNode] {
        items.sorted { lhs, rhs in
            if lhs.kind.sortRank != rhs.kind.sortRank {
                return lhs.kind.sortRank < rhs.kind.sortRank
            }
            let l = lhs.latencyMs < 0 ? Int.max : lhs.latencyMs
            let r = rhs.latencyMs < 0 ? Int.max : rhs.latencyMs
            if l != r { return l < r }
            let ln = lhs.displayName.isEmpty ? lhs.endpoint : lhs.displayName
            let rn = rhs.displayName.isEmpty ? rhs.endpoint : rhs.displayName
            if ln != rn { return ln < rn }
            return lhs.identifier < rhs.identifier
        }
    }

    /// 按 identifier 取节点。
    func node(for identifier: String) -> RelayNode? {
        items.first { $0.identifier == identifier }
    }

    func addCustom(_ node: RelayNode) throws {
        var newNode = node
        newNode.kind = .custom
        items.append(newNode)
        try persist()
    }

    /// 整体替换官方节点（`.official`），保留种子与自定义节点。
    func replaceOfficial(_ nodes: [RelayNode]) throws {
        items.removeAll { $0.kind == .official }
        items.append(contentsOf: nodes.map { node in
            var copy = node
            copy.kind = .official
            return copy
        })
        try persist()
    }

    /// 整体替换种子节点（`.seed`），保留官方与自定义节点。
    func replaceSeeds(_ nodes: [RelayNode]) throws {
        items.removeAll { $0.kind == .seed }
        items.append(contentsOf: nodes.map { node in
            var copy = node
            copy.kind = .seed
            return copy
        })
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
}
