import Foundation

/// 模组简介离线翻译（M-03）：内置双语词表，未命中保留原文。
final class ModTranslationService {
    static let shared = ModTranslationService()

    /// 内置词表（英文 → 中文），按公开通用术语独立整理。
    private let glossary: [String: String] = [
        "performance": "性能",
        "optimize": "优化",
        "optimized": "已优化",
        "bug fix": "错误修复",
        "bug fixes": "错误修复",
        "client": "客户端",
        "server": "服务端",
        "singleplayer": "单人游戏",
        "multiplayer": "多人游戏",
        "configuration": "配置",
        "config": "配置",
        "world generation": "世界生成",
        "lightweight": "轻量",
        "shader": "光影",
        "resource pack": "资源包",
        "fabric": "Fabric 加载器",
        "forge": "Forge 加载器",
        "quilt": "Quilt 加载器",
        "neoforge": "NeoForge 加载器",
        "dependency": "前置依赖",
        "requires": "需要",
        "incompatible": "不兼容",
        "update": "更新",
        "version": "版本"
    ]

    /// 翻译一段简介（原文/译文切换由 View 控制）。
    func translate(_ text: String) -> String {
        var result = text
        // 长词优先，避免短词先替换破坏长词匹配。
        let orderedKeys = glossary.keys.sorted { $0.count > $1.count }
        for key in orderedKeys {
            result = result.replacingOccurrences(
                of: key,
                with: glossary[key] ?? key,
                options: [.caseInsensitive]
            )
        }
        return result
    }

    /// 是否包含可翻译术语。
    func hasTranslation(_ text: String) -> Bool {
        let lower = text.lowercased()
        return glossary.keys.contains { lower.contains($0) }
    }
}
