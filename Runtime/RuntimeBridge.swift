import Foundation

/// 运行时状态机；M2 停留在 notIntegrated，JVM 集成属后续里程碑。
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
    case jvmNotIntegrated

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
        case .jvmNotIntegrated:
            return "JVM 尚未集成（M2 仅提供底层能力探测与事件分发，不启动游戏进程）"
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

/// M2 桥接实现：能力位来自真实探测，但启动许可恒为失败（禁止静默成功）。
final class RuntimeBridge: RuntimeBridging {
    private(set) var currentStatus: RuntimeStatus = .notIntegrated

    func start(command: [String], environment: [String: String]) async -> Result<Void, FclError> {
        _ = environment
        let snapshot = buildSnapshot()
        let reason = "\(RuntimeUnavailability.jvmNotIntegrated.reason)；能力快照：\(snapshot.summary())"
        Logging.structured("运行时未集成，拒绝启动", fields: [
            "commandSegments": "\(command.count)",
            "capability": snapshot.summary(),
            "gameRuntimeReady": "\(snapshot.isGameRuntimeReady())"
        ])
        currentStatus = .notIntegrated
        return .failure(FclError.make(
            "RUNTIME_NOT_INTEGRATED",
            reason,
            suggestion: "查阅 docs/DISTRIBUTION.md 了解侧载与 JIT 引导；打开「运行时自检」查看真实探测证据"
        ))
    }

    func stop() async {
        currentStatus = .notIntegrated
    }

    func status() -> RuntimeStatus {
        return currentStatus
    }

    func capability() -> RuntimeCapability {
        return buildSnapshot()
    }

    /// 聚合三路真实探测结果，生成能力快照。
    /// 注意：`jvmIntegrated` 恒为 false，故 `isGameRuntimeReady()` 恒为 false。
    private func buildSnapshot() -> RuntimeCapability {
        let graphicsProbe = MetalSurface.probeGraphicsCapability()
        let jitReport = JitManager.shared.probeDetailed()
        let inputSnapshot = InputBridge.shared.snapshot()
        return RuntimeCapability(
            jit: jitReport.capability.isUsable,
            graphics: graphicsProbe.pipelineAvailable,
            input: true,
            relay: false,
            jvmIntegrated: false,
            jitDetail: jitReport.conclusion,
            graphicsDetail: graphicsProbe.summary(),
            inputDetail: "\(inputSnapshot.summary())（仅事件分发管线，未注入游戏）",
            probedAt: Date()
        )
    }
}
