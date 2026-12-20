import Foundation

/// 运行时状态机；本壳停留在 notIntegrated，真机 spike 后扩展。
enum RuntimeStatus: String {
    case idle
    case starting
    case running
    case stopped
    case notIntegrated
}

/// 运行时不可用原因（Runtime 层错误模型，原创）。
/// 用于向 UI 表达"为何只能以仅启动器模式运行"，禁止静默成功。
enum RuntimeUnavailability: String {
    case notIntegrated
    case jitUnavailable
    case graphicsUnsupported
    case inputBridgePending

    /// 面向用户的可读原因。
    var reason: String {
        switch self {
        case .notIntegrated:
            return "游戏运行时尚未集成（需真机 spike）"
        case .jitUnavailable:
            return "JIT 不可用，需 TrollStore 或外接电脑 JIT"
        case .graphicsUnsupported:
            return "图形栈不可用，需渲染后端 spike"
        case .inputBridgePending:
            return "输入桥接尚未接入"
        }
    }
}

/// 运行时桥接协议：Runtime 层向上暴露的稳定接口。
/// Features / Core 只依赖该协议，不触碰 Vendor。
protocol RuntimeBridging: AnyObject {
    func start(command: [String], environment: [String: String]) async -> Result<Void, FclError>
    func stop() async
    func status() -> RuntimeStatus
    func capability() -> RuntimeCapability
}

/// 占位实现：不启动任何 JVM，仅做状态记录与能力快照（真机 spike 后替换）。
final class RuntimeBridge: RuntimeBridging {
    private(set) var currentStatus: RuntimeStatus = .notIntegrated

    /// 当前能力快照：恒为仅启动器模式。
    private let snapshot = RuntimeCapability.launcherOnly

    func start(command: [String], environment: [String: String]) async -> Result<Void, FclError> {
        _ = environment
        Logging.note("运行时未集成，忽略启动请求（命令 \(command.count) 段）")
        return .failure(FclError.make(
            "RUNTIME_NOT_INTEGRATED",
            RuntimeUnavailability.notIntegrated.reason,
            suggestion: "查阅 docs/DISTRIBUTION.md 了解侧载与 JIT 引导"
        ))
    }

    func stop() async {
        currentStatus = .notIntegrated
    }

    func status() -> RuntimeStatus {
        return currentStatus
    }

    func capability() -> RuntimeCapability {
        return snapshot
    }
}
