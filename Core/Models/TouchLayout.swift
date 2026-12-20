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

    var id: String { identifier }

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
