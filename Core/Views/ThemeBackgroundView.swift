import SwiftUI
import UIKit

/// 十六进制主题色解析（`#RRGGBB` / `#AARRGGBB`）；失败回退 `.clear` 并只记录一次 error。
extension Color {
    init(themeHex hex: String) {
        if let parsed = ThemeColor(hex: hex) {
            self = Color(
                red: Double(parsed.red) / 255.0,
                green: Double(parsed.green) / 255.0,
                blue: Double(parsed.blue) / 255.0,
                opacity: Double(parsed.alpha) / 255.0
            )
        } else {
            if ThemeHexWarningTracker.shouldLog(hex) {
                Logging.error("主题颜色解析失败，回退透明色：\(hex)")
            }
            self = .clear
        }
    }
}

/// 记录已告警过的非法色值，避免每次 body 求值重复刷日志。
private enum ThemeHexWarningTracker {
    private static let lock = NSLock()
    private static var logged: Set<String> = []

    static func shouldLog(_ hex: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if logged.contains(hex) {
            return false
        }
        logged.insert(hex)
        return true
    }
}

/// 全应用根背景：按 `ThemeSettings` 分支渲染
/// 静态渐变（默认）/ 系统背景 / 图片 / 内置壁纸循环视频，并叠加可读性遮罩。
/// 已知限制：iOS 15 的 `Form` 页面保留系统分组背景（`.scrollContentBackground` 为 iOS 16+ API，本轮禁用），
/// 因此「Form 页面透出视频」不作承诺；`ScrollView` 页面与透明 Tab 栏可透出。
struct ThemeBackgroundView: View {
    var settings: ThemeSettings
    var showsReadabilityOverlay: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            switch settings.wallpaperKind {
            case .gradient:
                gradientBackground
            case .system:
                Color(.systemBackground)
            case .image:
                imageBackground
            case .builtinMoon, .builtinDragon:
                builtinBackground
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - 静态分支

    private var gradientBackground: some View {
        LinearGradient(
            colors: [
                Color(themeHex: settings.primaryHex),
                Color(themeHex: settings.accentHex)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .opacity(clampedOpacity)
    }

    @ViewBuilder
    private var imageBackground: some View {
        if let name = settings.backgroundImageName, !name.isEmpty, UIImage(named: name) != nil {
            Image(name)
                .resizable()
                .scaledToFill()
                .opacity(clampedOpacity)
        } else {
            // 图片缺失：回退静态渐变（不黑屏）。
            gradientBackground
        }
    }

    // MARK: - 内置壁纸分支

    @ViewBuilder
    private var builtinBackground: some View {
        if let wallpaper = resolvedBuiltinWallpaper {
            ZStack {
                // 底层渐变作为降级底：视频资源缺失/配置失败时可见，不黑屏。
                fourColorGradient(wallpaper)
                LoopingVideoBackgroundView(
                    resourceName: wallpaper.videoResourceName,
                    fileExtension: wallpaper.videoFileExtension
                )
                if showsReadabilityOverlay {
                    readabilityOverlay
                }
            }
        } else {
            missingBuiltinFallback
        }
    }

    /// 配置中的内置壁纸 id 无法解析：记录错误并回退静态渐变（不静默）。
    private var missingBuiltinFallback: some View {
        Logging.error("内置壁纸配置无法解析（kind=\(settings.wallpaperKind.rawValue) id=\(settings.builtinWallpaperID ?? "无")），回退静态渐变")
        return gradientBackground
    }

    private var resolvedBuiltinWallpaper: BuiltinWallpaper? {
        if let byID = BuiltinWallpaper.find(settings.builtinWallpaperID) {
            return byID
        }
        if let kindID = settings.wallpaperKind.builtinWallpaperID {
            return BuiltinWallpaper.find(kindID)
        }
        return nil
    }

    private func fourColorGradient(_ wallpaper: BuiltinWallpaper) -> some View {
        let isDark = colorScheme == .dark
        return LinearGradient(
            colors: [
                Color(themeHex: isDark ? wallpaper.colorDarkHex : wallpaper.colorHex),
                Color(themeHex: isDark ? wallpaper.color2DarkHex : wallpaper.color2Hex)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .opacity(clampedOpacity)
    }

    /// 可读性遮罩：亮色外观白 0.28；暗色外观黑 0.35（不拦截交互）。
    private var readabilityOverlay: some View {
        Group {
            if colorScheme == .dark {
                Color.black.opacity(0.35)
            } else {
                Color.white.opacity(0.28)
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - 私有工具

    private var clampedOpacity: Double {
        return min(1.0, max(0.05, settings.opacity))
    }
}
