import SwiftUI

/// UI 缩放六档（S-05，对标安卓上游 1.3.5.0）：75% / 100% / 125% / 150% / 175% / 200%。
/// iOS 实现：映射到 **iOS 15 可用**的 `DynamicTypeSize`，由根视图 `ContentView` 的
/// `.dynamicTypeSize(...)` 统一生效（不使用任何 iOS 16+ API）。
/// 档位序号沿用 `ThemeSettings.uiScale` 的 1...6；默认 2 = 100%。
enum UIScale {
    /// 单个档位定义。
    struct Level {
        /// 档位序号（1...6），与 `ThemeSettings.uiScale` 一一对应。
        let value: Int
        /// 百分比（75...200）。
        let percent: Int
        /// 映射到的系统动态字体级别名（便于自检与日志展示）。
        let systemName: String
        /// 实际应用的动态字体级别。
        let dynamicTypeSize: DynamicTypeSize
    }

    /// 六个档位（顺序固定，与安卓 75/100/125/150/175/200 对齐）。
    static let levels: [Level] = [
        Level(value: 1, percent: 75, systemName: "xSmall", dynamicTypeSize: .xSmall),
        Level(value: 2, percent: 100, systemName: "large", dynamicTypeSize: .large),
        Level(value: 3, percent: 125, systemName: "xLarge", dynamicTypeSize: .xLarge),
        Level(value: 4, percent: 150, systemName: "xxLarge", dynamicTypeSize: .xxLarge),
        Level(value: 5, percent: 175, systemName: "xxxLarge", dynamicTypeSize: .xxxLarge),
        Level(value: 6, percent: 200, systemName: "accessibility1", dynamicTypeSize: .accessibility1)
    ]

    /// 合法档位下限（75%）。
    static let minimumValue: Int = 1
    /// 合法档位上限（200%）。
    static let maximumValue: Int = 6
    /// 默认档位（100%）。
    static let defaultValue: Int = 2

    /// 档位夹紧到 1...6。
    static func clamp(_ value: Int) -> Int {
        return min(maximumValue, max(minimumValue, value))
    }

    /// 取档位定义；越界先夹紧，兜底返回 100% 档。
    static func level(for value: Int) -> Level {
        let clamped = clamp(value)
        return levels.first(where: { $0.value == clamped }) ?? levels[1]
    }

    /// 档位对应的百分比。
    static func percent(for value: Int) -> Int {
        return level(for: value).percent
    }

    /// 档位对应的动态字体级别（iOS 15 可用）。
    static func dynamicTypeSize(for value: Int) -> DynamicTypeSize {
        return level(for: value).dynamicTypeSize
    }

    /// 展示文案（如 `100%`）。
    static func label(for value: Int) -> String {
        return "\(percent(for: value))%"
    }

    // MARK: - 纯函数自检断言（复用 ThemeContrastAssertion 承载，与主题页同一展示风格）

    static func assertions() -> [ThemeContrastAssertion] {
        var results: [ThemeContrastAssertion] = []

        func check(_ name: String, _ condition: Bool, _ detail: String = "") {
            results.append(ThemeContrastAssertion(name: name, passed: condition, detail: detail))
        }

        check(
            "UI 缩放共 6 档",
            levels.count == 6,
            "\(levels.count) 档"
        )
        check(
            "档位百分比与安卓一致（75/100/125/150/175/200）",
            levels.map { $0.percent } == [75, 100, 125, 150, 175, 200],
            levels.map { "\($0.percent)%" }.joined(separator: "/")
        )
        check(
            "默认档位 2 = 100%",
            defaultValue == 2 && percent(for: defaultValue) == 100,
            "uiScale=\(defaultValue) → \(percent(for: defaultValue))%"
        )
        check(
            "越界下限夹紧到 75%",
            clamp(0) == 1 && percent(for: 0) == 75,
            "0 → \(clamp(0)) → \(percent(for: 0))%"
        )
        check(
            "越界上限夹紧到 200%",
            clamp(9) == 6 && percent(for: 9) == 200,
            "9 → \(clamp(9)) → \(percent(for: 9))%"
        )
        check("DynamicTypeSize 映射 75%→xSmall", dynamicTypeSize(for: 1) == .xSmall, "xSmall")
        check("DynamicTypeSize 映射 100%→large", dynamicTypeSize(for: 2) == .large, "large")
        check("DynamicTypeSize 映射 125%→xLarge", dynamicTypeSize(for: 3) == .xLarge, "xLarge")
        check("DynamicTypeSize 映射 150%→xxLarge", dynamicTypeSize(for: 4) == .xxLarge, "xxLarge")
        check("DynamicTypeSize 映射 175%→xxxLarge", dynamicTypeSize(for: 5) == .xxxLarge, "xxxLarge")
        check("DynamicTypeSize 映射 200%→accessibility1", dynamicTypeSize(for: 6) == .accessibility1, "accessibility1")

        return results
    }
}
