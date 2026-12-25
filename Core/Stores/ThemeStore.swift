import Foundation
import Combine

/// 主题设置读写 + 取色算法（S-06/S-08/S-09）。
/// 依赖 ConfigStore 持久化，本类提供取色等纯计算能力。
final class ThemeStore: ObservableObject {
    @Published var settings: ThemeSettings

    private let configStore: ConfigStore

    init(configStore: ConfigStore) {
        self.configStore = configStore
        self.settings = configStore.configuration.theme
    }

    func apply(_ settings: ThemeSettings) throws {
        self.settings = settings
        try configStore.updateTheme(settings)
    }

    /// 应用内置动态壁纸：一次写透四色 + 壁纸类型 + id，并持久化。
    /// 未知 id 抛 `FclError`（不静默回退到其它壁纸，也不吞错）。
    /// - Parameter id: 内置壁纸 id（`"moon"` / `"dragon"`）。
    /// - Returns: 已应用的内置壁纸定义。
    @discardableResult
    func applyBuiltinWallpaper(id: String) throws -> BuiltinWallpaper {
        guard let wallpaper = BuiltinWallpaper.find(id) else {
            throw FclError.make(
                "BUILTIN_WALLPAPER_NOT_FOUND",
                "未知的内置壁纸标识：\(id)",
                suggestion: "请从内置壁纸列表中重新选择"
            )
        }
        var next = settings
        next.primaryHex = wallpaper.colorHex
        next.primaryDarkHex = wallpaper.colorDarkHex
        next.accentHex = wallpaper.color2Hex
        next.accentDarkHex = wallpaper.color2DarkHex
        next.wallpaperKind = wallpaper.wallpaperKind
        next.builtinWallpaperID = wallpaper.id
        try apply(next)
        Logging.structured("已应用内置壁纸", fields: [
            "id": wallpaper.id,
            "wallpaperKind": next.wallpaperKind.rawValue,
            "primaryHex": wallpaper.colorHex,
            "accentHex": wallpaper.color2Hex
        ])
        return wallpaper
    }

    /// 当前是否启用了内置动态壁纸。
    var isBuiltinWallpaperActive: Bool {
        return settings.wallpaperKind.isBuiltin
    }

    /// 面板底色：内置壁纸生效时返回高不透明度面板色（亮 `#F2F4F4F4` / 暗 `#F2161616`），
    /// 否则返回中性色（静态背景保持原行为）。
    func panelBackgroundHex(isDark: Bool) -> String {
        guard settings.wallpaperKind.isBuiltin else {
            return isDark ? "#161616" : "#F4F4F4"
        }
        return isDark ? ThemeContrast.livePanelDarkHex : ThemeContrast.livePanelLightHex
    }

    /// 可读辅色：取暗色/亮色辅色作为 preferred，按当前面板底色与目标对比度（默认 7:1）校正。
    func readableAccentHex(isDark: Bool, target: Double = ThemeContrast.targetTextContrast) -> String {
        let preferred = isDark ? (settings.accentDarkHex ?? settings.accentHex) : settings.accentHex
        return ThemeContrast.readableHex(
            preferred: preferred,
            background: panelBackgroundHex(isDark: isDark),
            target: target
        )
    }

    /// 可读主色（与辅色同规则，供面板标题类文字使用）。
    func readablePrimaryHex(isDark: Bool, target: Double = ThemeContrast.targetTextContrast) -> String {
        let preferred = isDark ? (settings.primaryDarkHex ?? settings.primaryHex) : settings.primaryHex
        return ThemeContrast.readableHex(
            preferred: preferred,
            background: panelBackgroundHex(isDark: isDark),
            target: target
        )
    }

    /// 从十六进制字符串解析 RGB（0...1），失败返回 nil。
    static func parseHex(_ hex: String) -> (Double, Double, Double)? {
        let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard raw.count == 6 else { return nil }
        let scanner = Scanner(string: raw)
        var value: UInt64 = 0
        guard scanner.scanHexInt64(&value) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return (r, g, b)
    }

    /// 从主色推导辅色（简单提亮，原创取色策略）。
    static func deriveAccent(from hex: String) -> String {
        guard let (r, g, b) = parseHex(hex) else { return "#8B5CF6" }
        let lighten = { (channel: Double) -> Int in
            Int(min(1.0, channel * 0.75 + 0.25) * 255)
        }
        return String(format: "#%02X%02X%02X", lighten(r), lighten(g), lighten(b))
    }
}
