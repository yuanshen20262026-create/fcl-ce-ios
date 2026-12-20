import Foundation

/// 模组方案：一组启用集合 + 还原点（M-08）。
struct ModPreset: Codable, Identifiable, Hashable {
    var identifier: String
    var presetName: String
    var enabledModIdentifiers: [String] = []
    var profileIdentifier: String = ""
    var createdAt: Date = Date()
    var snapshotIdentifier: String? = nil

    var id: String { identifier }
}
