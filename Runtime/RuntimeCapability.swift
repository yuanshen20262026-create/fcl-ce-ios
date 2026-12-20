import Foundation

/// 运行时能力快照（原创）：用四个能力位描述当前运行时的可用程度。
/// 供降级判定使用（L-01 / L-12 / D2）。所有位默认关闭，即"仅启动器模式"。
/// 这是值语义快照，任何时刻都反映一次探测的结论，不做跨线程共享。
struct RuntimeCapability {
    /// JIT 是否可用（TrollStore 自动 / 外接电脑 JIT）。
    var jit: Bool = false
    /// 图形栈是否可用（CAMetalLayer + 渲染后端已就绪）。
    var graphics: Bool = false
    /// 输入桥接是否可用（触摸 / 键鼠事件可注入）。
    var input: Bool = false
    /// 联机中继是否可用（局域网默认开启，中继需真机 spike）。
    var relay: Bool = false

    /// 仅启动器模式的能力快照：四位全关。
    static let launcherOnly = RuntimeCapability()

    /// 是否只能以"仅启动器模式"运行。
    /// 判定：四位全关才视为纯启动器；任一能力位开启即视为部分可用。
    func isLauncherOnly() -> Bool {
        return !jit && !graphics && !input && !relay
    }

    /// 人类可读的能力摘要，用于 UI 与诊断日志。
    func summary() -> String {
        return "JIT=\(jit) 图形=\(graphics) 输入=\(input) 中继=\(relay)"
    }
}
