import Foundation

/// JNI / JVM 链路验证状态（M3 新增）。
/// 严格区分「代码链路已实现但未真机验证」与「真机已真实执行过 Java 字节码」，
/// 杜绝把「已实现」包装成「已跑通」。
enum JniChainStatus: Equatable {
    case notImplemented
    case codeReadyUnverified
    case failedOnDevice(String)
    case verifiedOnDevice

    /// 面向 UI 与日志的诚实展示文案。
    var displayText: String {
        switch self {
        case .notImplemented:
            return "未实现"
        case .codeReadyUnverified:
            return "代码链路已实现，须真机侧载 + 部署 JRE 后验证"
        case .failedOnDevice(let reason):
            return "真机链路失败：\(reason)"
        case .verifiedOnDevice:
            return "真机已执行 Java 字节码（JNI_VERSION_1_8）"
        }
    }
}

/// 运行时能力快照（原创）：用能力位描述当前底层能力的探测结论。
/// 供降级判定使用（L-01 / L-12 / D2）。所有位默认关闭，即"仅启动器模式"。
/// 这是值语义快照，任何时刻都反映一次探测的结论，不做跨线程共享。
///
/// M3 语义（重要）：
/// - `jit` / `graphics` 反映真实系统探测结果；
/// - `input` 表示"事件分发管线已就位"，绝不代表已注入游戏；
/// - `jvmIntegrated` 仅在真机真实执行过一次 Java 字节码且无异常返回后才置 true（本轮无真机，恒 false）；
/// - `jniChainStatus` 表达 JNI ABI 代码链路状态，不等同于游戏可玩；
/// - `isGameRuntimeReady()` 追加 `gameplaySubsystemsReady` 门控（恒 false），兜住「禁止静默成功」。
struct RuntimeCapability {
    /// JIT 是否可用（TrollStore 自动 / 外接电脑 JIT，来自真实 sysctl + mmap/mprotect 探测）。
    var jit: Bool = false
    /// 图形栈是否可用（M2 语义：MTLDevice 与内联 shader 渲染管线创建成功）。
    var graphics: Bool = false
    /// 输入桥接是否可用（M2 语义：事件分发管线已就位，尚未注入游戏）。
    var input: Bool = false
    /// 联机中继是否可用（局域网默认开启，中继需真机 spike）。
    var relay: Bool = false

    /// JVM 是否已集成并可执行 Java 字节码。
    /// 仅当真机 `JNI_CreateJavaVM == JNI_OK` 且 `GetVersion` 与最小字节码自检全部成功后置 true；
    /// 本轮无真机，恒为 false，禁止静默成功。
    var jvmIntegrated: Bool = false
    /// M4/M5 游戏玩法子系统（方块渲染 / 显示桥 / 输入注入 / .minecraft 资源闭包）是否就绪。
    /// 本轮恒 false，确保「JNI 链路已实现」绝不误报为「可玩」。
    var gameplaySubsystemsReady: Bool = false
    /// JNI / JVM 链路验证状态（M3 新增）。
    var jniChainStatus: JniChainStatus = .notImplemented

    /// JIT 探测结论摘要（证据）。
    var jitDetail: String? = nil
    /// 图形能力探测结论摘要（证据）。
    var graphicsDetail: String? = nil
    /// 输入事件管线结论摘要（证据）。
    var inputDetail: String? = nil
    /// JNI 链路探测 / 自检结论摘要（证据）。
    var jniDetail: String? = nil
    /// 本次探测时间。
    var probedAt: Date? = nil

    /// 仅启动器模式的能力快照：所有能力位与玩法就绪位均关闭，且 JVM 未集成。
    static let launcherOnly = RuntimeCapability()

    /// 是否只能以"仅启动器模式"运行。
    /// 判定：四位全关才视为纯启动器；任一能力位开启即视为部分底层能力可用。
    /// 注意：本方法为既有降级判定契约；是否「游戏可玩」一律看 `isGameRuntimeReady()`。
    func isLauncherOnly() -> Bool {
        return !jit && !graphics && !input && !relay
    }

    /// 游戏运行时是否真正就绪。
    /// 除 JVM 与三项底层能力外，还要求 `gameplaySubsystemsReady`（M4/M5 门控，恒 false），
    /// 因此恒返回 false，杜绝任何 UI 误报「已可玩」。
    func isGameRuntimeReady() -> Bool {
        return jvmIntegrated && jit && graphics && input && gameplaySubsystemsReady
    }

    /// 人类可读的能力摘要，用于 UI 与诊断日志（含真实探测证据）。
    func summary() -> String {
        var parts: [String] = [
            "JIT=\(jit)",
            "图形=\(graphics)",
            "输入=\(input)",
            "中继=\(relay)",
            "JVM已集成=\(jvmIntegrated)",
            "JNI链路=\(jniChainStatus.displayText)",
            "可玩子系统=\(gameplaySubsystemsReady)"
        ]
        if let jitDetail = jitDetail, !jitDetail.isEmpty {
            parts.append("JIT证据：\(jitDetail)")
        }
        if let graphicsDetail = graphicsDetail, !graphicsDetail.isEmpty {
            parts.append("图形证据：\(graphicsDetail)")
        }
        if let inputDetail = inputDetail, !inputDetail.isEmpty {
            parts.append("输入证据：\(inputDetail)")
        }
        if let jniDetail = jniDetail, !jniDetail.isEmpty {
            parts.append("JNI证据：\(jniDetail)")
        }
        return parts.joined(separator: "；")
    }
}
