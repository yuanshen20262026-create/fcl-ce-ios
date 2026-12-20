import Foundation

/// 加载器安装协议分支（V-04/V-05/V-06）：Forge/Fabric/NeoForge/Quilt/LiteLoader/OptiFine。
/// 本批次实现端点选择 + 元数据合成骨架，实际脚本下载留待后续迭代。
final class LoaderInstallService {
    static let shared = LoaderInstallService()

    /// 各加载器的公开元数据端点模板（独立设计，仅存字符串）。
    private let endpoints: [LauncherProfile.LoaderFlavor: String] = [
        .fabric: "https://meta.fabricmc.net/v2/versions/loader/{version}",
        .quilt: "https://meta.quiltmc.org/v3/versions/loader/{version}",
        .forge: "https://maven.minecraftforge.net/net/minecraftforge/forge/{version}/maven-metadata.xml",
        .neoforge: "https://maven.neoforged.net/net/neoforged/neoforge/{version}/maven-metadata.xml",
        .liteLoader: "https://api.legacyfabric.net/api/versions/loader/{version}",
        .optiFine: "https://optifine.net/adloadx?f={version}"
    ]

    /// 依据目标版本选择 API 端点（V-05）。
    func selectEndpoint(versionId: String, flavor: LauncherProfile.LoaderFlavor) -> URL? {
        guard let template = endpoints[flavor] else { return nil }
        let filled = template.replacingOccurrences(of: "{version}", with: versionId)
        return URL(string: filled)
    }

    /// 应用加载器：合成后的版本元数据（骨架，返回带加载器标记的 meta）。
    func apply(flavor: LauncherProfile.LoaderFlavor, versionId: String) -> Result<GameVersionMeta, FclError> {
        guard selectEndpoint(versionId: versionId, flavor: flavor) != nil else {
            return .failure(FclError.make("LOADER_UNSUPPORTED", "暂不支持加载器：\(flavor.displayName)"))
        }
        // 骨架：构造一个带加载器标记的元数据占位；真实安装协议在后续批次补齐。
        let meta = GameVersionMeta(
            identifier: "\(versionId)-\(flavor.rawValue)",
            releaseChannel: "loader",
            publishedAt: Date(),
            libraryKeys: [],
            entryClassName: "",
            assetIndexId: "",
            parentVersionId: versionId,
            jarChecksum: nil
        )
        Logging.note("加载器分支已选择：\(flavor.displayName) @ \(versionId)")
        return .success(meta)
    }
}
