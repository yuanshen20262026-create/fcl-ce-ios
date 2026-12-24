import Foundation

/// 运行时能力快照（原创）：用四个能力位描述当前底层能力的探测结论。
/// 供降级判定使用（L-01 / L-12 / D2）。所有位默认关闭，即"仅启动器模式"。
/// 这是值语义快照，任何时刻都反映一次探测的结论，不做跨线程共享。
///
/// M2 语义（重要）：
/// - `jit` / `graphics` 反映真实系统探测结果；
/// - `input` 表示"事件分发管线已就位"，绝不代表已注入游戏；
/// - `jvmIntegrated` 恒为 false（M2 未集成 JVM），由 `isGameRuntimeReady()` 兜住「禁止静默成功」。
struct RuntimeCapability {
    /// JIT 是否可用（TrollStore 自动 / 外接电脑 JIT，来自真实 sysctl + mmap/mprotect 探测）。
    var jit: Bool = false
    /// 图形栈是否可用（M2 语义：MTLDevice 与内联 shader 渲染管线创建成功）。
    var graphics: Bool = false
    /// 输入桥接是否可用（M2 语义：事件分发管线已就位，尚未注入游戏）。
    var input: Bool = false
    /// 联机中继是否可用（局域网默认开启，中继需真机 spike）。
    var relay: Bool = false

    /// JVM 是否已集成并可执行 Java 字节码。M2 恒为 false，禁止静默成功。
    var jvmIntegrated: Bool = false

    /// JIT 探测结论摘要（证据）。
    var jitDetail: String? = nil
    /// 图形能力探测结论摘要（证据）。
    var graphicsDetail: String? = nil
    /// 输入事件管线结论摘要（证据）。
    var inputDetail: String? = nil
    /// 本次探测时间。
    var probedAt: Date? = nil

    /// 仅启动器模式的能力快照：四位全关，且 JVM 未集成。
    static let launcherOnly = RuntimeCapability()

    /// 是否只能以"仅启动器模式"运行。
    /// 判定：四位全关才视为纯启动器；任一能力位开启即视为部分底层能力可用。
    /// 注意：本方法为既有降级判定契约；是否「游戏可玩」一律看 `isGameRuntimeReady()`。
    func isLauncherOnly() -> Bool {
        return !jit && !graphics && !input && !relay
    }

    /// 游戏运行时是否真正就绪。
    /// M2 因 `jvmIntegrated == false` 恒返回 false，杜绝任何 UI 误报「已可玩」。
    func isGameRuntimeReady() -> Bool {
        return jvmIntegrated && jit && graphics && input
    }

    /// 人类可读的能力摘要，用于 UI 与诊断日志（含真实探测证据）。
    func summary() -> String {
        var parts: [String] = [
            "JIT=\(jit)",
            "图形=\(graphics)",
            "输入=\(input)",
            "中继=\(relay)",
            "JVM已集成=\(jvmIntegrated)"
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
        return parts.joined(separator: "；")
    }
}
