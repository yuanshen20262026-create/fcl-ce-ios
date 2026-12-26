import Foundation
import Combine

/// 陶瓦联机失败类型（对齐安卓 `TerracottaState.Exception.Type` 6 类 + iOS 未集成内核 1 类）。
enum TerracottaFailure: String, Equatable, CaseIterable {
    case pingHostFail
    case pingHostRst
    case guestEasyTierCrash
    case hostEasyTierCrash
    case pingServerRst
    case scaffoldingInvalidResponse
    case unavailable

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
        case .unavailable:
            return "iOS 版未集成陶瓦联机内核（不随包分发 Terracotta / EasyTier 可执行文件）：当前仅支持用户须知、邀请码格式检查与状态流转，无法真正开房或加入房间"
        }
    }
}

/// 陶瓦联机状态（对齐安卓 `TerracottaState` 的 8 个状态）。
/// 注意：`hostOK` / `guestOK` 仅为将来接入内核预留的模型；当前状态下不会进入（不伪造房间/邀请码/地址）。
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
            return "正在扫描局域网世界"
        case .hostStarting:
            return "正在创建房间"
        case .hostOK:
            return "房间已创建"
        case .guestStarting:
            return "正在加入房间"
        case .guestConnecting:
            return "正在加入房间"
        case .guestOK:
            return "已加入房间"
        case .exception:
            return "连接已断开"
        }
    }

    /// 是否处于异常态。
    var isException: Bool {
        if case .exception = self { return true }
        return false
    }
}

/// 邀请码格式检查结果（仅基本格式，不识别协议类型）。
enum TerracottaRoomCodeCheck: Equatable {
    case empty
    case invalid
    case formatOk

    /// 输入框下方的提示文案（空：灰 / 非法：红 / 通过：绿）。
    var hint: String {
        switch self {
        case .empty:
            return ""
        case .invalid:
            return "邀请码格式不合法（不能含空白或控制字符，长度不超过 \(TerracottaService.maxRoomCodeLength)）"
        case .formatOk:
            return "格式检查通过（仅基本格式校验，真实协议校验需陶瓦内核）"
        }
    }
}

/// 陶瓦联机控制层（对齐安卓 `Terracotta` / `TerracottaState` / `MultiplayerDialog` 流程，N-09）。
///
/// 诚实边界：iOS 无 Android `VPNService`，且按约束不打包 Terracotta / EasyTier 可执行文件，
/// 因此开房 / 加入在格式校验通过后只能进入 `exception(.unavailable)`；
/// 不声称能识别安卓的 legacy / PCL2CE / scaffolding 邀请码类型（仅基本格式检查）。
final class TerracottaService: ObservableObject {
    static let shared = TerracottaService()

    /// 元数据（无内核，不编造版本号）。
    static let terracottaKernelStatus = "Terracotta 内核：未集成（不随包分发）"
    static let easyTierStatus = "EasyTier：未集成"

    /// 邀请码长度上限（基本格式检查）。
    static let maxRoomCodeLength = 256

    @Published private(set) var state: TerracottaState = .waiting

    private init() {}

    /// 状态机事件（纯函数输入）。
    enum Event: Equatable {
        case requestHost
        case startHosting
        case requestJoin(String)
        case startJoining(String)
        case backToWaiting
        case dismissException
    }

    // MARK: - 纯函数

    /// 去除首尾空白（对齐安卓输入框取值前的清洗）。
    static func sanitizeRoomCode(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 基本格式校验（不声称能识别 legacy / PCL2CE / scaffolding 类型）：
    /// 去首尾空白后为空 → `.empty`；长度超 256 或含任何空白/控制字符 → `.invalid`；否则 `.formatOk`。
    static func validateRoomCodeFormat(_ raw: String) -> TerracottaRoomCodeCheck {
        let code = sanitizeRoomCode(raw)
        if code.isEmpty { return .empty }
        if code.count > maxRoomCodeLength { return .invalid }
        let hasIllegal = code.unicodeScalars.contains { scalar in
            scalar.properties.isWhitespace || CharacterSet.controlCharacters.contains(scalar)
        }
        return hasIllegal ? .invalid : .formatOk
    }

    /// 状态流转（纯函数，全部确定性可复现）：
    /// - `requestHost` → `.hostScanning`；
    /// - `startHosting` → `.exception(.unavailable)`（内核未集成，绝不进入 `.hostOK`）；
    /// - `requestJoin(code)`：格式通过 → `.guestStarting`，否则保持原状态；
    /// - `startJoining(code)`：格式通过 → `.exception(.unavailable)`（绝不进入 `.guestOK`）；
    /// - `backToWaiting` → `.waiting`；
    /// - `dismissException`：异常态 → `.waiting`，其余保持。
    static func reduce(_ current: TerracottaState, event: Event) -> TerracottaState {
        switch event {
        case .requestHost:
            return .hostScanning
        case .startHosting:
            return .exception(.unavailable)
        case .requestJoin(let code):
            return validateRoomCodeFormat(code) == .formatOk ? .guestStarting : current
        case .startJoining(let code):
            return validateRoomCodeFormat(code) == .formatOk ? .exception(.unavailable) : current
        case .backToWaiting:
            return .waiting
        case .dismissException:
            if case .exception = current { return .waiting }
            return current
        }
    }

    // MARK: - 动作（全部由 UI 触发，并记录操作日志）

    /// 请求开房 → 进入扫描局域网世界。
    func requestHost() {
        apply(.requestHost, log: "陶瓦：请求开房 → 扫描局域网世界")
    }

    /// 开始创建房间（内核未集成 → 明确失败态）。
    func startHosting() {
        apply(.startHosting, log: "陶瓦：开始创建房间 → 内核未集成")
    }

    /// 请求加入房间：仅做格式检查，通过后进入准备加入。
    @discardableResult
    func requestJoin(code: String) -> TerracottaRoomCodeCheck {
        let check = Self.validateRoomCodeFormat(code)
        switch check {
        case .formatOk:
            apply(.requestJoin(code), log: "陶瓦：请求加入房间（格式检查通过）→ 准备加入")
        case .empty:
            MultiplayerLogService.shared.record("陶瓦：加入请求被拒（邀请码为空）")
        case .invalid:
            MultiplayerLogService.shared.record("陶瓦：加入请求被拒（邀请码格式不合法）")
        }
        return check
    }

    /// 开始加入房间（内核未集成 → 明确失败态）。
    func startJoining(code: String) {
        if Self.validateRoomCodeFormat(code) == .formatOk {
            apply(.startJoining(code), log: "陶瓦：开始加入房间 → 内核未集成")
        } else {
            MultiplayerLogService.shared.record("陶瓦：加入被中止（邀请码格式不合法）")
        }
    }

    /// 返回等待（hostScanning / hostStarting / guestStarting / guestConnecting / hostOK / guestOK 均复位）。
    func backToWaiting() {
        apply(.backToWaiting, log: "陶瓦：返回等待")
    }

    /// 关闭异常提示并回到等待。
    func dismissException() {
        apply(.dismissException, log: "陶瓦：关闭异常提示")
    }

    private func apply(_ event: Event, log: String) {
        state = Self.reduce(state, event: event)
        MultiplayerLogService.shared.record("\(log)（当前状态：\(state.title)）")
    }
}
