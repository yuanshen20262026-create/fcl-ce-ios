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

    var id: String { identifier }
}
