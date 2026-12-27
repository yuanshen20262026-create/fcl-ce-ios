import Foundation

/// 渲染器兼容规则（SH-05，v0.3.2）：从 Bundle 的 `renderer_compat.json` 加载，
/// 字段 `renderer` 与代码里已有的渲染器 id 一致：
/// - `LaunchOptions.RendererChoice`：`automatic` / `metalGL` / `metalVulkan`（`RendererSettingsView` 可选）；
/// - `RendererBackend`：`gl4es` / `moltenVK` / `zink`（`RendererPolicy` 策略层标识）。
/// 纯函数解析 + 按当前选择命中；未命中返回「无规则，按默认策略」。
/// 加载失败（文件缺失/JSON 非法/空数组）回退内置静态规则，不崩溃。
struct RendererCompatRule: Decodable, Equatable {
    var renderer: String
    var note: String
    var recommended: Bool = false
    var minIOS: String? = nil
    var tags: [String]? = nil

    enum CodingKeys: String, CodingKey {
        case renderer
        case note
        case recommended
        case minIOS
        case tags
    }

    init(renderer: String, note: String, recommended: Bool = false, minIOS: String? = nil, tags: [String]? = nil) {
        self.renderer = renderer
        self.note = note
        self.recommended = recommended
        self.minIOS = minIOS
        self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        renderer = try container.decode(String.self, forKey: .renderer)
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        recommended = try container.decodeIfPresent(Bool.self, forKey: .recommended) ?? false
        minIOS = try container.decodeIfPresent(String.self, forKey: .minIOS)
        tags = try container.decodeIfPresent([String].self, forKey: .tags)
    }
}

/// 规则匹配结果。
struct RendererCompatMatch: Equatable {
    var rule: RendererCompatRule? = nil
    /// 命中来源："bundle" / "fallback" / "none"（未知渲染器回退）。
    var source: String = "none"
    /// 展示文案；未命中为「无规则，按默认策略」。
    var note: String = "无规则，按默认策略"
    var recommended: Bool = false
}

/// 渲染器兼容规则库（纯函数加载 / 匹配）。
enum RendererCompatRules {
    /// 内置静态兜底规则（与 `Resources/Rules/renderer_compat.json` 同内容；Bundle 加载失败时使用）。
    static let fallbackRules: [RendererCompatRule] = [
        RendererCompatRule(
            renderer: "automatic",
            note: "由策略层按设备档位与模组列表自动选择；渲染库已随包内置（R1），R2.2 仅接入库加载/符号探测与 EGL 初始化探测（未真机验证），图形转译桥未接通、未集成，需真机验证。",
            recommended: true,
            minIOS: "15.0",
            tags: ["default", "strategy"]
        ),
        RendererCompatRule(
            renderer: "metalGL",
            note: "通用 OpenGL → Metal 兼容后端，适合大多数设备与模组。",
            recommended: true,
            minIOS: "15.0",
            tags: ["compat", "metal"]
        ),
        RendererCompatRule(
            renderer: "metalVulkan",
            note: "经 Vulkan → Metal 转译；需设备支持 Vulkan 能力，部分模组需额外配置。",
            recommended: false,
            minIOS: "15.0",
            tags: ["vulkan", "experimental"]
        ),
        RendererCompatRule(
            renderer: "gl4es",
            note: "GL4ES 兼容层（策略层 RendererBackend 标识；原生库已随包内置（R1），R2.2 已接入符号探测、未真机验证；转译桥未接通）。",
            recommended: false,
            minIOS: "15.0",
            tags: ["compat"]
        ),
        RendererCompatRule(
            renderer: "moltenVK",
            note: "MoltenVK 转译后端（策略层 RendererBackend 标识；Khronos 已弃用、社区维护；原生库已随包内置（R1），R2.2 已接入符号探测、未真机验证；转译桥未接通）。",
            recommended: false,
            minIOS: "15.0",
            tags: ["vulkan"]
        ),
        RendererCompatRule(
            renderer: "zink",
            note: "Zink 实验后端（策略层 RendererBackend 标识；Mesa 原生库已随包内置（R1），R2.2 已接入符号探测、未真机验证；转译桥未接通，需真机验证）。",
            recommended: false,
            minIOS: "15.0",
            tags: ["experimental"]
        )
    ]

    /// 纯函数：解析规则 JSON；非法或为空返回 nil。
    static func parse(_ data: Data) -> [RendererCompatRule]? {
        guard let decoded = try? JSONDecoder().decode([RendererCompatRule].self, from: data) else {
            return nil
        }
        let filtered = decoded.filter { !$0.renderer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return filtered.isEmpty ? nil : filtered
    }

    /// 从 Bundle 加载规则（优先 `renderer_compat.json`，失败回退静态兜底）。
    /// 返回规则数组与来源标识（"bundle" / "fallback"）。
    static func load(from bundle: Bundle = .main) -> (rules: [RendererCompatRule], source: String) {
        if let url = bundle.url(forResource: "renderer_compat", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let parsed = parse(data) {
            return (parsed, "bundle")
        }
        return (fallbackRules, "fallback")
    }

    /// 纯函数：按当前选中渲染器 id 命中规则；未知渲染器回退为「无规则，按默认策略」。
    static func match(rendererId: String, rules: [RendererCompatRule], source: String = "bundle") -> RendererCompatMatch {
        guard let rule = rules.first(where: { $0.renderer == rendererId }) else {
            return RendererCompatMatch(rule: nil, source: "none", note: "无规则，按默认策略", recommended: false)
        }
        let note = rule.note.isEmpty ? "无规则，按默认策略" : rule.note
        return RendererCompatMatch(rule: rule, source: source, note: note, recommended: rule.recommended)
    }
}

/// 规则库单例缓存（避免 SwiftUI body 重复读盘）。
final class RendererCompatRuleStore {
    static let shared = RendererCompatRuleStore()

    let rules: [RendererCompatRule]
    let source: String

    private init() {
        let loaded = RendererCompatRules.load()
        self.rules = loaded.rules
        self.source = loaded.source
    }

    /// 查看当前选中渲染器对应的规则匹配结果。
    func match(rendererId: String) -> RendererCompatMatch {
        RendererCompatRules.match(rendererId: rendererId, rules: rules, source: source)
    }
}
