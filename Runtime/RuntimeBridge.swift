import Foundation

/// 运行时状态；本壳停留在 notIntegrated，T03 接入开源运行时后扩展。
enum RuntimeStatus: String {
    case idle
    case starting
    case running
    case stopped
    case notIntegrated
}

/// 运行时桥接协议：Runtime 层向上暴露的稳定接口。
/// Features / Core 只依赖该协议，不触碰 Vendor。
protocol RuntimeBridging: AnyObject {
    func start(command: [String], environment: [String: String]) async -> Result<Void, FclError>
    func stop() async
    func status() -> RuntimeStatus
}

/// 占位实现：不启动任何 JVM，仅做状态记录（T03 替换）。
final class RuntimeBridge: RuntimeBridging {
    private(set) var currentStatus: RuntimeStatus = .notIntegrated

    func start(command: [String], environment: [String: String]) async -> Result<Void, FclError> {
        _ = environment
        Logging.note("运行时未集成，忽略启动请求（命令 \(command.count) 段）")
        return .failure(FclError.make("RUNTIME_NOT_INTEGRATED", "游戏运行时尚未集成（T03）"))
    }

    func stop() async {
        currentStatus = .notIntegrated
    }

    func status() -> RuntimeStatus { currentStatus }
}
