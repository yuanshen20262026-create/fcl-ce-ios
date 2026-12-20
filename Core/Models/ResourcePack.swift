import Foundation

/// 资源包元数据（R-01~R-04）。
struct ResourcePack: Codable, Identifiable, Hashable {
    var identifier: String
    var fileName: String
    var displayName: String
    var versionLabel: String = ""
    var fileSize: Int64 = 0
    var isEnabled: Bool = true
    var isFavorite: Bool = false
    var sourceTag: String = ""

    var id: String { identifier }
}
