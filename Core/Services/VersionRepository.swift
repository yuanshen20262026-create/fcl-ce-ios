import Foundation

/// 版本链解析与资源准备（Batch B：支持 libraryEntries 合并与安装前预检）。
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
        var visited = Set<String>()
        return resolveChain(versionId: versionId, visited: &visited)
    }

    private func resolveChain(versionId: String, visited: inout Set<String>) -> Result<GameVersionMeta, FclError> {
        guard !visited.contains(versionId) else {
            return .failure(FclError.make("VERSION_CYCLE", "版本继承链存在循环：\(versionId)"))
        }
        visited.insert(versionId)
        let file = localManifestURL(for: versionId)
        guard let data = AtomicFile.readIfExists(from: file) else {
            return .failure(FclError.make("VERSION_NOT_CACHED", "版本 \(versionId) 尚未缓存"))
        }
        do {
            var meta = try decoder.decode(GameVersionMeta.self, from: data)
            if let parent = meta.parentVersionId, parent != versionId {
                switch resolveChain(versionId: parent, visited: &visited) {
                case .success(let base):
                    meta = meta.merged(with: base)
                case .failure:
                    break
                }
            }
            return .success(meta)
        } catch {
            return .failure(FclError.make("VERSION_PARSE_FAILED", "版本清单解析失败", underlying: error))
        }
    }

    /// 检查版本的所有资源是否已落盘（V-08）。
    func assetsReady(for meta: GameVersionMeta) -> Bool {
        let jar = Paths.versionsRoot.appendingPathComponent("\(meta.identifier).jar")
        guard FileManager.default.fileExists(atPath: jar.path) else { return false }
        for entry in meta.libraryEntries {
            let target = Paths.librariesRoot.appendingPathComponent(entry.relativePath)
            if !FileManager.default.fileExists(atPath: target.path) { return false }
        }
        return true
    }

    /// 列出缺失的资源路径（V-08）。
    func missingAssets(for meta: GameVersionMeta) -> [String] {
        var missing: [String] = []
        let jar = Paths.versionsRoot.appendingPathComponent("\(meta.identifier).jar")
        if !FileManager.default.fileExists(atPath: jar.path) { missing.append("\(meta.identifier).jar") }
        for entry in meta.libraryEntries {
            let target = Paths.librariesRoot.appendingPathComponent(entry.relativePath)
            if !FileManager.default.fileExists(atPath: target.path) { missing.append(entry.relativePath) }
        }
        return missing
    }

    /// 注册实例：创建实例目录。
    func register(profile: LauncherProfile) throws {
        let folder = profile.runDirectory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        Logging.note("实例目录就绪：\(profile.title)")
    }

    func ensureAssets(profile: LauncherProfile) -> Result<Void, FclError> {
        guard case .success(let meta) = resolveChain(versionId: profile.minecraftVersion) else {
            return .failure(FclError.make("VERSION_UNAVAILABLE", "版本元数据不可用"))
        }
        let missing = missingAssets(for: meta)
        if missing.isEmpty { return .success(()) }
        return .failure(FclError.make(
            "ASSETS_INCOMPLETE",
            "缺少 \(missing.count) 项资源",
            suggestion: "请在下载中心补齐版本资源"
        ))
    }

    /// 将版本清单写入本地缓存。
    func cache(manifest: GameVersionMeta) throws {
        let data = try encoder.encode(manifest)
        try AtomicFile.write(data, to: localManifestURL(for: manifest.identifier))
    }

    func localManifestURL(for versionId: String) -> URL {
        Paths.versionsRoot.appendingPathComponent("\(versionId).json")
    }
}
