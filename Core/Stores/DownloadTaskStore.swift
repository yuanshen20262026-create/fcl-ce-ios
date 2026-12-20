import Foundation
import Combine

/// 下载任务面板持久化与恢复（D-11/T-11）。
final class DownloadTaskStore: JSONStore<DownloadTask> {
    init() {
        super.init(location: Paths.downloadTasksIndex)
    }

    func list() -> [DownloadTask] { items }

    func upsert(_ task: DownloadTask) throws {
        if let index = items.firstIndex(where: { $0.identifier == task.id }) {
            items[index] = task
        } else {
            items.append(task)
        }
        try persist()
    }

    /// 恢复时把未完成（中断）任务重置为待处理。
    @discardableResult
    func recoverPending() -> [DownloadTask] {
        for index in items.indices where items[index].state == .running || items[index].state == .paused {
            items[index].state = .pending
        }
        try? persist()
        return items
    }

    func clearCompleted() throws {
        items.removeAll { $0.state == .completed || $0.state == .cancelled }
        try persist()
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.id == identifier }
        try persist()
    }
}
