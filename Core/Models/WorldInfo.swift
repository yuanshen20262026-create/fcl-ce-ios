import Foundation

/// 世界存档元数据（独立设计）。
struct WorldInfo: Codable, Identifiable, Hashable {
    var identifier: String
    var worldName: String
    var folderName: String
    var minecraftVersion: String
    var lastOpenedAt: Date
    var byteSize: Int64

    // Batch A 增量字段
    var backupCount: Int = 0
    var isSnapshotPending: Bool = false
    var difficulty: String = "normal"

    // v0.3.1 增量字段（可选：旧 worlds.json 缺字段仍可解码）
    /// 来源标记：「扫描」（来自 saves 目录扫描）或「索引」（仅索引保留条目）。
    var sourceTag: String? = nil
    /// 世界名来源：「level.dat」或「目录名」。
    var nameSource: String? = nil

    var id: String { identifier }

    var sourceDisplayName: String { sourceTag ?? "索引" }
    var nameSourceDisplayName: String { nameSource ?? "未知" }
}
