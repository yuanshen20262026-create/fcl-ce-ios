import Foundation

/// 下载引擎骨架。
/// TODO(T04): 实现断点续传、SHA1 校验、并发队列与进度流。
final class DownloadService {
    static let shared = DownloadService()

    struct TaskItem: Identifiable, Hashable {
        let id: String
        let displayName: String
        let remoteLocation: URL
        let destination: URL
        let expectedSha1: String?
    }

    enum Progress {
        case queued(String)
        case downloading(String, Double)
        case verified(String)
        case failed(String, FclError)
    }

    private var queue: [TaskItem] = []

    /// TODO(T04): 拉取 version_manifest.json / 第三方仓库目录并按 filter 过滤。
    func fetchCatalog(filter: String?) async -> Result<[GameVersionMeta], FclError> {
        _ = filter
        return .success([])
    }

    func enqueue(tasks: [TaskItem]) {
        queue.append(contentsOf: tasks)
        Logging.note("已加入下载队列：\(tasks.count) 项")
    }

    /// TODO(T04): 用 AsyncStream 推送每个任务的实时进度。
    func onProgress(callback: @escaping (Progress) -> Void) {
        callback(.queued("下载引擎尚未集成（T04）"))
    }

    func pendingCount() -> Int { queue.count }
}
