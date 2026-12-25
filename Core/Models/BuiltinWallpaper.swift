import Foundation

/// 内置动态壁纸定义：一段内置视频 + 一套启动器专属四色（亮/暗主色 + 亮/暗辅色）。
/// 四色与安卓侧 `BuiltinWallpaper.kt` 常量同值（仅核对颜色数值，Swift 侧独立实现）。
struct BuiltinWallpaper: Equatable, Hashable, Identifiable {
    /// 稳定持久化标识（写入 `ThemeSettings.builtinWallpaperID`）。
    let id: String
    /// 展示名（原创中文名）。
    let displayName: String
    /// 视频资源名（不带扩展名）。
    let videoResourceName: String
    /// 视频扩展名。
    let videoFileExtension: String
    /// 亮色主色。
    let colorHex: String
    /// 暗色主色。
    let colorDarkHex: String
    /// 亮色辅色。
    let color2Hex: String
    /// 暗色辅色。
    let color2DarkHex: String

    /// 壁纸一：月下星轨。
    static let moon = BuiltinWallpaper(
        id: "moon",
        displayName: "月下星轨",
        videoResourceName: "wallpaper_moon",
        videoFileExtension: "mp4",
        colorHex: "#D81B60",
        colorDarkHex: "#A81856",
        color2Hex: "#7E57C2",
        color2DarkHex: "#5E35B1"
    )

    /// 壁纸二：龙焰剑舞。
    static let dragon = BuiltinWallpaper(
        id: "dragon",
        displayName: "龙焰剑舞",
        videoResourceName: "wallpaper_dragon",
        videoFileExtension: "mp4",
        colorHex: "#AB47BC",
        colorDarkHex: "#7B1FA2",
        color2Hex: "#EC407A",
        color2DarkHex: "#AD1457"
    )

    /// 全部内置壁纸（顺序即展示顺序）。
    static let all: [BuiltinWallpaper] = [moon, dragon]

    /// 按 id 查找；未知/空返回 nil（不静默回退到其它壁纸）。
    static func find(_ id: String?) -> BuiltinWallpaper? {
        guard let id = id, !id.isEmpty else { return nil }
        return all.first(where: { $0.id == id })
    }

    /// 对应的 `WallpaperKind` case。
    var wallpaperKind: WallpaperKind {
        switch id {
        case BuiltinWallpaper.moon.id:
            return .builtinMoon
        case BuiltinWallpaper.dragon.id:
            return .builtinDragon
        default:
            return .builtinMoon
        }
    }

    /// 静态四色预览条（亮主色 / 亮辅色 / 暗主色 / 暗辅色）。
    func previewPalette() -> [String] {
        return [colorHex, color2Hex, colorDarkHex, color2DarkHex]
    }

    /// 两级查找 Bundle 中的视频资源（先 `Wallpapers/` 子目录，再 Bundle 根），
    /// 命中记录结构化日志；两级都失败返回 nil 并记录 error（由上层回退渐变，不黑屏）。
    func videoURL(in bundle: Bundle = .main) -> URL? {
        if let url = bundle.url(
            forResource: videoResourceName,
            withExtension: videoFileExtension,
            subdirectory: "Wallpapers"
        ) {
            Logging.structured("内置壁纸资源命中（Wallpapers 子目录）", fields: [
                "resource": "\(videoResourceName).\(videoFileExtension)",
                "file": url.lastPathComponent
            ])
            return url
        }
        if let url = bundle.url(forResource: videoResourceName, withExtension: videoFileExtension) {
            Logging.structured("内置壁纸资源命中（Bundle 根目录）", fields: [
                "resource": "\(videoResourceName).\(videoFileExtension)",
                "file": url.lastPathComponent
            ])
            return url
        }
        Logging.error("内置壁纸资源缺失：\(videoResourceName).\(videoFileExtension)（已尝试 Wallpapers 子目录与 Bundle 根目录）")
        return nil
    }
}
