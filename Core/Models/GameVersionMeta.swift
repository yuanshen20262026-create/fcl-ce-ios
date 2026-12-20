import Foundation

/// 单个依赖库条目（独立设计，字段语义参考公开 version_manifest 数据格式）。
struct LibraryEntry: Codable, Identifiable, Hashable {
    var coordinate: String
    var relativePath: String
    var downloadURL: String? = nil
    var sha1: String? = nil
    var size: Int64? = nil
    var id: String { coordinate }
}

/// 版本元数据：描述一个可安装的游戏版本及其依赖资源。
struct GameVersionMeta: Codable, Identifiable, Hashable {
    var identifier: String
    var releaseChannel: String
    var publishedAt: Date
    var libraryKeys: [String]
    var entryClassName: String
    var assetIndexId: String
    var parentVersionId: String? = nil
    var jarChecksum: String? = nil

    // Batch A 增量字段
    var libraryEntries: [LibraryEntry] = []
    var assetIndexUrl: String? = nil
    var clientDownloadURL: String? = nil

    var id: String { identifier }

    /// 合并父版本的依赖闭包（用于版本链解析）。
    func merged(with parent: GameVersionMeta) -> GameVersionMeta {
        var result = self
        let allKeys = Set(parent.libraryKeys).union(libraryKeys)
        result.libraryKeys = Array(allKeys).sorted()
        let allEntries = Dictionary(
            (parent.libraryEntries + libraryEntries).map { ($0.coordinate, $0) },
            uniquingKeysWith: { current, _ in current }
        )
        result.libraryEntries = allEntries.values.sorted { $0.coordinate < $1.coordinate }
        if result.entryClassName.isEmpty { result.entryClassName = parent.entryClassName }
        if result.assetIndexId.isEmpty { result.assetIndexId = parent.assetIndexId }
        if result.assetIndexUrl == nil { result.assetIndexUrl = parent.assetIndexUrl }
        return result
    }
}
