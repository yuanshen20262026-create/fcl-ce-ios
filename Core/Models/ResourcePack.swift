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

    // v0.3.2 扫描增量字段（可选：旧 resourcepacks.json 缺字段仍可解码）
    /// `pack.mcmeta` 的 pack_format（解析失败为 nil）。
    var packFormat: Int? = nil
    /// `pack.mcmeta` 的 description 文本。
    var packDescription: String? = nil
    /// 是否目录形式资源包（zip 为 false，未知为 nil）。
    var isDirectory: Bool? = nil
    /// 图标 / 资源目录提示（仅标注，不解析图像）。
    var iconNote: String? = nil
    /// 扫描备注（如缺 pack.mcmeta 的原因）。
    var scanNote: String? = nil

    var id: String { identifier }
}
