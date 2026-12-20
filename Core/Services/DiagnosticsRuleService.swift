import Foundation

/// 诊断规则库加载与匹配（L-06/W-07/N-06/SH-05）。
/// 规则从 bundle 的 diagnosis_rules.json 加载；无文件时用内置兜底规则。
final class DiagnosticsRuleService {
    static let shared = DiagnosticsRuleService()

    private var cachedRules: [DiagnosisRule] = []

    /// 加载规则（优先 bundle 资源，失败用内置兜底）。
    func loadRules() -> [DiagnosisRule] {
        if !cachedRules.isEmpty { return cachedRules }
        if let url = Bundle.main.url(forResource: "diagnosis_rules", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([DiagnosisRule].self, from: data) {
            cachedRules = decoded
            return decoded
        }
        cachedRules = Self.fallbackRules
        return cachedRules
    }

    /// 按规则匹配日志文本，返回命中结论（可能多条）。
    func match(_ log: String) -> [DiagnosisRule] {
        loadRules().filter { rule in
            (try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive]))?
                .firstMatch(in: log, options: [], range: NSRange(log.startIndex..., in: log)) != nil
        }
    }

    /// 人话结论：命中则拼接"结论 + 修复建议"，否则通用提示。
    func explain(_ log: String) -> String {
        let hits = match(log)
        if hits.isEmpty {
            return "未匹配到已知问题模式。请导出完整日志反馈。"
        }
        return hits.map { rule in
            rule.remedy.isEmpty ? rule.conclusion : "\(rule.conclusion)\n建议：\(rule.remedy)"
        }.joined(separator: "\n\n")
    }

    /// 内置兜底规则（与 bundle 资源字段一致，独立设计）。
    private static let fallbackRules: [DiagnosisRule] = [
        DiagnosisRule(
            identifier: "r-out-of-memory",
            pattern: "OutOfMemoryError|Java heap space",
            conclusion: "内存不足：游戏堆内存超过设备可用上限。",
            remedy: "在版本设置中调低最大堆（Xmx）后重试。",
            category: .crash
        ),
        DiagnosisRule(
            identifier: "r-level-dat",
            pattern: "level.dat.*(corrupt|invalid|failed)",
            conclusion: "世界 level.dat 损坏。",
            remedy: "从最近备份还原该世界。",
            category: .world
        ),
        DiagnosisRule(
            identifier: "r-timeout",
            pattern: "connection.*timed? ?out",
            conclusion: "联机连接超时。",
            remedy: "切换延迟更低的节点，或检查网络。",
            category: .multiplayer
        ),
        DiagnosisRule(
            identifier: "r-renderer",
            pattern: "egl.*fail|vulkan.*unsupported",
            conclusion: "渲染后端初始化失败。",
            remedy: "在渲染器设置中切换到兼容模式。",
            category: .renderer
        )
    ]
}
