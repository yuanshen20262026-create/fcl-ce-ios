import Foundation

/// 壁纸类型（D1：动态壁纸用静态渐变占位，不打包视频）。
enum WallpaperKind: String, Codable, CaseIterable, Hashable {
    case gradient
    case image
    case system
}

/// 主题设置（S-05~S-09）。
struct ThemeSettings: Codable, Hashable {
    var primaryHex: String = "#3B82F6"
    var accentHex: String = "#8B5CF6"
    var opacity: Double = 1.0
    var animationSpeed: Double = 1.0
    var wallpaperKind: WallpaperKind = .gradient
    var uiScale: Int = 3
    var backgroundImageName: String? = nil

    static let standard = ThemeSettings()
}
