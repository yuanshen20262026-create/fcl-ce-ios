import Foundation

/// 版本链解析与资源准备（骨架：当前仅从本地缓存解析）。
/// T04 接入 DownloadService 后补齐网络拉取与资源校验。
final class VersionRepository {
    static let shared = VersionRepository()

    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    init() {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        self.decoder = dec
        self.encoder = enc
    }

    /// 解析版本继承链，合并库列表后返回最具象的版本元数据。
    func resolveChain(versionId: String) -> Result<GameVersionMeta, FclError> {
        let file = localManifestURL(for: versionId)
        guard let data = AtomicFile.readIfExists(from: file) else {
            return .failure(FclError.make("VERSION_NOT_CACHED", "版本 \(versionId) 尚未缓存"))
        }
        do {
            var meta = try decoder.decode(GameVersionMeta.self, from: data)
            if let parent = meta.parentVersionId, parent != versionId {
                switch resolveChain(versionId: parent) {
                case .success(let base):
                    meta.libraryKeys = Array(Set(base.libraryKeys + meta.libraryKeys))
                    if meta.entryClassName.isEmpty { meta.entryClassName = base.entryClassName }
                    if meta.assetIndexId.isEmpty { meta.assetIndexId = base.assetIndexId }
                case .failure:
                    break
                }
            }
            return .success(meta)
        } catch {
            return .failure(FclError.make("VERSION_PARSE_FAILED", "版本清单解析失败", underlying: error))
        }
    }

    /// 注册实例：创建实例目录。
    func register(profile: LauncherProfile) throws {
        let folder = Paths.profilesRoot.appendingPathComponent(profile.directoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        Logging.note("实例目录就绪：\(profile.title)")
    }

    /// TODO(T04): 按 libraryKeys 校验并补齐资源（SHA1 + 原子落盘）。
    func ensureAssets(profile: LauncherProfile) -> Result<Void, FclError> {
        _ = profile
        return .success(())
    }

    /// 将版本清单写入本地缓存（骨架写入接口，供 T04 下载后调用）。
    func cache(manifest: GameVersionMeta) throws {
        let data = try encoder.encode(manifest)
        try AtomicFile.write(data, to: localManifestURL(for: manifest.identifier))
    }

    func localManifestURL(for versionId: String) -> URL {
        Paths.versionsRoot.appendingPathComponent("\(versionId).json")
    }
}
