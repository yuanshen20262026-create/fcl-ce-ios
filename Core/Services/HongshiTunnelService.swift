import Foundation
import Combine

/// 红石隧道状态（对齐安卓 `HongshiKernel.start/stop` 的状态语义，v0.3.3.1 起由纯 Swift 主机侧协议真实驱动）。
enum HongshiTunnelState: Equatable {
    case idle
    case starting
    case running(address: String)
    case failed(reason: String)

    /// 状态行展示文案。
    var summary: String {
        switch self {
        case .idle:
            return "未启动"
        case .starting:
            return "正在启动…"
        case .running(let address):
            return "运行中，公网地址：\(address)"
        case .failed(let reason):
            return "启动失败：\(reason)"
        }
    }

    /// 是否处于可停止的活动态（用于按钮文案切换）。
    var isActive: Bool {
        switch self {
        case .starting, .running:
            return true
        case .idle, .failed:
            return false
        }
    }

    /// 是否处于失败态（用于状态着色）。
    var isBlocking: Bool {
        switch self {
        case .failed:
            return true
        case .idle, .starting, .running:
            return false
        }
    }
}

/// 启动前校验结果（纯函数，可单测）。
enum HongshiLaunchCheck: Equatable {
    case ready(node: String, port: Int)
    case invalid(reason: String)
}

/// 红石隧道控制层（对齐安卓 `HongshiKernel` 的接口与校验，N-05/N-07）。
///
/// v0.3.3.1：iOS 版不打包第三方可执行文件（`hongshic`），改为**纯 Swift 实现红石中继主机侧协议**
/// （`HongshiTunnelEngine`）：连接 `节点主机:8080` 建立控制隧道，经 `节点主机:8000` 数据端口转发到本机
/// `127.0.0.1:<游戏端口>`，运行中公网地址直接来自 `create_tunnel` 响应（`<节点主机>:<port>`）。
/// 已真实实现：启动前校验、真实协议握手/数据转发、状态流转、隧道日志（最近 200 行）与失败人话诊断。
final class HongshiTunnelService: ObservableObject {
    static let shared = HongshiTunnelService()

    /// 日志最多保留行数。
    static let maxLogLines = 200

    @Published private(set) var state: HongshiTunnelState = .idle
    /// 最近一次启动参数（对齐安卓 `hongshic -t <node> -p <port> --game-host 127.0.0.1` 的兼容口径）。
    @Published private(set) var lastArguments: [String] = []
    /// 最近隧道日志（真实协议事件 / 错误 / 状态变化，最多保留 200 行）。
    @Published private(set) var logs: [String] = []

    private var engine: HongshiTunnelEngine?
    private var activeToken = UUID()

    private init() {}

    /// 启动参数（纯函数，对齐安卓 `HongshiKernel.start` 的 ProcessBuilder 参数兼容口径）。
    static func launchArguments(node: String, port: Int) -> [String] {
        ["-t", node, "-p", "\(port)", "--game-host", "127.0.0.1"]
    }

    /// 启动前校验（纯函数）：必须已选节点、节点地址合法、端口为 1...65535 的整数。
    static func checkLaunch(node: RelayNode?, portText: String) -> HongshiLaunchCheck {
        guard let node = node else {
            return .invalid(reason: "未选择中继节点，请先在节点列表中选择或刷新节点")
        }
        guard let normalized = HongshiNodeService.normalizeNode("\(node.host):\(node.port)"),
              let parts = HongshiNodeService.splitHostPort(normalized) else {
            return .invalid(reason: "节点地址不合法：\(node.host):\(node.port)")
        }
        let trimmed = portText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let port = Int(trimmed) else {
            return .invalid(reason: "游戏端口必须是 1~65535 的整数（请先检测端口或手动输入）")
        }
        guard (1...65535).contains(port) else {
            return .invalid(reason: "游戏端口超出范围：需为 1~65535 的整数")
        }
        return .ready(node: "\(parts.host):\(parts.port)", port: port)
    }

    /// 触发启动：校验失败 → `.failed`；校验通过 → `.starting` 并启动真实隧道引擎。
    @discardableResult
    func start(node: RelayNode?, portText: String) -> HongshiTunnelState {
        stopEngine(clearLogs: false)
        switch Self.checkLaunch(node: node, portText: portText) {
        case .invalid(let reason):
            lastArguments = []
            state = .failed(reason: reason)
            appendLog("启动前校验失败：\(reason)")
            MultiplayerLogService.shared.record("红石隧道启动失败：\(reason)")
            return state
        case .ready(let nodeAddress, let port):
            guard let parts = HongshiNodeService.splitHostPort(nodeAddress) else {
                state = .failed(reason: "节点地址不合法：\(nodeAddress)")
                return state
            }
            lastArguments = Self.launchArguments(node: nodeAddress, port: port)
            state = .starting
            appendLog("正在启动红石隧道：\(parts.host):\(HongshiWireProtocol.defaultControlPort) 控制 / \(parts.host):\(HongshiWireProtocol.defaultDataPort) 数据 → 本机 127.0.0.1:\(port)")
            MultiplayerLogService.shared.record("红石隧道启动：节点 \(nodeAddress)，游戏端口 \(port)")

            let token = UUID()
            activeToken = token
            let configuration = HongshiTunnelEngine.Configuration(
                relayHost: parts.host,
                gamePort: port,
                controlPort: HongshiWireProtocol.defaultControlPort,
                dataPort: HongshiWireProtocol.defaultDataPort,
                gameHost: "127.0.0.1",
                firstByteTimeout: 10.0,
                logTunnelHandshake: true
            )
            let newEngine = HongshiTunnelEngine(configuration: configuration)
            newEngine.onEvent = { [weak self] event in
                DispatchQueue.main.async {
                    self?.handle(event, token: token)
                }
            }
            engine = newEngine
            newEngine.start()
            return state
        }
    }

    /// 停止并复位为空闲（同时清理所有隧道会话与连接）。
    func stop() {
        stopEngine(clearLogs: false)
        state = .idle
        lastArguments = []
        appendLog("红石隧道已停止（复位为空闲）")
        MultiplayerLogService.shared.record("红石隧道已停止（复位为空闲）")
    }

    // MARK: - 内部

    private func stopEngine(clearLogs: Bool) {
        activeToken = UUID()
        if let engine = engine {
            self.engine = nil
            engine.onEvent = nil
            engine.stop()
        }
        if clearLogs {
            logs.removeAll()
        }
    }

    private func handle(_ event: HongshiTunnelEngine.Event, token: UUID) {
        guard token == activeToken else { return }
        switch event {
        case .running(let address):
            state = .running(address: address)
            appendLog("隧道运行中：公网地址 \(address)")
            MultiplayerLogService.shared.record("红石隧道运行中：公网地址 \(address)")
        case .log(let line):
            appendLog(line)
        case .failed(let reason):
            let human = HongshiDiagnostics.diagnoseFailure(log: reason)
            state = .failed(reason: human)
            appendLog("隧道失败：\(reason)")
            appendLog("诊断：\(human)")
            MultiplayerLogService.shared.record("红石隧道失败：\(human)")
            // 引擎已自行清理；此处释放引用并失效旧 token，避免过期回调。
            engine?.onEvent = nil
            engine = nil
            activeToken = UUID()
        case .stopped:
            if case .running = state {
                state = .idle
                lastArguments = []
            }
        }
    }

    private func appendLog(_ line: String) {
        logs.append(line)
        if logs.count > Self.maxLogLines {
            logs.removeFirst(logs.count - Self.maxLogLines)
        }
    }
}
