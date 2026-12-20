import Foundation

/// 下载任务状态（独立设计）。
enum DownloadState: String, Codable, CaseIterable, Hashable {
    case pending
    case running
    case paused
    case completed
    case failed
    case cancelled
}

/// 下载任务实体（D-02/D-03/D-06/D-10）。
struct DownloadTask: Codable, Identifiable, Hashable {
    var identifier: String
    var displayName: String
    var candidateLocations: [URL]
    var destination: URL
    var expectedSha1: String? = nil
    var resumeOffset: Int64 = 0
    var retryCount: Int = 0
    var state: DownloadState = .pending
    var sourceTag: String = ""
    var totalBytes: Int64 = 0
    var receivedBytes: Int64 = 0
    var createdAt: Date = Date()
    var categoryTag: String = ""

    var id: String { identifier }

    /// 当前重试是否仍在允许次数内。
    func canRetry(limit: Int) -> Bool { retryCount < limit }
}
