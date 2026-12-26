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
/// 兼容性约束：**新增字段一律 Optional**，旧 `config.json` 缺 key 时回退默认值。
///
/// v0.3.0（S-05 UI 缩放 6 档真正生效）：
/// - `uiScale` 默认值由 3（125%）改为 2（100%），对齐安卓 6 档 75/100/125/150/175/200 的默认档；
/// - iOS 侧此前从未把 `uiScale` 应用到界面，该默认值变更不改变既有渲染行为；
/// - 为消除「旧 `config.json` 缺 `uiScale` 导致整份配置解码失败并回退标准值」的隐患，
///   改用自定义 `init(from:)`：**任一字段缺失都回落默认值**，不因缺 key 抛错。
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
    /// UI 缩放档位（1...6 → 75/100/125/150/175/200%，默认 2 = 100%）。
    var uiScale: Int = 2
    var backgroundImageName: String? = nil

    /// 默认 UI 缩放档位：2 = 100%（与安卓默认档一致）。
    static let defaultUIScale: Int = 2

    static let standard = ThemeSettings()

    /// 全默认值构造（属性默认值生效）。
    init() {}

    private enum CodingKeys: String, CodingKey {
        case primaryHex
        case accentHex
        case primaryDarkHex
        case accentDarkHex
        case opacity
        case animationSpeed
        case wallpaperKind
        case builtinWallpaperID
        case uiScale
        case backgroundImageName
    }

    /// 向后兼容解码：任一字段缺失走默认值，`uiScale` 读取后夹紧到 1...6。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ThemeSettings()
        self.primaryHex = try container.decodeIfPresent(String.self, forKey: .primaryHex) ?? defaults.primaryHex
        self.accentHex = try container.decodeIfPresent(String.self, forKey: .accentHex) ?? defaults.accentHex
        self.primaryDarkHex = try container.decodeIfPresent(String.self, forKey: .primaryDarkHex)
        self.accentDarkHex = try container.decodeIfPresent(String.self, forKey: .accentDarkHex)
        self.opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? defaults.opacity
        self.animationSpeed = try container.decodeIfPresent(Double.self, forKey: .animationSpeed) ?? defaults.animationSpeed
        self.wallpaperKind = try container.decodeIfPresent(WallpaperKind.self, forKey: .wallpaperKind) ?? defaults.wallpaperKind
        self.builtinWallpaperID = try container.decodeIfPresent(String.self, forKey: .builtinWallpaperID)
        let decodedScale = try container.decodeIfPresent(Int.self, forKey: .uiScale) ?? ThemeSettings.defaultUIScale
        self.uiScale = UIScale.clamp(decodedScale)
        self.backgroundImageName = try container.decodeIfPresent(String.self, forKey: .backgroundImageName)
    }
}
