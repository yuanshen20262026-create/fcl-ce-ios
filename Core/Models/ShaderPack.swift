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

    // v0.3.2 扫描增量字段（可选：旧 shaderpacks.json 缺字段仍可解码）
    /// 是否目录形式光影包（zip 为 false，未知为 nil）。
    var isDirectory: Bool? = nil
    /// 从 `shaders/lang/*.lang` 的 `profile.*` 读到的展示名。
    var profileName: String? = nil
    /// 识别到的特性（如 "iris" / "optifine"）。
    var shaderFeatures: [String]? = nil
    /// 扫描备注（是否发现 shaders 目录等）。
    var scanNote: String? = nil

    var id: String { identifier }
}
