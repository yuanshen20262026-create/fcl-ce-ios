import Foundation

/// 联机节点类型（独立设计；v0.3.3 对齐安卓 HongshiRelay 的官方 / 种子 / 自定义来源）。
enum NodeKind: String, Codable, CaseIterable, Hashable {
    case official
    case seed
    case custom

    /// 列表排序优先级（数值越小越靠前：自定义置顶，其次官方，最后种子）。
    var sortRank: Int {
        switch self {
        case .custom: return 0
        case .official: return 1
        case .seed: return 2
        }
    }
}

/// 联机节点（N-03/N-04/N-07/N-08）。
/// v0.3.3：默认中继端口改为与安卓 `hongshic` 内核一致的 4396（`RelayNode.defaultPort`）。
struct RelayNode: Codable, Identifiable, Hashable {
    /// 中继默认端口（对齐安卓 `HongshiRelay.probeLatency` 默认端口 4396）。
    static let defaultPort: Int = 4396

    var identifier: String
    var host: String
    var port: Int
    var kind: NodeKind = .custom
    var latencyMs: Int = -1
    var isAvailable: Bool = false
    var displayName: String = ""

    var id: String { identifier }

    var endpoint: String { "\(host):\(port)" }
}
