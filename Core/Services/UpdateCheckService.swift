import Foundation

/// 更新检查（D4 决策）：只产出提示与文档链接，不做应用内更新（D-04/S-01/T-13）。
/// 本类只负责网络请求、超时预算、日志与结果组装；镜像策略/平台过滤/版本比较全部在
/// 纯函数层 `UpdateCheckPolicy`（可脱离网络单测）。
final class UpdateCheckService {
    /// 单例（与项目其它 Service 一致）。
    static let shared = UpdateCheckService()
    private init() {}

    /// 更新提示模型（四态 UI 的数据来源）。
    struct UpdateNotice: Identifiable, Hashable {
        var identifier: String = "notice"
        var currentVersion: String = "0.0.0"
        var currentVersionCode: Int? = nil
        var latestVersion: String = "0.0.0"
        var latestVersionCode: Int? = nil
        var title: String = ""
        var message: String = ""
        var documentURL: String = "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"
        var ipaURL: String? = nil
        var isUpdateAvailable: Bool = false
        var releaseDate: String? = nil
        var checkedAt: Date? = nil

        var id: String { identifier }
    }

    /// 侧载文档地址（D4）。
    let distributionDocumentURL = "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"

    /// 规范版本表地址（第 3 候选）。
    let versionMapURL = UpdateCheckPolicy.canonicalVersionMapURL

    /// 单候选超时（秒）。
    private let perCandidateTimeout: TimeInterval = 6.0
    /// 全部候选的总时间预算（秒）。
    private let totalBudget: TimeInterval = 15.0

    /// 一次成功拉取的版本表。
    private struct VersionMapFetch {
        var entries: [RemoteVersionEntry]
        var mirror: URL
    }

    /// 检查更新：依次尝试镜像，失败诚实返回 `UPDATE_CHECK_FAILED`（绝不假装「已是最新」）。
    /// - Parameters:
    ///   - currentVersion: 当前版本名（默认 nil 时从 `Bundle.main` 读取 `CFBundleShortVersionString`）。
    ///   - build: 当前 build 号（默认 nil 时从 `Bundle.main` 读取 `CFBundleVersion`）。
    /// - Returns: 成功时返回四态判定所需的 `UpdateNotice`；全部镜像失败/超预算时返回失败。
    func check(currentVersion: String? = nil, build: String? = nil) async -> Result<UpdateNotice, FclError> {
        let prefersChinese = UpdateCheckPolicy.prefersChinese()
        let versionInfo: (shortVersion: String, build: Int, isFallback: Bool)
        if let injectedVersion = currentVersion, !injectedVersion.isEmpty {
            let injectedBuild = build.flatMap { Int($0) } ?? 1
            versionInfo = (injectedVersion, injectedBuild, false)
        } else {
            versionInfo = UpdateCheckPolicy.readAppVersion(bundle: .main)
        }

        let fetchResult = await fetchVersionMap(prefersChinese: prefersChinese)
        switch fetchResult {
        case .failure(let error):
            Logging.error("更新检查失败（\(error.code)）：\(error.reason)")
            return .failure(error)
        case .success(let fetch):
            let notice = evaluate(
                entries: fetch.entries,
                mirror: fetch.mirror,
                current: versionInfo,
                prefersChinese: prefersChinese
            )
            Logging.structured("更新检查完成", fields: [
                "mirror": fetch.mirror.host ?? "未知",
                "current": notice.currentVersion,
                "latest": notice.latestVersion,
                "updateAvailable": "\(notice.isUpdateAvailable)",
                "entryCount": "\(fetch.entries.count)"
            ])
            return .success(notice)
        }
    }

    // MARK: - 网络拉取（镜像回退 + 6s/候选、15s 总预算）

    private func fetchVersionMap(prefersChinese: Bool) async -> Result<VersionMapFetch, FclError> {
        let candidates = UpdateCheckPolicy.mirrorURLs(prefersChinese: prefersChinese)
        let deadline = Date().addingTimeInterval(totalBudget)
        var failureSummaries: [String] = []

        for candidate in candidates {
            let host = candidate.host ?? candidate.absoluteString
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 {
                failureSummaries.append("\(host)：已超出 \(Int(totalBudget))s 总预算，未尝试")
                Logging.structured("更新检查跳过候选（超出总预算）", fields: ["mirror": host])
                break
            }
            let timeout = min(perCandidateTimeout, remaining)
            var request = URLRequest(url: candidate)
            request.timeoutInterval = timeout
            request.cachePolicy = .reloadIgnoringLocalCacheData

            let startedAt = Date()
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                let elapsed = Date().timeIntervalSince(startedAt)
                guard let http = response as? HTTPURLResponse else {
                    let reason = "响应不是 HTTPURLResponse"
                    failureSummaries.append("\(host)：\(reason)")
                    Logging.structured("更新检查镜像失败", fields: [
                        "mirror": host,
                        "reason": reason,
                        "elapsed": String(format: "%.2fs", elapsed)
                    ])
                    continue
                }
                guard (200..<300).contains(http.statusCode) else {
                    let reason = "HTTP \(http.statusCode)"
                    failureSummaries.append("\(host)：\(reason)")
                    Logging.structured("更新检查镜像失败", fields: [
                        "mirror": host,
                        "reason": reason,
                        "elapsed": String(format: "%.2fs", elapsed)
                    ])
                    continue
                }
                switch UpdateCheckPolicy.decodePayload(data) {
                case .success(let entries):
                    Logging.structured("更新检查镜像命中", fields: [
                        "mirror": host,
                        "entryCount": "\(entries.count)",
                        "elapsed": String(format: "%.2fs", elapsed)
                    ])
                    return .success(VersionMapFetch(entries: entries, mirror: candidate))
                case .failure(let policyFailure):
                    let reason = policyFailure.errorDescription ?? "载荷无效"
                    failureSummaries.append("\(host)：\(reason)")
                    Logging.structured("更新检查镜像载荷无效", fields: [
                        "mirror": host,
                        "reason": reason,
                        "elapsed": String(format: "%.2fs", elapsed)
                    ])
                    continue
                }
            } catch {
                let elapsed = Date().timeIntervalSince(startedAt)
                let reason = Self.failureCategory(for: error)
                failureSummaries.append("\(host)：\(reason)")
                Logging.structured("更新检查镜像失败", fields: [
                    "mirror": host,
                    "reason": reason,
                    "elapsed": String(format: "%.2fs", elapsed)
                ])
                continue
            }
        }

        let attempts = candidates.count
        let tried = failureSummaries.count
        let reason = "已尝试 \(tried)/\(attempts) 个镜像均失败：\(failureSummaries.joined(separator: "；"))"
        return .failure(FclError.make(
            "UPDATE_CHECK_FAILED",
            reason,
            suggestion: "检查网络或稍后重试；也可用浏览器手动打开发布页查看最新版本（镜像边缘缓存可能滞后，可稍后重试）"
        ))
    }

    // MARK: - 结果组装（全部判定委托纯函数策略层）

    private func evaluate(
        entries: [RemoteVersionEntry],
        mirror: URL,
        current: (shortVersion: String, build: Int, isFallback: Bool),
        prefersChinese: Bool
    ) -> UpdateNotice {
        let checkedAt = Date()
        let currentCode = UpdateCheckPolicy.resolvedCurrentVersionCode(
            entries: entries,
            shortVersion: current.shortVersion,
            build: current.build
        )

        guard let candidate = UpdateCheckPolicy.selectBestCandidate(entries) else {
            // 版本表可读但没有任何带 IPA 的 iOS 条目：诚实说明，不伪装成「已是最新」。
            return UpdateNotice(
                identifier: "notice-no-ios-entry",
                currentVersion: current.shortVersion,
                currentVersionCode: currentCode,
                latestVersion: current.shortVersion,
                latestVersionCode: nil,
                title: "版本表暂无 iOS 条目",
                message: "版本表中未找到带 .ipa 的 iOS 版本条目（安卓 APK 条目不会下发给 iOS）。当前版本 \(current.shortVersion)，可前往发布页确认 iOS 侧载包。",
                documentURL: distributionDocumentURL,
                ipaURL: nil,
                isUpdateAvailable: false,
                releaseDate: nil,
                checkedAt: checkedAt
            )
        }

        let decision = UpdateCheckPolicy.updateDecision(
            candidate: candidate,
            entries: entries,
            currentShortVersion: current.shortVersion,
            currentBuild: current.build
        )
        let notes = UpdateCheckPolicy.releaseNotes(candidate.description, prefersChinese: prefersChinese)
        let ipaURL = UpdateCheckPolicy.resolveIPAURL(candidate)

        var messageParts: [String] = []
        if current.isFallback {
            messageParts.append("无法读取当前版本（CFBundleShortVersionString 缺失或非法），已按 0.0.0 处理。")
        }
        if decision.isAvailable {
            messageParts.append(notes)
            messageParts.append("本应用不自动下载、不自动安装；请通过下方 IPA 链接在系统浏览器下载后自行侧载。")
        } else {
            messageParts.append("当前已是版本表中可用的最新 iOS 侧载版本（\(current.shortVersion)）。\(notes)")
            messageParts.append("如未见新版本：镜像边缘缓存可能滞后，可稍后重试或直接打开发布页。")
        }
        if decision.usedVersionCodeFallback {
            messageParts.append("判定说明：versionName 与当前版本一致，按版本表 versionCode 兜底判定。")
        }

        let title: String
        if decision.isAvailable {
            title = "发现新版本 \(candidate.versionName)"
        } else if current.isFallback {
            title = "无法确认当前版本（已按最新检查）"
        } else {
            title = "已是最新版本"
        }

        return UpdateNotice(
            identifier: "notice-\(candidate.versionName)-\(candidate.versionCode)",
            currentVersion: current.shortVersion,
            currentVersionCode: currentCode,
            latestVersion: candidate.versionName,
            latestVersionCode: candidate.versionCode,
            title: title,
            message: messageParts.joined(separator: "\n\n"),
            documentURL: distributionDocumentURL,
            ipaURL: ipaURL,
            isUpdateAvailable: decision.isAvailable,
            releaseDate: candidate.date,
            checkedAt: checkedAt
        )
    }

    // MARK: - 私有工具

    /// 错误归类（只记录类别，不落盘完整响应/凭据）。
    private static func failureCategory(for error: Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return "超时"
            case .notConnectedToInternet:
                return "无网络连接"
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "域名/连接失败"
            case .networkConnectionLost:
                return "连接中断"
            case .cancelled:
                return "请求被取消"
            default:
                return "URLError(\(urlError.code.rawValue))"
            }
        }
        return "网络错误"
    }
}
