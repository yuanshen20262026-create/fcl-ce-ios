import Foundation

/// 版本安装编排（V-03/V-04/V-07/V-09；v0.4.0 用清单条目的真实 `url` 安装任意版本）。
/// 流程：预检 → 版本 JSON（含继承链父版本）→ 加载器 → 注册实例 + 缓存元数据 → jar / 库入队。
/// 诚实边界：本版仍不能进游戏；非「原版」加载器只合成元数据（真实安装器 P1）。
final class VersionInstallService {
    /// 安装进度事件。
    enum InstallProgress {
        case fetchingManifest(String)
        case applyingLoader(String)
        case downloading(String, Double)
        case verified(String)
        case registering(String)
        case finished(String)
        case failed(String, FclError)
    }

    private let mirror = DownloadMirrorService.shared
    private let loaderInstaller = LoaderInstallService.shared
    private let preflight = InstallPreflightService.shared
    private let repository = VersionRepository.shared
    private let download = DownloadService.shared
    private let catalog = VersionCatalogService.shared

    /// 用清单条目安装（版本 JSON 一律取条目的 `url`，不再有任何写死的占位地址）。
    func install(
        entry: GameVersionEntry,
        loader: LauncherProfile.LoaderFlavor,
        progress: AsyncStream<InstallProgress>.Continuation
    ) async -> Result<LauncherProfile, FclError> {
        let versionId = entry.identifier
        progress.yield(.fetchingManifest(versionId))

        // 1) 安装前预检（V-08）：磁盘不足直接拦下并给原因。
        switch preflight.check(requiredBytes: 300 * 1024 * 1024) {
        case .failure(let error):
            progress.yield(.failed(versionId, error))
            progress.finish()
            return .failure(error)
        case .success:
            break
        }

        let layout = MinecraftDirectoryLayout.defaultLayout

        // 2) 版本 JSON（失败按镜像候选逐个回退）。
        let rootMeta: GameVersionMeta
        switch await fetchVersionMeta(
            versionId: versionId,
            candidates: catalog.versionJSONURLCandidates(entry: entry),
            layout: layout
        ) {
        case .failure(let error):
            progress.yield(.failed(versionId, error))
            progress.finish()
            return .failure(error)
        case .success(let meta):
            rootMeta = meta
        }

        // 3) 继承链：父版本 JSON 也要落盘，供 resolveChain 合并。
        var meta = rootMeta
        var parentMeta: GameVersionMeta?
        if let parentId = rootMeta.parentVersionId, !parentId.isEmpty, parentId != versionId {
            switch await fetchVersionMeta(
                versionId: parentId,
                candidates: catalog.versionJSONURLCandidates(versionId: parentId),
                layout: layout
            ) {
            case .failure(let error):
                progress.yield(.failed(versionId, error))
                progress.finish()
                return .failure(error)
            case .success(let parent):
                parentMeta = parent
                meta = rootMeta.merged(with: parent)
            }
        }

        // 4) 加载器（非原版只合成元数据，真实安装器见 P1）。
        if loader != .plain {
            progress.yield(.applyingLoader(loader.displayName))
            switch loaderInstaller.apply(flavor: loader, versionId: versionId) {
            case .success(let modified):
                meta = modified
            case .failure(let error):
                progress.yield(.failed(versionId, error))
                progress.finish()
                return .failure(error)
            }
        }

        // 5) 注册实例 + 缓存元数据（原子落盘由 AtomicFile 保证）。
        let profile = LauncherProfile(
            identifier: UUID().uuidString,
            title: versionId + (loader == .plain ? "" : " · \(loader.displayName)"),
            minecraftVersion: versionId,
            loader: loader,
            directoryName: UUID().uuidString,
            createdAt: Date(),
            remark: ""
        )
        do {
            try repository.register(profile: profile)
            try repository.cache(manifest: meta)
            if let parentMeta {
                try repository.cache(manifest: parentMeta)
            }
        } catch {
            let fclError = FclError.make("INSTALL_WRITE_FAILED", "安装写入失败", underlying: error)
            progress.yield(.failed(versionId, fclError))
            progress.finish()
            return .failure(fclError)
        }

        // 6) jar / 库入队（目的地一律来自 `.minecraft` 布局，带镜像候选）。
        var tasks: [DownloadService.TaskItem] = []
        if let clientURL = meta.clientDownloadURL, let client = URL(string: clientURL) {
            tasks.append(DownloadService.TaskItem(
                id: "jar-\(versionId)",
                displayName: "\(versionId) 客户端",
                remoteLocation: client,
                destination: layout.versionJarURL(versionId),
                expectedSha1: meta.jarChecksum,
                categoryTag: "game",
                mirrorLocations: Array(mirror.candidates(for: client).dropFirst())
            ))
        }
        for entry in meta.libraryEntries {
            guard let urlString = entry.downloadURL, let url = URL(string: urlString) else { continue }
            tasks.append(DownloadService.TaskItem(
                id: "lib-\(versionId)-\(entry.relativePath)",
                displayName: entry.coordinate,
                remoteLocation: url,
                destination: layout.libraryJarURL(entry.relativePath),
                expectedSha1: entry.sha1,
                categoryTag: "library",
                mirrorLocations: Array(mirror.candidates(for: url).dropFirst())
            ))
        }
        if !tasks.isEmpty {
            download.enqueue(tasks: tasks)
            progress.yield(.downloading(versionId, 0.0))
        }

        progress.yield(.registering(versionId))
        progress.yield(.finished(versionId))
        progress.finish()
        return .success(profile)
    }

    /// 只有版本号时的入口（兼容既有调用点）：先查清单快照拿到真实 `url`。
    func install(
        manifestId: String,
        loader: LauncherProfile.LoaderFlavor,
        progress: AsyncStream<InstallProgress>.Continuation
    ) async -> Result<LauncherProfile, FclError> {
        _ = await catalog.loadCatalog(forceRefresh: false)
        let entry = catalog.entry(for: manifestId) ?? GameVersionEntry(
            identifier: manifestId,
            channel: .unknown,
            publishedAt: Date(),
            manifestURL: ""
        )
        return await install(entry: entry, loader: loader, progress: progress)
    }

    // MARK: - 版本 JSON 拉取与落盘

    /// 按候选地址依次尝试拉取版本 JSON；成功后落盘到 `versions/<id>/<id>.json`。
    private func fetchVersionMeta(
        versionId: String,
        candidates: [URL],
        layout: MinecraftDirectoryLayout
    ) async -> Result<GameVersionMeta, FclError> {
        guard !candidates.isEmpty else {
            return .failure(FclError.make(
                "MANIFEST_URL_INVALID",
                "版本 \(versionId) 没有可用的版本 JSON 地址",
                suggestion: "请先在下载页刷新版本清单，再重试安装"
            ))
        }
        var failures: [String] = []
        for url in candidates {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard statusCode == 200 else {
                    failures.append("\(url.host ?? "?"):\(url.path) → HTTP \(statusCode)")
                    continue
                }
                let meta: GameVersionMeta
                do {
                    meta = try ManifestParser.parseVersion(data)
                } catch {
                    failures.append("\(url.host ?? "?"):\(url.path) → 解析失败")
                    continue
                }
                let target = layout.versionJsonURL(versionId)
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(),
                    withIntermediateDirectories: true,
                    attributes: nil
                )
                try AtomicFile.write(data, to: target)
                return .success(meta)
            } catch {
                failures.append("\(url.host ?? "?"):\(url.path) → \(error.localizedDescription)")
            }
        }
        return .failure(FclError.make(
            "MANIFEST_FETCH_FAILED",
            "版本 \(versionId) 的版本 JSON 拉取失败：\(failures.joined(separator: "；"))",
            suggestion: "请检查网络，或稍后重试（官方与 BMCL 候选地址均不可用）"
        ))
    }
}
