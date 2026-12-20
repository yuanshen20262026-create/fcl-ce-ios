import Foundation

/// 候选 URL + 回退 + 重试 + 测速缓存 TTL（D-03/D-05/D-06/D-07/D-08）。
final class DownloadMirrorService {
    static let shared = DownloadMirrorService()

    private struct SpeedCache {
        let host: String
        let bytesPerSecond: Double
        let recordedAt: Date
    }

    private let cacheQueue = DispatchQueue(label: "com.fclce.mirror.cache")
    private var speedCache: [String: SpeedCache] = [:]
    private let ttlSeconds: TimeInterval = 600

    /// 生成有序候选 URL：官方 → 镜像 → BMCL（按偏好）。
    func candidates(for original: URL) -> [URL] {
        guard let scheme = original.scheme, let host = original.host else { return [original] }
        let path = original.path
        var result: [URL] = [original]
        let mirrorTemplates = [
            "https://cdn.jsdelivr.net/gh/fclce/mirror@main\(path)",
            "https://bmclapi2.bangbang93.com\(path)"
        ]
        for template in mirrorTemplates {
            if let url = URL(string: template), url.host != host {
                result.append(url)
            }
        }
        return result
    }

    /// 按测速结果排序候选（D-07）。
    func selectFastest(_ urls: [URL]) -> [URL] {
        urls.sorted { lhs, rhs in
            speedScore(lhs.host ?? "") > speedScore(rhs.host ?? "")
        }
    }

    /// 记录测速结果（D-08）。
    func cacheResult(host: String, bytesPerSecond: Double) {
        cacheQueue.sync {
            speedCache[host] = SpeedCache(host: host, bytesPerSecond: bytesPerSecond, recordedAt: Date())
        }
    }

    /// 清理过期缓存。
    func purgeExpired() {
        cacheQueue.sync {
            let now = Date()
            speedCache = speedCache.filter { now.timeIntervalSince($0.value.recordedAt) < ttlSeconds }
        }
    }

    private func speedScore(_ host: String) -> Double {
        guard let cached = cacheQueue.sync(execute: { speedCache[host] }) else { return 0 }
        let age = Date().timeIntervalSince(cached.recordedAt)
        return age < ttlSeconds ? cached.bytesPerSecond : 0
    }
}
