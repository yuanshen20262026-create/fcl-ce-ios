import Foundation

/// 蓝图（结构方块 / 原理图）元数据（独立设计）。
struct Blueprint: Codable, Identifiable, Hashable {
    var identifier: String
    var displayName: String
    var minecraftVersion: String
    var relativeLocation: String
    var importedAt: Date

    // Batch A 增量字段
    var formatTag: String = "litematic"
    var isFavorite: Bool = false

    var id: String { identifier }

    /// 从文件后缀推断蓝图格式标签。
    static func format(from fileExtension: String) -> String {
        switch fileExtension.lowercased() {
        case "litematic": return "litematic"
        case "schematic": return "schematic"
        case "schem": return "schem"
        case "nbt": return "nbt"
        default: return "unknown"
        }
    }
}
