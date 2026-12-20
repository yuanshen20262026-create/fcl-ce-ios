import Foundation

/// 光影包元数据（SH-01~SH-03）。
struct ShaderPack: Codable, Identifiable, Hashable {
    var identifier: String
    var fileName: String
    var displayName: String
    var sourceTag: String = ""
    var isEnabled: Bool = false
    var fileSize: Int64 = 0
    var compatibilityNote: String = ""

    var id: String { identifier }
}
