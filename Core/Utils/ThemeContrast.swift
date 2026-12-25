import Foundation

/// 不透明/带 alpha 的 sRGB 颜色值（纯值类型，不依赖 UIKit/Android，可脱离 UI 单测）。
struct ThemeColor: Equatable, Hashable {
    var red: Int
    var green: Int
    var blue: Int
    var alpha: Int

    /// 逐通道夹紧到 0...255。
    init(red: Int, green: Int, blue: Int, alpha: Int = 255) {
        self.red = min(255, max(0, red))
        self.green = min(255, max(0, green))
        self.blue = min(255, max(0, blue))
        self.alpha = min(255, max(0, alpha))
    }

    /// 解析 `#RRGGBB` 或 `#AARRGGBB`（`#` 可省略；空白忽略）；非法返回 nil。
    init?(hex: String) {
        let raw = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard raw.count == 6 || raw.count == 8 else { return nil }
        var value: UInt64 = 0
        guard Scanner(string: raw).scanHexInt64(&value) else { return nil }
        if raw.count == 8 {
            self.init(
                red: Int((value >> 16) & 0xFF),
                green: Int((value >> 8) & 0xFF),
                blue: Int(value & 0xFF),
                alpha: Int((value >> 24) & 0xFF)
            )
        } else {
            self.init(
                red: Int((value >> 16) & 0xFF),
                green: Int((value >> 8) & 0xFF),
                blue: Int(value & 0xFF),
                alpha: 255
            )
        }
    }

    /// 不透明纯黑。
    static let black = ThemeColor(red: 0, green: 0, blue: 0, alpha: 255)
    /// 不透明纯白。
    static let white = ThemeColor(red: 255, green: 255, blue: 255, alpha: 255)

    /// 十六进制文本：不透明输出 `#RRGGBB`，带 alpha 输出 `#AARRGGBB`（大写）。
    func hexString() -> String {
        if alpha == 255 {
            return String(format: "#%02X%02X%02X", red, green, blue)
        }
        return String(format: "#%02X%02X%02X%02X", alpha, red, green, blue)
    }

    /// 返回同色但 alpha = 255 的不透明色。
    func opaque() -> ThemeColor {
        return ThemeColor(red: red, green: green, blue: blue, alpha: 255)
    }
}

/// 一条具名的纯函数断言结果（用于设置页「对比度自检」展示，也是未来 XCTest 的单一真源）。
struct ThemeContrastAssertion: Equatable, Identifiable {
    let name: String
    let passed: Bool
    let detail: String

    var id: String { name }
}

/// WCAG 2.x 对比度工具（纯 Swift，独立实现；仅颜色常量与算法语义与安卓侧对齐）。
/// 说明：安卓侧面板底色 `#F2F4F4F4`（约 95% 不透明），`readableColor` 把背景按不透明计算，
/// 是用 7:1 目标覆盖 95% 面板 + 视频明暗波动的保守近似；iOS 侧沿用同一近似。
enum ThemeContrast {
    /// 正文/图标最低对比度（WCAG AA 正文 4.5:1）。
    static let minTextContrast: Double = 4.5
    /// 动态壁纸面板上文字/图标的目标对比度（WCAG AAA 正文 7:1，为视频明暗波动预留余量）。
    static let targetTextContrast: Double = 7.0
    /// 内置壁纸生效时的浅色面板底色（约 95% 不透明）。
    static let livePanelLightHex = "#F2F4F4F4"
    /// 内置壁纸生效时的暗色面板底色（约 95% 不透明）。
    static let livePanelDarkHex = "#F2161616"
    /// 混色步数。
    static let mixSteps: Int = 20

    // MARK: - 基础计算

    /// sRGB 通道线性化。
    private static func linearize(_ channel: Int) -> Double {
        let c = Double(channel) / 255.0
        return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    /// 相对亮度（忽略 alpha；输入应为不透明色）。
    static func luminance(_ color: ThemeColor) -> Double {
        let red = linearize(color.red)
        let green = linearize(color.green)
        let blue = linearize(color.blue)
        return 0.2126 * red + 0.7152 * green + 0.0722 * blue
    }

    /// 对比度（1.0 同色 ~ 21.0 纯黑对纯白）。
    static func contrastRatio(_ first: ThemeColor, _ second: ThemeColor) -> Double {
        let l1 = luminance(first)
        let l2 = luminance(second)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// 把带 alpha 的前景色合成到背景上（alpha=255 直接返回前景；alpha=0 返回不透明背景）。
    static func composite(foreground: ThemeColor, background: ThemeColor) -> ThemeColor {
        if foreground.alpha == 255 {
            return foreground.opaque()
        }
        if foreground.alpha == 0 {
            return background.opaque()
        }
        let alpha = foreground.alpha
        let inverse = 255 - alpha
        let red = (foreground.red * alpha + background.red * inverse) / 255
        let green = (foreground.green * alpha + background.green * inverse) / 255
        let blue = (foreground.blue * alpha + background.blue * inverse) / 255
        return ThemeColor(red: red, green: green, blue: blue, alpha: 255)
    }

    /// 线性混色：`from * (1 - ratio) + to * ratio`（四舍五入 `+0.5`），结果不透明。
    static func mix(from: ThemeColor, to: ThemeColor, ratio: Double) -> ThemeColor {
        let clampedRatio = min(1.0, max(0.0, ratio))
        let inverse = 1.0 - clampedRatio
        let red = Int(Double(from.red) * inverse + Double(to.red) * clampedRatio + 0.5)
        let green = Int(Double(from.green) * inverse + Double(to.green) * clampedRatio + 0.5)
        let blue = Int(Double(from.blue) * inverse + Double(to.blue) * clampedRatio + 0.5)
        return ThemeColor(red: red, green: green, blue: blue, alpha: 255)
    }

    /// 在指定背景上选出可读的前景色：
    /// 1. 背景按不透明处理；先按 alpha 合成 `preferred`，若对比度已达标原样返回（优先保留原主题色）；
    /// 2. 否则在纯黑/纯白中取与背景对比度更高者作为混色方向与兜底；
    /// 3. 以 `mixSteps` 步线性混色，返回首个达标色；
    /// 4. 仍不达标返回兜底纯黑/纯白。
    static func readableColor(
        preferred: ThemeColor,
        background: ThemeColor,
        targetContrast: Double = ThemeContrast.targetTextContrast
    ) -> ThemeColor {
        let opaqueBackground = background.opaque()
        let base = composite(foreground: preferred, background: opaqueBackground)
        if contrastRatio(base, opaqueBackground) >= targetContrast {
            return base
        }
        let blackRatio = contrastRatio(.black, opaqueBackground)
        let whiteRatio = contrastRatio(.white, opaqueBackground)
        let fallback: ThemeColor = blackRatio >= whiteRatio ? .black : .white
        for step in 1...mixSteps {
            let mixed = mix(from: base, to: fallback, ratio: Double(step) / Double(mixSteps))
            if contrastRatio(mixed, opaqueBackground) >= targetContrast {
                return mixed
            }
        }
        return fallback
    }

    /// 十六进制便捷重载：解析失败时按纯黑前景 + 纯白背景处理（并保持返回合法 `#RRGGBB`）。
    static func readableHex(
        preferred: String,
        background: String,
        target: Double = ThemeContrast.targetTextContrast
    ) -> String {
        let preferredColor = ThemeColor(hex: preferred) ?? ThemeColor(
            red: 0, green: 0, blue: 0, alpha: 255
        )
        let backgroundColor = ThemeColor(hex: background) ?? ThemeColor(
            red: 255, green: 255, blue: 255, alpha: 255
        )
        return readableColor(
            preferred: preferredColor,
            background: backgroundColor,
            targetContrast: target
        ).hexString()
    }

    // MARK: - 纯函数自检断言

    static func assertions() -> [ThemeContrastAssertion] {
        var results: [ThemeContrastAssertion] = []

        func check(_ name: String, _ condition: Bool, _ detail: String = "") {
            results.append(ThemeContrastAssertion(name: name, passed: condition, detail: detail))
        }

        // 1. 纯黑/纯白对比度 ≈ 21.0；同色对比度 = 1.0
        let bwRatio = contrastRatio(.black, .white)
        check(
            "纯黑/纯白对比度 ≈ 21.0",
            abs(bwRatio - 21.0) < 0.01,
            String(format: "%.4f", bwRatio)
        )
        let sameRatio = contrastRatio(.white, .white)
        check(
            "同色对比度 = 1.0",
            abs(sameRatio - 1.0) < 0.0001,
            String(format: "%.4f", sameRatio)
        )

        // 2. composite(alpha=0) 返回不透明背景；composite(alpha=255) 返回前景
        let transparentForeground = ThemeColor(red: 10, green: 20, blue: 30, alpha: 0)
        let background = ThemeColor(hex: "#123456") ?? .black
        let compositedZero = composite(foreground: transparentForeground, background: background)
        check(
            "composite(alpha=0) 返回不透明背景",
            compositedZero == background.opaque(),
            compositedZero.hexString()
        )
        let opaqueForeground = ThemeColor(red: 10, green: 20, blue: 30, alpha: 255)
        let compositedFull = composite(foreground: opaqueForeground, background: background)
        check(
            "composite(alpha=255) 返回前景",
            compositedFull == opaqueForeground.opaque(),
            compositedFull.hexString()
        )

        // 3. readableColor 在原色已达标时原样返回（#000000 on #FFFFFF）
        let kept = readableColor(preferred: .black, background: .white, targetContrast: targetTextContrast)
        check(
            "已达标原色原样返回（#000000 on #FFFFFF）",
            kept == .black,
            kept.hexString()
        )

        // 4. 4 组壁纸四色（moon/dragon × 亮/暗）在面板上按 7:1 校正后达标（共 8 条）
        let lightPanel = ThemeColor(hex: livePanelLightHex) ?? .white
        let darkPanel = ThemeColor(hex: livePanelDarkHex) ?? .black
        let lightGroups: [(BuiltinWallpaper, String, String)] = [
            (BuiltinWallpaper.moon, BuiltinWallpaper.moon.colorHex, BuiltinWallpaper.moon.color2Hex),
            (BuiltinWallpaper.dragon, BuiltinWallpaper.dragon.colorHex, BuiltinWallpaper.dragon.color2Hex)
        ]
        for (wallpaper, primaryHex, accentHex) in lightGroups {
            for (label, hex) in [("主色", primaryHex), ("辅色", accentHex)] {
                let preferred = ThemeColor(hex: hex) ?? .black
                let readable = readableColor(preferred: preferred, background: lightPanel, targetContrast: targetTextContrast)
                let ratio = contrastRatio(readable, lightPanel)
                check(
                    "\(wallpaper.id) 亮色\(label)在浅色面板上 ≥ 7:1",
                    ratio >= targetTextContrast,
                    "\(hex) → \(readable.hexString())，\(String(format: "%.2f", ratio)):1"
                )
            }
        }
        let darkGroups: [(BuiltinWallpaper, String, String)] = [
            (BuiltinWallpaper.moon, BuiltinWallpaper.moon.colorDarkHex, BuiltinWallpaper.moon.color2DarkHex),
            (BuiltinWallpaper.dragon, BuiltinWallpaper.dragon.colorDarkHex, BuiltinWallpaper.dragon.color2DarkHex)
        ]
        for (wallpaper, primaryHex, accentHex) in darkGroups {
            for (label, hex) in [("主色", primaryHex), ("辅色", accentHex)] {
                let preferred = ThemeColor(hex: hex) ?? .white
                let readable = readableColor(preferred: preferred, background: darkPanel, targetContrast: targetTextContrast)
                let ratio = contrastRatio(readable, darkPanel)
                check(
                    "\(wallpaper.id) 暗色\(label)在暗色面板上 ≥ 7:1",
                    ratio >= targetTextContrast,
                    "\(hex) → \(readable.hexString())，\(String(format: "%.2f", ratio)):1"
                )
            }
        }

        // 5. #777777 背景的兜底方向为纯黑（与按亮度 0.5 二分的错误实现区分）
        if let midGray = ThemeColor(hex: "#777777") {
            let fallback = readableColor(
                preferred: midGray,
                background: midGray,
                targetContrast: targetTextContrast
            )
            check(
                "#777777 背景兜底方向为纯黑",
                fallback == .black,
                "\(fallback.hexString())，对比度 \(String(format: "%.2f", contrastRatio(fallback, midGray))):1"
            )
        } else {
            check("#777777 背景兜底方向为纯黑", false, "颜色解析失败")
        }

        // 6. luminance 单调性：白 > 灰 > 黑
        let whiteLum = luminance(.white)
        let grayLum = ThemeColor(hex: "#808080").map { luminance($0) } ?? 0
        let blackLum = luminance(.black)
        check(
            "luminance 单调性：白 > 灰 > 黑",
            whiteLum > grayLum && grayLum > blackLum,
            String(format: "%.4f > %.4f > %.4f", whiteLum, grayLum, blackLum)
        )

        return results
    }
}
