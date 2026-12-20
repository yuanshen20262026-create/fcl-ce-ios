import Foundation

/// 蓝图（结构方块 / 原理图）元数据（独立设计）。
struct Blueprint: Codable, Identifiable, Hashable {
    var identifier: String
    var displayName: String
    var minecraftVersion: String
    var relativeLocation: String
    var importedAt: Date

    var id: String { identifier }
}
