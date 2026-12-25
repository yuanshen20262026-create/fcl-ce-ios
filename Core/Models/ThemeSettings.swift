import Foundation

/// 壁纸类型。
/// Codable 向后兼容：既有原始值 `"gradient"/"image"/"system"` 保持不变，
/// 新 case 只能追加（`builtinMoon` / `builtinDragon`）；旧 `config.json` 可继续逐字解码。
enum WallpaperKind: String, Codable, CaseIterable, Hashable {
    case gradient
    case image
    case system
    case builtinMoon
    case builtinDragon

    /// 展示名（Picker 不再直接输出 rawValue）。
    var displayName: String {
        switch self {
        case .gradient:
            return "静态渐变"
        case .image:
            return "自定义图片"
        case .system:
            return "系统背景"
        case .builtinMoon:
            return "内置壁纸 · 月下星轨"
        case .builtinDragon:
            return "内置壁纸 · 龙焰剑舞"
        }
    }

    /// 对应的内置壁纸 id（非内置壁纸返回 nil）。
    var builtinWallpaperID: String? {
        switch self {
        case .builtinMoon:
            return BuiltinWallpaper.moon.id
        case .builtinDragon:
            return BuiltinWallpaper.dragon.id
        case .gradient, .image, .system:
            return nil
        }
    }

    /// 是否内置动态壁纸。
    var isBuiltin: Bool {
        return builtinWallpaperID != nil
    }

    /// 静态壁纸类型（设置页 Picker 只列这三项；内置壁纸由专属卡片选择）。
    static let staticKinds: [WallpaperKind] = [.gradient, .image, .system]
}

/// 主题设置（S-05~S-09）。
/// 兼容性约束：**新增字段一律 Optional**（旧 `config.json` 缺 key 时合成 Decodable 走 `decodeIfPresent`），
/// 既有字段名/类型/默认值不变。
struct ThemeSettings: Codable, Hashable {
    var primaryHex: String = "#3B82F6"
    var accentHex: String = "#8B5CF6"
    /// 暗色主色（内置壁纸换装写入；缺省回退亮色）。
    var primaryDarkHex: String? = nil
    /// 暗色辅色（内置壁纸换装写入；缺省回退亮色）。
    var accentDarkHex: String? = nil
    var opacity: Double = 1.0
    var animationSpeed: Double = 1.0
    var wallpaperKind: WallpaperKind = .gradient
    /// 当前应用的内置壁纸 id（`"moon"` / `"dragon"`）；与 `wallpaperKind` 冗余但便于面板可读性判定。
    var builtinWallpaperID: String? = nil
    var uiScale: Int = 3
    var backgroundImageName: String? = nil

    static let standard = ThemeSettings()
}
