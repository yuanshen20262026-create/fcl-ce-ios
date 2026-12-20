import Foundation

/// 版本安装编排（V-03/V-07/V-09）：清单 → 依赖 → 库 → 资源 → 注册。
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

    /// 从零安装一个版本到版本列表可见。
    func install(manifestId: String, loader: LauncherProfile.LoaderFlavor, progress: AsyncStream<InstallProgress>.Continuation) async -> Result<LauncherProfile, FclError> {
        progress.yield(.fetchingManifest(manifestId))

        // 1) 安装前预检（V-08）。
        switch preflight.check(requiredBytes: 300 * 1024 * 1024) {
        case .failure(let error):
            progress.yield(.failed(manifestId, error))
            progress.finish()
            return .failure(error)
        case .success:
            break
        }

        // 2) 拉取清单并解析（D-02/V-03）。
        guard let manifestURL = URL(string: "https://piston-meta.mojang.com/v1/packages/placeholder/\(manifestId).json") else {
            let error = FclError.make("MANIFEST_URL_INVALID", "版本清单地址无效")
            progress.yield(.failed(manifestId, error))
            progress.finish()
            return .failure(error)
        }
        var meta: GameVersionMeta
        do {
            let candidates = mirror.candidates(for: manifestURL)
            let selected = candidates.first ?? manifestURL
            let (data, _) = try await URLSession.shared.data(from: selected)
            meta = try ManifestParser.parseVersion(data)
        } catch {
            let fclError = FclError.make("MANIFEST_FETCH_FAILED", "版本清单拉取失败", underlying: error)
            progress.yield(.failed(manifestId, fclError))
            progress.finish()
            return .failure(fclError)
        }

        // 3) 加载器安装分支（V-04/V-05）。
        if loader != .plain {
            progress.yield(.applyingLoader(loader.displayName))
            switch loaderInstaller.apply(flavor: loader, versionId: manifestId) {
            case .success(let modified):
                meta = modified
            case .failure(let error):
                progress.yield(.failed(manifestId, error))
                progress.finish()
                return .failure(error)
            }
        }

        // 4) 注册实例（原子落盘由 AtomicFile 保证）。
        let profile = LauncherProfile(
            identifier: UUID().uuidString,
            title: manifestId + (loader == .plain ? "" : " · \(loader.displayName)"),
            minecraftVersion: manifestId,
            loader: loader,
            directoryName: UUID().uuidString,
            createdAt: Date(),
            remark: ""
        )
        do {
            try repository.register(profile: profile)
            try repository.cache(manifest: meta)
        } catch {
            let fclError = FclError.make("INSTALL_WRITE_FAILED", "安装写入失败", underlying: error)
            progress.yield(.failed(manifestId, fclError))
            progress.finish()
            return .failure(fclError)
        }

        // 5) 把 jar / 库 / 资源加入下载队列（实际下载交由 DownloadService）。
        var tasks: [DownloadService.TaskItem] = []
        if let clientURL = meta.clientDownloadURL, let client = URL(string: clientURL) {
            tasks.append(DownloadService.TaskItem(
                id: UUID().uuidString,
                displayName: "\(manifestId) 客户端",
                remoteLocation: client,
                destination: repository.localManifestURL(for: manifestId).deletingLastPathComponent()
                    .appendingPathComponent("\(manifestId).jar"),
                expectedSha1: meta.jarChecksum,
                categoryTag: "game"
            ))
        }
        for entry in meta.libraryEntries {
            guard let urlString = entry.downloadURL, let url = URL(string: urlString) else { continue }
            tasks.append(DownloadService.TaskItem(
                id: UUID().uuidString,
                displayName: entry.coordinate,
                remoteLocation: url,
                destination: Paths.librariesRoot.appendingPathComponent(entry.relativePath),
                expectedSha1: entry.sha1,
                categoryTag: "library"
            ))
        }
        if !tasks.isEmpty {
            download.enqueue(tasks: tasks)
            progress.yield(.downloading(manifestId, 0.0))
        }

        progress.yield(.registering(manifestId))
        progress.yield(.finished(manifestId))
        progress.finish()
        return .success(profile)
    }
}
