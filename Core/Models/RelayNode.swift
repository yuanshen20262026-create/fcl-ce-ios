import Foundation

/// 联机节点类型（独立设计）。
enum NodeKind: String, Codable, CaseIterable, Hashable {
    case official
    case seed
    case custom
}

/// 联机节点（N-03/N-04/N-07）。
struct RelayNode: Codable, Identifiable, Hashable {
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
