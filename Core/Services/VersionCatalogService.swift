import Foundation
import Combine

/// 版本清单服务：官方 → BMCL → 磁盘缓存三级回退，**不截断条目数**，保留每条目的 `url`。
/// 清单缓存落 `Paths.cacheRoot`；版本 JSON 候选地址由本服务统一生成（含 BMCL 备用路径）。
final class VersionCatalogService {
    static let shared = VersionCatalogService()

    /// 官方清单地址（v2 清单带 sha1 与 releaseTime）。
    static let officialManifestURL = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
    /// BMCL 镜像清单地址（BMCL 侧文件名不带 `_v2`）。
    static let bmclManifestURL = "https://bmclapi2.bangbang93.com/mc/game/version_manifest.json"
    /// BMCL 镜像主机（版本 JSON 同路径 / 备用路径共用）。
    static let bmclHost = "bmclapi2.bangbang93.com"
    /// 内存快照有效期（秒）：有效期内不重复拉取，点「刷新」用 `forceRefresh: true` 绕过。
    static let memoryCacheTTL: TimeInterval = 600

    private struct ManifestDraft: Decodable {
        struct EntryDraft: Decodable {
            let id: String
            let type: String?
            let url: String?
            let time: String?
            let releaseTime: String?
        }
        struct LatestDraft: Decodable {
            let release: String?
            let snapshot: String?
        }
        let versions: [EntryDraft]
        let latest: LatestDraft?
    }

    private let session: URLSession
    private let lock = NSLock()
    private let cacheFile: URL = Paths.cacheRoot.appendingPathComponent("version_catalog.json", isDirectory: false)
    private var lastSnapshot: VersionCatalogSnapshot?

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: configuration)
        self.lastSnapshot = nil
    }

    // MARK: - 清单加载（三级回退）

    /// 拉取完整清单。
    /// 顺序：内存快照（TTL 内）→ 官方 → BMCL → 磁盘缓存。
    /// 两源皆败时返回缓存快照（`source = .cache`，UI 必须标注「缓存」）；无缓存则返回具体失败原因。
    func loadCatalog(forceRefresh: Bool = false) async -> Result<VersionCatalogSnapshot, FclError> {
        if !forceRefresh, let cached = snapshotInMemory(),
           Date().timeIntervalSince(cached.fetchedAt) < Self.memoryCacheTTL {
            return .success(cached)
        }
        let remote = await fetchFromRemote()
        switch remote {
        case .success(let snapshot):
            storeSnapshot(snapshot)
            saveCache(snapshot)
            Logging.note("版本清单已更新：来源=\(snapshot.source.displayName) 条目=\(snapshot.entries.count)")
            return .success(snapshot)
        case .failure(let error):
            if let fallback = fallbackFromDiskCache() {
                Logging.note("版本清单两级源均失败，改用磁盘缓存（条目=\(fallback.entries.count)）")
                return .success(fallback)
            }
            if let memory = snapshotInMemory() {
                var marked = memory
                marked.source = .cache
                return .success(marked)
            }
            return .failure(error)
        }
    }

    /// 依次尝试官方与 BMCL 两个清单源。
    private func fetchFromRemote() async -> Result<VersionCatalogSnapshot, FclError> {
        let sources: [(String, VersionCatalogSource)] = [
            (Self.officialManifestURL, .official),
            (Self.bmclManifestURL, .bmcl)
        ]
        var failures: [String] = []
        for (urlString, source) in sources {
            switch await fetchManifest(urlString: urlString, source: source) {
            case .success(let snapshot):
                return .success(snapshot)
            case .failure(let error):
                failures.append("\(source.displayName)（\(error.reason)）")
            }
        }
        return .failure(FclError.make(
            "CATALOG_FETCH_FAILED",
            "版本清单拉取失败：\(failures.joined(separator: "；"))",
            suggestion: "请检查网络连接（官方与 BMCL 镜像均不可达），稍后点「刷新」重试"
        ))
    }

    private func fetchManifest(
        urlString: String,
        source: VersionCatalogSource
    ) async -> Result<VersionCatalogSnapshot, FclError> {
        guard let url = URL(string: urlString) else {
            return .failure(FclError.make("CATALOG_URL_INVALID", "版本清单地址无效"))
        }
        do {
            let (data, response) = try await session.data(from: url)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard statusCode == 200 else {
                return .failure(FclError.make("CATALOG_HTTP_ERROR", "HTTP \(statusCode)"))
            }
            let draft: ManifestDraft
            do {
                draft = try JSONDecoder().decode(ManifestDraft.self, from: data)
            } catch {
                return .failure(FclError.make(
                    "CATALOG_BAD_JSON",
                    "清单不是合法 JSON",
                    underlying: error
                ))
            }
            let entries = Self.entries(from: draft)
            guard !entries.isEmpty else {
                return .failure(FclError.make("CATALOG_EMPTY", "清单没有可用条目"))
            }
            return .success(VersionCatalogSnapshot(
                entries: entries,
                source: source,
                fetchedAt: Date(),
                latestRelease: draft.latest?.release,
                latestSnapshot: draft.latest?.snapshot
            ))
        } catch {
            return .failure(FclError.make(
                "CATALOG_NETWORK_ERROR",
                "网络请求失败：\(error.localizedDescription)",
                underlying: error
            ))
        }
    }

    /// 把清单草稿转成条目（保留 `url`，不截断，按 id 去重，保序）。
    private static func entries(from draft: ManifestDraft) -> [GameVersionEntry] {
        var seen = Set<String>()
        var result: [GameVersionEntry] = []
        for item in draft.versions {
            guard let url = item.url?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
                continue
            }
            guard !item.id.isEmpty, !seen.contains(item.id) else { continue }
            seen.insert(item.id)
            let rawDate = item.releaseTime ?? item.time ?? ""
            let publishedAt = DateFormatting.parseISO8601(rawDate) ?? Date(timeIntervalSince1970: 0)
            result.append(GameVersionEntry(
                identifier: item.id,
                channel: VersionFilterEngine.channel(fromType: item.type ?? ""),
                publishedAt: publishedAt,
                manifestURL: url
            ))
        }
        return result
    }

    // MARK: - 磁盘缓存

    /// 写入磁盘缓存（原子写，ISO 8601 日期）。
    func saveCache(_ snapshot: VersionCatalogSnapshot) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            try FileManager.default.createDirectory(
                at: Paths.cacheRoot,
                withIntermediateDirectories: true,
                attributes: nil
            )
            let data = try encoder.encode(snapshot)
            try AtomicFile.write(data, to: cacheFile)
        } catch {
            Logging.error("版本清单缓存写入失败：\(error.localizedDescription)")
        }
    }

    /// 读取磁盘缓存（无缓存或损坏返回 nil）。
    func loadCache() -> VersionCatalogSnapshot? {
        guard let data = AtomicFile.readIfExists(from: cacheFile) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(VersionCatalogSnapshot.self, from: data)
    }

    private func fallbackFromDiskCache() -> VersionCatalogSnapshot? {
        guard var cached = loadCache(), !cached.entries.isEmpty else { return nil }
        cached.source = .cache
        return cached
    }

    private func snapshotInMemory() -> VersionCatalogSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        return lastSnapshot
    }

    private func storeSnapshot(_ snapshot: VersionCatalogSnapshot) {
        lock.lock()
        lastSnapshot = snapshot
        lock.unlock()
    }

    // MARK: - 版本 JSON 候选地址

    /// 版本 JSON 候选地址（按尝试顺序）：条目 `url` → BMCL 同路径 → BMCL `/mc/game/<id>.json`。
    /// 恰好三条的原因见架构设计 R-03：BMCL 对 `/v1/packages/<sha>/<id>.json` 有两种已知口径。
    func versionJSONURLCandidates(entry: GameVersionEntry) -> [URL] {
        var urls: [URL] = []
        if let primary = URL(string: entry.manifestURL) {
            urls.append(primary)
            for mirrored in mirrorCandidates(for: primary) where !urls.contains(mirrored) {
                urls.append(mirrored)
            }
        }
        if let fallback = bmclGameJSONURL(versionId: entry.identifier), !urls.contains(fallback) {
            urls.append(fallback)
        }
        return urls
    }

    /// 只知道版本号（如继承链的父版本）时生成候选地址：优先用清单里查到的 `url`，否则走 BMCL 备用路径。
    func versionJSONURLCandidates(versionId: String) -> [URL] {
        if let entry = entry(for: versionId) {
            let candidates = versionJSONURLCandidates(entry: entry)
            if !candidates.isEmpty { return candidates }
        }
        var urls: [URL] = []
        if let fallback = bmclGameJSONURL(versionId: versionId) { urls.append(fallback) }
        return urls
    }

    /// 从当前快照（内存优先，其次磁盘缓存）里按版本号查条目。
    func entry(for versionId: String) -> GameVersionEntry? {
        let snapshot = snapshotInMemory() ?? loadCache()
        return snapshot?.entries.first(where: { $0.identifier == versionId })
    }

    /// BMCL 同路径镜像（仅换主机，路径保持不变）。
    private func mirrorCandidates(for original: URL) -> [URL] {
        guard var components = URLComponents(url: original, resolvingAgainstBaseURL: false) else { return [] }
        guard components.host != Self.bmclHost else { return [] }
        components.host = Self.bmclHost
        components.scheme = "https"
        guard let url = components.url else { return [] }
        return [url]
    }

    /// BMCL 的 `/mc/game/<id>.json` 备用路径（对 id 中的空格等字符做百分号转义）。
    private func bmclGameJSONURL(versionId: String) -> URL? {
        let escaped = versionId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? versionId
        return URL(string: "https://\(Self.bmclHost)/mc/game/\(escaped).json")
    }
}

/// 版本清单视图模型（下载页「游戏」标签与版本页共用唯一实例，避免两处状态不一致）。
/// 说明：刻意不加 `@MainActor`（工程内 `AppContainer` 在非隔离上下文构造，加注解会导致编译错误），
/// 所有跨 await 的 `@Published` 写入都包在 `MainActor.run` 里。
final class VersionCatalogStore: ObservableObject {
    /// 加载状态（含来源与条目数，便于展示「来源：BMCL / 缓存」）。
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded(source: VersionCatalogSource, count: Int)
        case failed(String)
    }

    @Published var state: LoadState = .idle
    @Published var filter: VersionFilter = .default
    @Published var keyword: String = ""
    @Published private(set) var entries: [GameVersionEntry] = []
    @Published private(set) var source: VersionCatalogSource = .official
    @Published private(set) var fetchedAt: Date?

    private var isLoading = false

    /// 当前过滤 + 关键词下的可见条目（按发布日期倒序）。
    func visibleEntries() -> [GameVersionEntry] {
        VersionFilterEngine.visibleEntries(filter: filter, keyword: keyword, from: entries)
    }

    /// 某个过滤位的勾选状态。
    func isFilterOn(_ tag: VersionTag) -> Bool {
        switch tag {
        case .release: return filter.contains(.release)
        case .snapshot: return filter.contains(.snapshot)
        case .old: return filter.contains(.old)
        case .aprilFools: return filter.contains(.aprilFools)
        }
    }

    /// 切换某个过滤位。
    func toggle(_ tag: VersionTag) {
        var next = filter
        switch tag {
        case .release: next.formSymmetricDifference(.release)
        case .snapshot: next.formSymmetricDifference(.snapshot)
        case .old: next.formSymmetricDifference(.old)
        case .aprilFools: next.formSymmetricDifference(.aprilFools)
        }
        filter = next
    }

    /// 重新加载清单（`force` 为 true 时绕过内存 TTL，用于「刷新」按钮）。
    func reload(force: Bool = false) async {
        if isLoading { return }
        isLoading = true
        state = .loading
        let result = await VersionCatalogService.shared.loadCatalog(forceRefresh: force)
        switch result {
        case .success(let snapshot):
            await MainActor.run {
                self.entries = snapshot.entries
                self.source = snapshot.source
                self.fetchedAt = snapshot.fetchedAt
                self.state = .loaded(source: snapshot.source, count: snapshot.entries.count)
                self.isLoading = false
            }
        case .failure(let error):
            await MainActor.run {
                self.state = .failed(error.reason)
                self.isLoading = false
            }
        }
    }

    /// 确保至少加载过一次（页面首次出现时调用；失败不清空已有条目）。
    func loadIfNeeded() async {
        if case .idle = state {
            await reload(force: false)
            return
        }
        if entries.isEmpty {
            await reload(force: false)
        }
    }
}
