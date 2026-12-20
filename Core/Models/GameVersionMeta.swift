import Foundation

/// 版本元数据：描述一个可安装的游戏版本及其依赖资源。
/// 字段语义参考公开的 version_manifest 数据格式，但结构为 Swift 侧独立设计。
struct GameVersionMeta: Codable, Identifiable, Hashable {
    var identifier: String
    var releaseChannel: String
    var publishedAt: Date
    var libraryKeys: [String]
    var entryClassName: String
    var assetIndexId: String
    var parentVersionId: String?
    var jarChecksum: String?

    var id: String { identifier }
}
