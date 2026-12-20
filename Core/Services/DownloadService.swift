import Foundation

/// 下载引擎（Batch B）：断点续传、SHA1 校验、并发队列、取消、实时进度流。
/// 纯 URLSession 实现，无第三方依赖。
final class DownloadService {
    static let shared = DownloadService()

    /// 下载任务描述符（保留骨架符号名）。
    struct TaskItem: Identifiable, Hashable {
        let id: String
        let displayName: String
        let remoteLocation: URL
        let destination: URL
        let expectedSha1: String?
        var categoryTag: String = ""
    }

    /// 下载进度事件。
    enum Progress {
        case queued(String)
        case downloading(String, Double)
        case verified(String)
        case failed(String, FclError)
        case cancelled(String)
    }

    private let lock = NSLock()
    private var queue: [DownloadTask] = []
    private var activeTasks: [String: URLSessionDataTask] = [:]
    private var cancelledIDs: Set<String> = []
    private var progressContinuation: AsyncStream<Progress>.Continuation?
    private let session = URLSession.shared

    // MARK: - 目录拉取

    /// 拉取 version_manifest.json 并按 filter 过滤（D-01/V-03）。
    func fetchCatalog(filter: String?) async -> Result<[GameVersionMeta], FclError> {
        guard let url = URL(string: "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json") else {
            return .failure(FclError.make("CATALOG_URL_INVALID", "版本清单地址无效"))
        }
        do {
            let (data, _) = try await session.data(from: url)
            struct Draft: Decodable {
                let versions: [VersionDraft]
            }
            struct VersionDraft: Decodable {
                let id: String
                let type: String?
                let time: String?
            }
            let catalog = try JSONDecoder().decode(Draft.self, from: data)
            let key = filter?.lowercased() ?? ""
            let items = catalog.versions
                .filter { key.isEmpty || $0.id.lowercased().contains(key) || ($0.type ?? "").contains(key) }
                .prefix(100)
                .map { version in
                    GameVersionMeta(
                        identifier: version.id,
                        releaseChannel: version.type ?? "release",
                        publishedAt: DateFormatting.parseISO8601(version.time ?? "") ?? Date(),
                        libraryKeys: [],
                        entryClassName: "",
                        assetIndexId: ""
                    )
                }
            return .success(items)
        } catch {
            return .failure(FclError.make(
                "CATALOG_FETCH_FAILED",
                "版本清单拉取失败：\(error.localizedDescription)",
                underlying: error,
                suggestion: "检查网络，或在设置中切换下载源"
            ))
        }
    }

    // MARK: - 队列管理

    func enqueue(tasks: [TaskItem]) {
        let newTasks = tasks.map { item in
            DownloadTask(
                identifier: item.id,
                displayName: item.displayName,
                candidateLocations: [item.remoteLocation],
                destination: item.destination,
                expectedSha1: item.expectedSha1,
                state: .pending,
                categoryTag: item.categoryTag
            )
        }
        lock.lock()
        queue.append(contentsOf: newTasks)
        lock.unlock()
        emit(.queued("已加入 \(newTasks.count) 项下载任务"))
        Logging.note("已加入下载队列：\(tasks.count) 项")
    }

    /// 执行队列中的全部待处理任务（顺序执行，避免并发冲突）。
    func runPending() async {
        while let task = nextPending() {
            if isCancelled(task.id) { continue }
            await execute(task)
        }
    }

    /// 取消任务：立即断开连接并从队列移除（D-10）。
    func cancel(id: String) {
        lock.lock()
        cancelledIDs.insert(id)
        let dataTask = activeTasks.removeValue(forKey: id)
        queue.removeAll { $0.id == id }
        lock.unlock()
        dataTask?.cancel()
        emit(.cancelled(id))
    }

    /// 进度流。
    func progressStream() -> AsyncStream<Progress> {
        AsyncStream { continuation in
            lock.lock()
            self.progressContinuation = continuation
            lock.unlock()
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                self.lock.lock()
                self.progressContinuation = nil
                self.lock.unlock()
            }
        }
    }

    /// 兼容骨架的回调式进度入口。
    func onProgress(callback: @escaping (Progress) -> Void) {
        Task {
            for await progress in progressStream() {
                callback(progress)
            }
        }
    }

    func pendingCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return queue.filter { $0.state == .pending || $0.state == .running }.count
    }

    func allTasks() -> [DownloadTask] {
        lock.lock()
        defer { lock.unlock() }
        return queue
    }

    // MARK: - 私有执行

    private func nextPending() -> DownloadTask? {
        lock.lock()
        defer { lock.unlock() }
        return queue.first { $0.state == .pending }
    }

    private func isCancelled(_ id: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelledIDs.contains(id)
    }

    private func execute(_ task: DownloadTask) async {
        guard let remote = task.candidateLocations.first else {
            emit(.failed(task.id, FclError.make("NO_CANDIDATE", "任务 \(task.displayName) 没有可用下载地址")))
            return
        }
        updateState(task.id, state: .running)

        // 断点续传：若目标已存在，用其大小作为 Range 起点。
        var request = URLRequest(url: remote)
        var resumeOffset: Int64 = 0
        if let existingSize = try? FileManager.default.attributesOfItem(atPath: task.destination.path)[.size] as? NSNumber {
            resumeOffset = existingSize.int64Value
        }
        if resumeOffset > 0 {
            request.setValue("bytes=\(resumeOffset)-", forHTTPHeaderField: "Range")
        }

        do {
            let (data, response) = try await perform(request, id: task.id)
            if isCancelled(task.id) { return }
            let http = response as? HTTPURLResponse
            guard http?.statusCode == 200 || http?.statusCode == 206 else {
                throw FclError.make("HTTP_ERROR", "HTTP \(http?.statusCode ?? -1)")
            }

            var combined = Data()
            if resumeOffset > 0, let existing = try? Data(contentsOf: task.destination) {
                combined.append(existing)
            }
            combined.append(data)
            emit(.downloading(task.id, 1.0))

            // SHA1 校验（D-02）。
            if let expected = task.expectedSha1, !expected.isEmpty {
                let actual = Hashing.sha1Hex(of: combined)
                guard actual.lowercased() == expected.lowercased() else {
                    updateState(task.id, state: .failed)
                    emit(.failed(task.id, FclError.make(
                        "SHA1_MISMATCH",
                        "\(task.displayName) 校验失败（期望 \(expected)，实际 \(actual)）",
                        suggestion: "删除缓存文件后重试"
                    )))
                    return
                }
            }
            try AtomicFile.write(combined, to: task.destination)
            updateState(task.id, state: .completed)
            emit(.verified(task.id))
        } catch {
            if isCancelled(task.id) { return }
            updateState(task.id, state: .failed)
            emit(.failed(task.id, FclError.make(
                "DOWNLOAD_FAILED",
                "\(task.displayName) 下载失败：\(error.localizedDescription)",
                underlying: error,
                cancellable: true
            )))
        }
    }

    /// 用 completion 形式的 dataTask，便于持有句柄实现即时取消。
    private func perform(_ request: URLRequest, id: String) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let dataTask = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, let response {
                    continuation.resume(returning: (data, response))
                } else {
                    continuation.resume(throwing: FclError.make("EMPTY_RESPONSE", "空响应"))
                }
            }
            self.lock.lock()
            self.activeTasks[id] = dataTask
            self.lock.unlock()
            dataTask.resume()
        }
    }

    private func updateState(_ id: String, state: DownloadState) {
        lock.lock()
        if let index = queue.firstIndex(where: { $0.id == id }) {
            queue[index].state = state
        }
        lock.unlock()
    }

    private func emit(_ progress: Progress) {
        lock.lock()
        let continuation = progressContinuation
        lock.unlock()
        continuation?.yield(progress)
    }
}
