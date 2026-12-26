import Foundation
import Combine

/// 红石隧道状态（对齐安卓 `HongshiKernel.start/stop` 的状态语义，诚实降级）。
enum HongshiTunnelState: Equatable {
    case idle
    case starting
    case running(address: String)
    case failed(reason: String)
    case unsupported(reason: String)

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
        case .unsupported(let reason):
            return reason
        }
    }

    /// 是否处于可停止的活动态（用于按钮文案切换）。
    var isActive: Bool {
        switch self {
        case .starting, .running:
            return true
        case .idle, .failed, .unsupported:
            return false
        }
    }

    /// 是否处于失败/未集成态（用于状态着色）。
    var isBlocking: Bool {
        switch self {
        case .failed, .unsupported:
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
/// 诚实边界：iOS 版按约束不打包第三方可执行文件（`hongshic` 内核），也没有 Android `VPNService` 类机制，
/// 因此校验通过后只能进入 `unsupported` 明确失败态——**绝不伪造**「连接成功 / 运行中 / 公网地址」。
/// 已真实实现：启动前校验、启动参数口径（`-t <node> -p <port> --game-host 127.0.0.1`）、状态展示与复位。
final class HongshiTunnelService: ObservableObject {
    static let shared = HongshiTunnelService()

    /// 诚实降级原因（固定文案，UI 与断言共用）。
    static let unsupportedReason =
        "iOS 版未集成红石隧道内核：按不打包第三方可执行文件的约束，当前仅支持节点选择、端口探测、公网地址解析与失败诊断"

    @Published private(set) var state: HongshiTunnelState = .idle
    /// 最近一次启动参数（对齐安卓 `hongshic -t <node> -p <port> --game-host 127.0.0.1`，作为将来内核接入的固定口径）。
    @Published private(set) var lastArguments: [String] = []

    private init() {}

    /// 启动参数（纯函数，对齐安卓 `HongshiKernel.start` 的 ProcessBuilder 参数）。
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

    /// 一次「启动」的判定结果（纯函数）：
    /// 校验不通过 → `.failed`（附明确原因，不给启动参数）；
    /// 校验通过 → `.unsupported`（附固定降级原因 + 对齐安卓的启动参数）。
    static func startOutcome(node: RelayNode?, portText: String) -> (state: HongshiTunnelState, arguments: [String]) {
        switch checkLaunch(node: node, portText: portText) {
        case .invalid(let reason):
            return (.failed(reason: reason), [])
        case .ready(let address, let port):
            return (.unsupported(reason: unsupportedReason), launchArguments(node: address, port: port))
        }
    }

    /// 触发启动：校验失败 → `.failed`；校验通过 → `.unsupported`（不伪造运行态）。
    @discardableResult
    func start(node: RelayNode?, portText: String) -> HongshiTunnelState {
        let outcome = Self.startOutcome(node: node, portText: portText)
        lastArguments = outcome.arguments
        state = outcome.state
        MultiplayerLogService.shared.record("红石隧道启动：\(outcome.state.summary)")
        return state
    }

    /// 停止并复位（错误态与未集成态均复位为空闲）。
    func stop() {
        state = .idle
        lastArguments = []
        MultiplayerLogService.shared.record("红石隧道已停止（复位为空闲）")
    }
}
