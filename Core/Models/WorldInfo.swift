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

    var id: String { identifier }
}
