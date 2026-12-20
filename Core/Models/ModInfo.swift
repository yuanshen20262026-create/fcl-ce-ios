import Foundation

/// 模组元数据（独立设计）。state 用 isActive 表达，避免与任何既有实现逐字对应。
struct ModInfo: Codable, Identifiable, Hashable {
    var identifier: String
    var fileName: String
    var displayName: String
    var versionLabel: String
    var targetMinecraft: String
    var loader: LauncherProfile.LoaderFlavor
    var requiredBy: [String]
    var conflictingWith: [String]
    var isActive: Bool

    // Batch A 增量字段
    var displayNameLocalized: String = ""
    var emojiTag: String = ""
    var isFavorite: Bool = false
    var fileSize: Int64 = 0
    var summary: String = ""
    var sourceTag: String = ""

    var id: String { identifier }

    /// 展示名：优先本地化名。
    var preferredName: String { displayNameLocalized.isEmpty ? displayName : displayNameLocalized }
}
