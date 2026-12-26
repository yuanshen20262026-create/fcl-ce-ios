import Foundation
import Network

/// 联机：节点 TCP 测速排序、局域网开房、隧道状态提示、人话诊断（N-01~N-09）。
/// 红石中继隧道由纯 Swift 主机侧协议实现（见 `HongshiTunnelEngine`），实际启停入口在红石联机页。
final class MultiplayerService {
    static let shared = MultiplayerService()

    /// 节点探测结果。
    struct ProbeResult {
        var nodeIdentifier: String
        var latencyMs: Int
        var isAvailable: Bool
    }

    /// 用 Network.framework 做 TCP 连接探测（原创探测流程，N-04）。
    func probe(node: RelayNode, timeoutSeconds: Double = 2.0) async -> ProbeResult {
        let start = Date()
        let endpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host(node.host),
            port: NWEndpoint.Port(integerLiteral: UInt16(clamping: node.port))
        )
        let connection = NWConnection(to: endpoint, using: .tcp)
        let result: Bool = await withCheckedContinuation { continuation in
            var resumed = false
            connection.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    continuation.resume(returning: true)
                case .failed, .cancelled:
                    resumed = true
                    continuation.resume(returning: false)
                default:
                    break
                }
            }
            connection.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSeconds) {
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: false)
            }
        }
        if result { connection.cancel() }
        let elapsed = Date().timeIntervalSince(start)
        let latency = result ? Int(elapsed * 1000) : -1
        return ProbeResult(nodeIdentifier: node.identifier, latencyMs: latency, isAvailable: result)
    }

    /// 按延迟排序节点（N-04）。
    func sortedNodes(_ nodes: [RelayNode]) -> [RelayNode] {
        nodes.sorted { lhs, rhs in
            let l = lhs.latencyMs < 0 ? Int.max : lhs.latencyMs
            let r = rhs.latencyMs < 0 ? Int.max : rhs.latencyMs
            return l < r
        }
    }

    /// 局域网开房（N-02）：生成会话，实际网络栈依赖运行时。
    func hostLAN(accountIdentifier: String?) -> MultiplayerSession {
        MultiplayerSession(
            identifier: UUID().uuidString,
            mode: .lan,
            serverAddress: "",
            accountIdentifier: accountIdentifier,
            state: .idle,
            note: "局域网房间配置已就绪；实际开房依赖运行时网络栈"
        )
    }

    /// 加入地址（N-02/N-08）。
    func join(address: String, accountIdentifier: String?) -> Result<MultiplayerSession, FclError> {
        guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(FclError.make("ADDRESS_EMPTY", "服务器地址不能为空"))
        }
        return .success(MultiplayerSession(
            identifier: UUID().uuidString,
            mode: .relay,
            serverAddress: address,
            accountIdentifier: accountIdentifier,
            state: .idle,
            note: "加入请求已记录；实际连接依赖运行时"
        ))
    }

    /// 隧道状态提示（N-05/N-07）：红石隧道已由纯 Swift 主机侧协议实现，实际启停见红石联机页。
    func tunnelStatus() -> String {
        "红石中继隧道由纯 Swift 实现（节点主机 8080 控制 / 8000 数据 → 本机游戏端口），请在「红石联机」页启停；公网节点现场连通与真实游戏加入待真机验证。"
    }

    /// 失败人话化诊断（N-06）。
    func diagnose(logLine: String) -> String {
        let lower = logLine.lowercased()
        if lower.contains("timeout") || lower.contains("timed out") {
            return "连接超时：请确认节点在线，或切换到延迟更低的节点。"
        }
        if lower.contains("refused") {
            return "连接被拒绝：服务器可能未开启或端口错误。"
        }
        if lower.contains("auth") || lower.contains("token") {
            return "认证失败：请检查账户令牌是否有效。"
        }
        return "未识别的联机错误，请导出日志反馈。"
    }
}
