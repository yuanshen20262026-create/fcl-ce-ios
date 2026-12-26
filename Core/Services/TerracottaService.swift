import Foundation
import Combine
import Network

/// 陶瓦联机失败类型（前 6 类对齐安卓 `TerracottaState.Exception.Type` 文案；
/// v0.3.3.1 新增邀请码/中继失败 3 类，均为真实失败语义，不再有「未集成」主流程失败）。
enum TerracottaFailure: String, Equatable, CaseIterable {
    case pingHostFail
    case pingHostRst
    case guestEasyTierCrash
    case hostEasyTierCrash
    case pingServerRst
    case scaffoldingInvalidResponse
    case invalidCode
    case unsupportedOfficialCode
    case relayFailed

    /// 人话说明（前 6 条文案对齐安卓 `terracotta_status_exception_desc_*`）。
    var message: String {
        switch self {
        case .pingHostFail:
            return "加入房间失败：房间已关闭或网络不稳定"
        case .pingHostRst:
            return "与房间的连接已断开：房间已关闭或网络不稳定"
        case .guestEasyTierCrash:
            return "加入房间失败：EasyTier 崩溃，请向开发者反馈此问题"
        case .hostEasyTierCrash:
            return "创建房间失败：EasyTier 崩溃，请向开发者反馈此问题"
        case .pingServerRst:
            return "房间已关闭：你退出了游戏世界，房间自动关闭"
        case .scaffoldingInvalidResponse:
            return "协议无效：房主返回了无效响应，请向开发者反馈此问题"
        case .invalidCode:
            return "邀请码无效：请检查是否为 iOS 特供邀请码（FCLI1-…）或 主机:端口 格式"
        case .unsupportedOfficialCode:
            return "这是官方陶瓦邀请码，iOS 特供版无法接入（非官方 Terracotta 协议、官方陶瓦网络不互通），请房主改用 iOS 特供邀请码"
        case .relayFailed:
            return "创建房间失败：红石中继隧道未能建立，请检查节点网络或更换节点后重试"
        }
    }
}

/// 陶瓦联机状态（保留安卓 `TerracottaState` 的 8 个状态语义）。
/// v0.3.3.1 起为「iOS 特供兼容模式」：经纯 Swift 红石中继隧道真实开房/加入，仅 FCL-CE iOS 互通。
enum TerracottaState: Equatable {
    case waiting
    case hostScanning
    case hostStarting
    case hostOK(code: String)
    case guestStarting
    case guestConnecting
    case guestOK(address: String)
    case exception(TerracottaFailure)

    /// 状态标题（对齐安卓 `terracotta_status_*` 文案）。
    var title: String {
        switch self {
        case .waiting:
            return "等待操作"
        case .hostScanning:
            return "正在准备创建房间"
        case .hostStarting:
            return "正在创建房间"
        case .hostOK:
            return "房间已创建"
        case .guestStarting:
            return "正在准备加入房间"
        case .guestConnecting:
            return "正在加入房间"
        case .guestOK:
            return "已连到房间地址"
        case .exception:
            return "连接已断开"
        }
    }

    /// 是否处于异常态。
    var isException: Bool {
        if case .exception = self { return true }
        return false
    }

    /// 是否处于可被「返回/离开页面」复位的活动态。
    var isActive: Bool {
        switch self {
        case .hostScanning, .hostStarting, .hostOK, .guestStarting, .guestConnecting, .guestOK:
            return true
        case .waiting, .exception:
            return false
        }
    }
}

/// 陶瓦联机控制层（对齐安卓 `Terracotta` / `TerracottaState` / `MultiplayerDialog` 流程，N-09）。
///
/// v0.3.3.1「iOS 特供兼容模式」：不集成官方 Terracotta / EasyTier 内核（iOS 无 VPNService 且不打包第三方可执行文件），
/// 改为用纯 Swift 的红石中继隧道承载开房/加入：
/// - 房主：`checkLaunch` 校验 → 启动私有 `HongshiTunnelEngine` 建隧道 → `.hostOK(code:)`（iOS 特供邀请码）；
/// - 客人：`TerracottaRoomCode.decode` 校验 → `NWConnection` TCP 探测房间地址（4 秒超时）→ `.guestOK(address:)`；
/// - 仅支持 FCL-CE iOS 之间互通，非官方 Terracotta 协议，官方陶瓦网络不互通。
final class TerracottaService: ObservableObject {
    static let shared = TerracottaService()

    /// 元数据（如实标注；不编造官方内核版本号）。
    static let terracottaKernelStatus = "陶瓦兼容层：iOS 特供（红石中继承载，非官方 Terracotta 协议）"
    static let easyTierStatus = "EasyTier：未集成（官方陶瓦网络不互通）"

    /// 客人加入时 TCP 探测超时（秒）。
    static let guestProbeTimeoutSeconds: Double = 4.0

    @Published private(set) var state: TerracottaState = .waiting
    /// 房主公网地址（`.hostOK` 时展示，供好友输入连接）。
    @Published private(set) var hostAddress: String = ""
    /// 最近一次失败的详细人话说明（邀请码原因 / 协议诊断）。
    @Published private(set) var lastFailureDetail: String = ""
    /// 房主隧道日志（最近 200 行）。
    @Published private(set) var hostLogs: [String] = []

    private var hostEngine: HongshiTunnelEngine?
    private var hostToken = UUID()
    private var guestToken = UUID()
    private var pendingJoinAddress: String?

    private init() {}

    /// 状态机事件（纯函数输入，供自检与状态流转校验）。
    enum Event: Equatable {
        case requestHost
        case startHosting
        case hostReady(code: String)
        case joinAccepted
        case beginConnecting
        case guestConnected(address: String)
        case fail(TerracottaFailure)
        case backToWaiting
        case dismissException
    }

    // MARK: - 纯函数

    /// 状态流转（纯函数，全部确定性可复现）：
    /// - `requestHost` → `.hostScanning`；
    /// - `startHosting` → `.hostStarting`；
    /// - `hostReady(code)` → `.hostOK(code)`；
    /// - `joinAccepted` → `.guestStarting`；
    /// - `beginConnecting` → `.guestConnecting`；
    /// - `guestConnected(address)` → `.guestOK(address)`；
    /// - `fail(type)` → `.exception(type)`；
    /// - `backToWaiting` → `.waiting`；
    /// - `dismissException`：异常态 → `.waiting`，其余保持。
    static func reduce(_ current: TerracottaState, event: Event) -> TerracottaState {
        switch event {
        case .requestHost:
            return .hostScanning
        case .startHosting:
            return .hostStarting
        case .hostReady(let code):
            return .hostOK(code: code)
        case .joinAccepted:
            return .guestStarting
        case .beginConnecting:
            return .guestConnecting
        case .guestConnected(let address):
            return .guestOK(address: address)
        case .fail(let failure):
            return .exception(failure)
        case .backToWaiting:
            return .waiting
        case .dismissException:
            if case .exception = current { return .waiting }
            return current
        }
    }

    /// 邀请码错误 → 失败类型映射（纯函数）。
    static func failure(for error: TerracottaCodeError) -> TerracottaFailure {
        switch error {
        case .unsupportedOfficialCode:
            return .unsupportedOfficialCode
        case .empty, .invalidFormat, .checksumMismatch, .invalidAddress:
            return .invalidCode
        }
    }

    /// 用 `NWConnection` 对 `host:port` 做一次 TCP 可达探测（约 4 秒超时）。
    static func probeEndpoint(
        _ address: String,
        timeoutSeconds: Double = TerracottaService.guestProbeTimeoutSeconds,
        completion: @escaping (Bool) -> Void
    ) {
        guard let parts = TerracottaRoomCode.splitEndpoint(address),
              let port = NWEndpoint.Port(rawValue: UInt16(clamping: parts.port)) else {
            completion(false)
            return
        }
        let connection = NWConnection(host: NWEndpoint.Host(parts.host), port: port, using: .tcp)
        let gate = OneShotGate()
        let finish: (Bool) -> Void = { reachable in
            guard gate.claim() else { return }
            connection.cancel()
            completion(reachable)
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(true)
            case .failed, .cancelled:
                finish(false)
            default:
                break
            }
        }
        connection.start(queue: DispatchQueue.global(qos: .utility))
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds) {
            finish(false)
        }
    }

    // MARK: - 房主动作

    /// 请求开房 → 进入扫描局域网世界（兼容安卓状态流；UI 直接调用 `startHosting`）。
    func requestHost() {
        stopHostEngine()
        hostAddress = ""
        lastFailureDetail = ""
        transition(.hostScanning, log: "陶瓦：请求开房 → 准备扫描局域网世界")
    }

    /// 校验节点与端口后，经私有红石隧道引擎真实创建房间。
    func startHosting(node: RelayNode?, portText: String) {
        stopHostEngine()
        hostAddress = ""
        hostLogs.removeAll()
        let check = HongshiTunnelService.checkLaunch(node: node, portText: portText)
        switch check {
        case .invalid(let reason):
            lastFailureDetail = reason
            transition(.exception(.relayFailed), log: "陶瓦：创建房间失败（\(reason)）")
            return
        case .ready(let nodeAddress, let port):
            guard let parts = HongshiNodeService.splitHostPort(nodeAddress) else {
                lastFailureDetail = "节点地址不合法：\(nodeAddress)"
                transition(.exception(.relayFailed), log: "陶瓦：创建房间失败（节点地址不合法）")
                return
            }
            lastFailureDetail = ""
            transition(.hostStarting, log: "陶瓦：开始创建房间（经红石中继 \(parts.host) → 本机端口 \(port)）")
            let token = UUID()
            hostToken = token
            let configuration = HongshiTunnelEngine.Configuration(
                relayHost: parts.host,
                gamePort: port,
                controlPort: HongshiWireProtocol.defaultControlPort,
                dataPort: HongshiWireProtocol.defaultDataPort,
                gameHost: "127.0.0.1",
                firstByteTimeout: 10.0,
                logTunnelHandshake: true
            )
            let engine = HongshiTunnelEngine(configuration: configuration)
            engine.onEvent = { [weak self] event in
                DispatchQueue.main.async {
                    self?.handleHostEvent(event, token: token)
                }
            }
            hostEngine = engine
            engine.start()
        }
    }

    // MARK: - 客人动作

    /// 校验邀请码：通过 → `.guestStarting`（并保存目标地址）；失败 → 异常态。
    @discardableResult
    func requestJoin(code: String) -> Result<String, TerracottaCodeError> {
        let decoded = TerracottaRoomCode.decode(code)
        switch decoded {
        case .success(let address):
            pendingJoinAddress = address
            lastFailureDetail = ""
            transition(.guestStarting, log: "陶瓦：邀请码校验通过 → 准备加入 \(address)")
        case .failure(let error):
            pendingJoinAddress = nil
            lastFailureDetail = error.message
            transition(.exception(Self.failure(for: error)), log: "陶瓦：加入请求被拒（\(error.message)）")
        }
        return decoded
    }

    /// 开始加入：解码后进入 `.guestConnecting`，用 `NWConnection` 探测目标地址（4 秒超时）。
    func startJoining(code: String) {
        stopGuestProbe()
        switch TerracottaRoomCode.decode(code) {
        case .failure(let error):
            pendingJoinAddress = nil
            lastFailureDetail = error.message
            transition(.exception(Self.failure(for: error)), log: "陶瓦：加入失败（\(error.message)）")
        case .success(let address):
            pendingJoinAddress = address
            lastFailureDetail = ""
            transition(.guestConnecting, log: "陶瓦：开始加入房间 \(address)（TCP 探测 \(Int(Self.guestProbeTimeoutSeconds)) 秒超时）")
            beginGuestProbe(address: address)
        }
    }

    /// 一步加入（UI「加入房间」按钮）：校验邀请码 + 进入连接态 + 触发探测。
    func join(code: String) {
        stopGuestProbe()
        switch TerracottaRoomCode.decode(code) {
        case .failure(let error):
            pendingJoinAddress = nil
            lastFailureDetail = error.message
            transition(.exception(Self.failure(for: error)), log: "陶瓦：加入请求被拒（\(error.message)）")
        case .success(let address):
            pendingJoinAddress = address
            lastFailureDetail = ""
            transition(.guestStarting, log: "陶瓦：邀请码校验通过 → 准备加入 \(address)")
            transition(.guestConnecting, log: "陶瓦：开始加入房间 \(address)（TCP 探测 \(Int(Self.guestProbeTimeoutSeconds)) 秒超时）")
            beginGuestProbe(address: address)
        }
    }

    // MARK: - 返回 / 复位

    /// 返回等待：停止隧道引擎、取消在途探测、清空房间码/地址并回到 `.waiting`。
    func backToWaiting() {
        stopHostEngine()
        stopGuestProbe()
        hostAddress = ""
        pendingJoinAddress = nil
        lastFailureDetail = ""
        transition(.waiting, log: "陶瓦：返回等待")
    }

    /// 关闭异常提示并回到等待（异常态 → `.waiting`）。
    func dismissException() {
        stopHostEngine()
        stopGuestProbe()
        hostAddress = ""
        pendingJoinAddress = nil
        lastFailureDetail = ""
        apply(.dismissException, log: "陶瓦：关闭异常提示")
    }

    // MARK: - 内部

    private func handleHostEvent(_ event: HongshiTunnelEngine.Event, token: UUID) {
        guard token == hostToken else { return }
        switch event {
        case .running(let address):
            guard let code = TerracottaRoomCode.encode(endpoint: address) else {
                lastFailureDetail = "无法生成 iOS 特供邀请码：地址不合法（\(address)）"
                stopHostEngine()
                transition(.exception(.relayFailed), log: "陶瓦：创建房间失败（邀请码生成失败）")
                return
            }
            hostAddress = address
            transition(.hostOK(code: code), log: "陶瓦：房间已创建，公网地址 \(address)，邀请码 \(code)")
        case .log(let line):
            appendHostLog(line)
        case .failed(let reason):
            let human = HongshiDiagnostics.diagnoseFailure(log: reason)
            lastFailureDetail = human
            hostEngine?.onEvent = nil
            hostEngine = nil
            hostToken = UUID()
            transition(.exception(.relayFailed), log: "陶瓦：创建房间失败：\(human)")
        case .stopped:
            break
        }
    }

    private func beginGuestProbe(address: String) {
        let token = UUID()
        guestToken = token
        Self.probeEndpoint(address, timeoutSeconds: Self.guestProbeTimeoutSeconds) { [weak self] reachable in
            DispatchQueue.main.async {
                guard let self = self, self.guestToken == token else { return }
                if reachable {
                    self.lastFailureDetail = ""
                    self.transition(.guestOK(address: address), log: "陶瓦：已连到房间地址 \(address)（TCP 探测可达）")
                } else {
                    self.lastFailureDetail = "无法连接房间地址 \(address)：\(Int(Self.guestProbeTimeoutSeconds)) 秒内未建立 TCP 连接（房主可能已关闭房间或网络不通）"
                    self.transition(.exception(.pingHostFail), log: "陶瓦：加入失败（无法连接 \(address)）")
                }
            }
        }
    }

    private func stopHostEngine() {
        hostToken = UUID()
        if let engine = hostEngine {
            hostEngine = nil
            engine.onEvent = nil
            engine.stop()
        }
    }

    private func stopGuestProbe() {
        guestToken = UUID()
    }

    private func appendHostLog(_ line: String) {
        hostLogs.append(line)
        if hostLogs.count > HongshiTunnelService.maxLogLines {
            hostLogs.removeFirst(hostLogs.count - HongshiTunnelService.maxLogLines)
        }
    }

    private func apply(_ event: Event, log: String) {
        transition(Self.reduce(state, event: event), log: log)
    }

    private func transition(_ newState: TerracottaState, log: String) {
        let work = {
            self.state = newState
            MultiplayerLogService.shared.record("\(log)（当前状态：\(newState.title)）")
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }
}
