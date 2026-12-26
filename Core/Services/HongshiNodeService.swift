import Foundation
import Network

/// 节点来源（本地判定用）。
enum NodeSource: String, Equatable {
    /// 官方接口返回的节点列表。
    case official
    /// 官方接口不可用/为空，回退内置种子节点。
    case seedFallback
}

/// 一次节点刷新结果（纯数据结构，便于 UI 展示与断言）。
struct NodeFetchOutcome: Equatable {
    var source: NodeSource
    var nodes: [RelayNode]
    var message: String
}

/// 红石节点服务（对齐安卓 `HongshiRelay` + `HongshiKernel.NODE_LIST_URL`，N-03/N-04）。
///
/// 真实能力：
/// - `URLSession` 拉取官方节点列表（超时 5 秒），解析 `{"显示名": "地址"}` 映射；
/// - 解析失败 / 超时 / 返回空 → 回退内置种子节点（`hongshi.site`、`cn.hongshi.site`，显示名对齐安卓）；
/// - `NWConnection` TCP 探测延迟（默认端口 4396、超时 1.2 秒），按延迟升序排序，不可达排后不丢弃；
/// - 自定义节点置顶（由 `RelayNodeStore.list()` 的 `NodeKind.sortRank` 保证）。
enum HongshiNodeService {
    /// 官方节点列表接口（对齐安卓 `HongshiKernel.NODE_LIST_URL`）。
    static let nodeListURLString = "https://hongshi.site/api/server/list"
    /// 官方接口请求超时（秒，对齐安卓 `API_TIMEOUT_MS = 5000`）。
    static let apiTimeoutSeconds: Double = 5.0
    /// 节点 TCP 探测超时（秒，对齐安卓 `PROBE_TIMEOUT_MS = 1200`）。
    static let probeTimeoutSeconds: Double = 1.2
    /// 中继默认端口（对齐安卓探测端口 4396）。
    static let defaultPort: Int = RelayNode.defaultPort

    // MARK: - 纯函数

    /// 规范化节点输入（对齐安卓 `HongshiRelay.normalizeNode` 并补端口校验）：
    /// 去掉 `scheme://` 前缀与路径、去首尾空白；无端口补默认 4396；
    /// host 为空 / 端口非数字 / 端口不在 1...65535 时返回 nil。
    static func normalizeNode(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let schemeRange = text.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: [.regularExpression]) {
            text.removeSubrange(schemeRange)
        }
        if let slash = text.firstIndex(of: "/") {
            text = String(text[..<slash])
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        var host = text
        var port = defaultPort
        if let colon = text.lastIndex(of: ":") {
            let portPart = String(text[text.index(after: colon)...])
            if portPart.isEmpty {
                // 形如 "hongshi.site:"：丢弃尾部冒号，按默认端口处理。
                host = String(text[..<colon])
            } else if portPart.allSatisfy({ $0.isNumber }), let parsed = Int(portPart) {
                guard (1...65535).contains(parsed) else { return nil }
                host = String(text[..<colon])
                port = parsed
            } else {
                // 非数字端口视为非法输入。
                return nil
            }
        }
        host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return nil }
        // host 不允许残留空白/控制字符，也不支持裸 IPv6（冒号形式）。
        guard !host.contains(":"), !host.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
        return "\(host):\(port)"
    }

    /// 拆分规范化结果 `host:port`；非法返回 nil。
    static func splitHostPort(_ normalized: String) -> (host: String, port: Int)? {
        guard let colon = normalized.lastIndex(of: ":") else { return nil }
        let host = String(normalized[..<colon])
        guard !host.isEmpty,
              let port = Int(normalized[normalized.index(after: colon)...]),
              (1...65535).contains(port) else { return nil }
        return (host, port)
    }

    /// 解析官方接口响应 JSON（`{"显示名": "地址", ...}`，对齐安卓
    /// `JsonUtils.mapTypeOf(String.class, String.class)`）。
    /// 非 JSON 对象 / 非字符串值 / 空地址一律跳过；地址经 `normalizeNode` 规范化；
    /// 同地址去重（保留显示名字典序最小者）；解析失败返回空数组。
    static func parseOfficialNodes(_ data: Data) -> [RelayNode] {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let map = object as? [String: Any] else { return [] }
        var nodes: [RelayNode] = []
        var seenAddress = Set<String>()
        // JSON 对象无序：按显示名排序，保证解析结果确定。
        for key in map.keys.sorted() {
            guard let rawAddress = map[key] as? String,
                  let normalized = normalizeNode(rawAddress),
                  let parts = splitHostPort(normalized) else { continue }
            let addressKey = "\(parts.host.lowercased()):\(parts.port)"
            guard seenAddress.insert(addressKey).inserted else { continue }
            let name = key.trimmingCharacters(in: .whitespacesAndNewlines)
            nodes.append(RelayNode(
                identifier: "official-\(addressKey)",
                host: parts.host,
                port: parts.port,
                kind: .official,
                displayName: name.isEmpty ? parts.host : name
            ))
        }
        return nodes
    }

    /// 结果裁决（纯函数）：官方响应解析到非空节点 → `.official`；
    /// 无响应 / 空 / 非法 → 回退内置种子节点（`.seedFallback`，`nodes` 为种子节点）。
    static func resolveNodes(responseData: Data?) -> NodeFetchOutcome {
        if let data = responseData {
            let official = parseOfficialNodes(data)
            if !official.isEmpty {
                return NodeFetchOutcome(
                    source: .official,
                    nodes: official,
                    message: "官方节点 \(official.count) 个"
                )
            }
        }
        return NodeFetchOutcome(
            source: .seedFallback,
            nodes: RelayNodeStore.seedNodes,
            message: "官方节点接口不可用，已回退内置种子节点"
        )
    }

    /// 按延迟升序排序（不可达 `latencyMs < 0` 排后，不丢弃；同延迟保持原顺序）。
    static func sortByLatency(_ nodes: [RelayNode]) -> [RelayNode] {
        nodes.enumerated().sorted { lhs, rhs in
            let l = lhs.element.latencyMs < 0 ? Int.max : lhs.element.latencyMs
            let r = rhs.element.latencyMs < 0 ? Int.max : rhs.element.latencyMs
            if l != r { return l < r }
            return lhs.offset < rhs.offset
        }.map { $0.element }
    }

    // MARK: - 网络

    /// 用 `NWConnection` 做 TCP 连接探测；返回毫秒延迟，不可达返回 -1。
    static func probeLatency(
        host: String,
        port: Int = defaultPort,
        timeoutSeconds: Double = probeTimeoutSeconds
    ) async -> Int {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return -1 }
        let start = Date()
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let gate = OneShotGate()
        let connected: Bool = await withCheckedContinuation { continuation in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if gate.claim() { continuation.resume(returning: true) }
                case .failed, .cancelled, .waiting:
                    if gate.claim() { continuation.resume(returning: false) }
                default:
                    break
                }
            }
            connection.start(queue: DispatchQueue.global(qos: .utility))
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds) {
                if gate.claim() { continuation.resume(returning: false) }
            }
        }
        connection.cancel()
        guard connected else { return -1 }
        return max(0, Int(Date().timeIntervalSince(start) * 1000))
    }

    /// 并发探测一组节点的延迟并写回 `latencyMs` / `isAvailable`（保持原顺序）。
    static func probeLatencies(_ nodes: [RelayNode]) async -> [RelayNode] {
        guard !nodes.isEmpty else { return [] }
        let measured: [Int: Int] = await withTaskGroup(of: (Int, Int).self) { group in
            for (index, node) in nodes.enumerated() {
                group.addTask {
                    let latency = await probeLatency(host: node.host, port: node.port)
                    return (index, latency)
                }
            }
            var values: [Int: Int] = [:]
            for await pair in group {
                values[pair.0] = pair.1
            }
            return values
        }
        return nodes.enumerated().map { index, node in
            var copy = node
            let latency = measured[index] ?? -1
            copy.latencyMs = latency
            copy.isAvailable = latency >= 0
            return copy
        }
    }

    /// 拉取官方节点（`URLSession`，5 秒超时）：成功则并发测速 + 延迟升序排序；
    /// 失败 / 空 / 不可解析 → 回退内置种子节点（不抛错，返回明确文案）。
    static func fetchOfficialNodes(session: URLSession = .shared) async -> NodeFetchOutcome {
        var request = URLRequest(url: URL(string: nodeListURLString)!)
        request.httpMethod = "GET"
        request.timeoutInterval = apiTimeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let fallback = resolveNodes(responseData: nil)
                MultiplayerLogService.shared.record("节点刷新回退内置种子（官方接口状态码异常）")
                return NodeFetchOutcome(
                    source: .seedFallback,
                    nodes: fallback.nodes,
                    message: "官方节点接口返回异常状态码，已回退内置种子节点"
                )
            }
            let resolved = resolveNodes(responseData: data)
            guard resolved.source == .official else {
                MultiplayerLogService.shared.record("节点刷新回退内置种子（官方接口返回空或无法解析）")
                return NodeFetchOutcome(
                    source: .seedFallback,
                    nodes: resolved.nodes,
                    message: "官方节点接口返回空或无法解析，已回退内置种子节点"
                )
            }
            let probed = await probeLatencies(resolved.nodes)
            let sorted = sortByLatency(probed)
            MultiplayerLogService.shared.record("节点刷新成功：官方 \(sorted.count) 个（延迟升序，不可达排后）")
            return NodeFetchOutcome(
                source: .official,
                nodes: sorted,
                message: "已刷新官方节点：\(sorted.count) 个（按延迟升序，不可达排后）"
            )
        } catch {
            let fallback = resolveNodes(responseData: nil)
            MultiplayerLogService.shared.record("节点刷新失败（\(error.localizedDescription)），回退内置种子")
            return NodeFetchOutcome(
                source: .seedFallback,
                nodes: fallback.nodes,
                message: "官方节点接口不可用（\(error.localizedDescription)），已回退内置种子节点"
            )
        }
    }
}
