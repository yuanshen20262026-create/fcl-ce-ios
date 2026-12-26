import Foundation

/// v0.3.0 启动器层移植自检（纯函数断言，无外部依赖）：
/// - UI 缩放六档映射（委托 `UIScale.assertions()`）；
/// - 摇杆上滑疾跑阈值 clamp / 键值回退（T-06）；
/// - 旧布局 JSON（缺 v0.3.0 新字段）可解码；
/// - 分享码往返与 FCL↔ZL 转换保留疾跑字段。
/// 结果沿用 `ThemeContrastAssertion` 承载，展示风格与主题页「对比度自检」一致。
enum PortingSelfCheck {
    static func assertions() -> [ThemeContrastAssertion] {
        var results: [ThemeContrastAssertion] = UIScale.assertions()

        func check(_ name: String, _ condition: Bool, _ detail: String = "") {
            results.append(ThemeContrastAssertion(name: name, passed: condition, detail: detail))
        }

        // 1. 疾跑阈值：区间内原样、越界夹紧、缺省 0.8。
        var layout = TouchLayout.blank
        layout.sprintThreshold = 0.35
        check(
            "疾跑阈值区间内原样返回",
            abs(layout.effectiveSprintThreshold - 0.35) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )
        layout.sprintThreshold = 0.05
        check(
            "疾跑阈值下限夹紧到 0.1",
            abs(layout.effectiveSprintThreshold - 0.1) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )
        layout.sprintThreshold = 1.5
        check(
            "疾跑阈值上限夹紧到 1.0",
            abs(layout.effectiveSprintThreshold - 1.0) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )
        layout.sprintThreshold = nil
        check(
            "疾跑阈值缺省回退 0.8",
            abs(layout.effectiveSprintThreshold - 0.8) < 0.0001,
            String(format: "%.2f", Double(layout.effectiveSprintThreshold))
        )

        // 2. 疾跑键值：空白回退 leftctrl，其余去空白小写。
        layout.sprintKeycode = ""
        check("疾跑键值空串回退 leftctrl", layout.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode, layout.effectiveSprintKeycode)
        layout.sprintKeycode = "   "
        check("疾跑键值纯空白回退 leftctrl", layout.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode, layout.effectiveSprintKeycode)
        layout.sprintKeycode = " F "
        check("疾跑键值去空白并小写", layout.effectiveSprintKeycode == "f", layout.effectiveSprintKeycode)
        layout.sprintKeycode = nil
        check("疾跑键值缺省回退 leftctrl", layout.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode, layout.effectiveSprintKeycode)

        // 3. 旧布局 JSON（无 sprintThreshold / sprintKeycode）仍可解码并回退默认。
        let legacyJSON = """
        {"canvasScale":1,"directionPads":[],"identifier":"legacy-layout","layoutName":"旧布局","schemaVersion":2,"sprintOnSwipe":true,"buttons":[]}
        """
        let legacy = try? TouchLayout.deserialize(Data(legacyJSON.utf8))
        check("旧布局 JSON（缺疾跑新字段）可解码", legacy != nil, legacy == nil ? "解码失败" : "已解码")
        let legacyThreshold = legacy?.effectiveSprintThreshold ?? -1
        check(
            "旧布局缺阈值时回退 0.8",
            abs(legacyThreshold - 0.8) < 0.0001,
            String(format: "%.2f", Double(legacyThreshold))
        )
        let legacyKeycode = legacy?.effectiveSprintKeycode ?? "nil"
        check(
            "旧布局缺键值时回退 leftctrl",
            legacy?.effectiveSprintKeycode == TouchLayout.defaultSprintKeycode,
            legacyKeycode
        )

        // 4. 分享码往返保留疾跑字段。
        var shared = TouchLayout.blank
        shared.sprintThreshold = 0.4
        shared.sprintKeycode = "r"
        let code = LayoutShareCodec.shared.encode(shared)
        check("分享码编码非空", !code.isEmpty, "长度 \(code.count)")
        let decoded = try? LayoutShareCodec.shared.decode(code)
        let decodedThreshold = decoded?.effectiveSprintThreshold ?? -1
        check(
            "分享码往返保留疾跑阈值",
            abs(decodedThreshold - 0.4) < 0.0001,
            String(format: "%.2f", Double(decodedThreshold))
        )
        check(
            "分享码往返保留疾跑键值",
            decoded?.effectiveSprintKeycode == "r",
            decoded?.effectiveSprintKeycode ?? "nil"
        )

        // 5. FCL→ZL 转换保留疾跑字段（含阈值与键值）。
        let converted = LayoutShareCodec.shared.convertToZL(shared)
        check(
            "ZL 转换保留疾跑阈值",
            abs(converted.effectiveSprintThreshold - 0.4) < 0.0001,
            String(format: "%.2f", Double(converted.effectiveSprintThreshold))
        )
        check(
            "ZL 转换保留疾跑键值",
            converted.effectiveSprintKeycode == "r",
            converted.effectiveSprintKeycode
        )

        return results
    }
}
