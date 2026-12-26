import Foundation

/// 触控布局：采用归一化坐标（0...1）的全新 schema，与任何既有实现无关。
struct TouchLayout: Codable, Identifiable, Hashable {
    var identifier: String
    var layoutName: String
    var buttons: [ButtonSpec]
    var directionPads: [DirectionPadSpec]
    var canvasScale: Float

    // Batch A 增量字段
    var schemaVersion: Int = 2
    var sprintOnSwipe: Bool = false

    // v0.3.0 增量字段（对标安卓上游 1.3.5.1 摇杆上滑疾跑，PRD T-06）。
    // 约束：一律 Optional，保证旧布局 JSON / 旧分享码缺 key 时仍可解码（合成 Decodable 走 decodeIfPresent）。
    /// 上滑疾跑触发阈值（占摇杆行程比例，10%~100%，缺省 0.8）。
    var sprintThreshold: Float? = nil
    /// 疾跑键值（缺省 `"leftctrl"`）。
    var sprintKeycode: String? = nil

    /// 默认疾跑阈值（80%）。
    static let defaultSprintThreshold: Float = 0.8
    /// 默认疾跑键值。
    static let defaultSprintKeycode: String = "leftctrl"

    var id: String { identifier }

    /// 有效疾跑阈值：缺省或 NaN 回退 0.8，其余夹紧到 0.1...1.0（10%~100%）。
    var effectiveSprintThreshold: Float {
        guard let raw = sprintThreshold, !raw.isNaN else {
            return TouchLayout.defaultSprintThreshold
        }
        return min(1.0, max(0.1, raw))
    }

    /// 有效疾跑键值：空串/纯空白回退 `"leftctrl"`，其余去空白并转小写。
    var effectiveSprintKeycode: String {
        let raw = (sprintKeycode ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return TouchLayout.defaultSprintKeycode }
        return raw.lowercased()
    }

    /// 单个触控按钮：位置用归一化坐标，尺寸用归一化直径。
    struct ButtonSpec: Codable, Identifiable, Hashable {
        var identifier: String
        var caption: String
        var keySymbol: String
        var centerX: Float
        var centerY: Float
        var diameter: Float
        var id: String { identifier }
    }

    /// 方向盘：归一化中心与半径。
    struct DirectionPadSpec: Codable, Identifiable, Hashable {
        var identifier: String
        var centerX: Float
        var centerY: Float
        var radius: Float
        var id: String { identifier }
    }

    func serialized() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    static func deserialize(_ data: Data) throws -> TouchLayout {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TouchLayout.self, from: data)
    }

    /// 空白布局（含一个示例按钮，便于骨架界面展示）。
    static let blank = TouchLayout(
        identifier: UUID().uuidString,
        layoutName: "默认布局",
        buttons: [
            ButtonSpec(
                identifier: UUID().uuidString,
                caption: "跳",
                keySymbol: "space",
                centerX: 0.82,
                centerY: 0.78,
                diameter: 0.10
            )
        ],
        directionPads: [],
        canvasScale: 1.0
    )
}
