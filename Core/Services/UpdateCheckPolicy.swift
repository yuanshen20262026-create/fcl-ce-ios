import Foundation

/// 更新检查载荷/策略层失败原因（纯值类型，无 I/O）。
enum UpdateCheckPolicyFailure: Error, Equatable, LocalizedError {
    case emptyPayload
    case notArrayPayload
    case decodeFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyPayload:
            return "版本表载荷为空"
        case .notArrayPayload:
            return "版本表载荷不是 JSON 数组（可能命中错误页）"
        case .decodeFailed(let detail):
            return "版本表解析失败：\(detail)"
        }
    }
}

/// 一条可展示的纯函数断言结果（用于 UI 自检与未来 XCTest 单一真源）。
struct UpdateCheckAssertion: Equatable, Identifiable {
    let name: String
    let passed: Bool
    let detail: String

    var id: String { name }
}

/// 更新检查策略（纯函数，无网络 I/O、无 UIKit/SwiftUI 依赖）。
/// 负责：镜像候选顺序、载荷校验与解码、iOS 平台过滤、最高版本选择、版本比较、说明语言选择与自检断言。
enum UpdateCheckPolicy {
    // MARK: - 镜像候选（与安卓侧同一批来源；gh-proxy 仅作第 4 兜底）

    static let canonicalVersionMapURL = "https://raw.githubusercontent.com/yuanshen20262026-create/FCL-CE/main/docs/version_map.json"
    static let jsDelivrMirrorURL = "https://cdn.jsdelivr.net/gh/yuanshen20262026-create/FCL-CE@main/docs/version_map.json"
    static let fastlyMirrorURL = "https://fastly.jsdelivr.net/gh/yuanshen20262026-create/FCL-CE@main/docs/version_map.json"
    static let ghProxyPrefix = "https://gh-proxy.com/"

    /// 镜像候选（中文环境：jsDelivr → fastly → raw → gh-proxy；其它语言：jsDelivr → raw → fastly → gh-proxy）。
    static func mirrorURLs(prefersChinese: Bool) -> [URL] {
        let ghProxy = ghProxyPrefix + canonicalVersionMapURL
        let ordered = prefersChinese
            ? [jsDelivrMirrorURL, fastlyMirrorURL, canonicalVersionMapURL, ghProxy]
            : [jsDelivrMirrorURL, canonicalVersionMapURL, fastlyMirrorURL, ghProxy]
        return ordered.compactMap { URL(string: $0) }
    }

    /// 是否中文环境（仅作为镜像顺序的默认来源）。
    static func prefersChinese(locale: Locale = .current) -> Bool {
        let language = Locale.preferredLanguages.first ?? locale.identifier
        return language.lowercased().hasPrefix("zh")
    }

    // MARK: - 载荷校验与解码

    /// 校验并解码版本表载荷：`trim` 后必须以 `[` 开头（防止把 403/404 错误页当版本表），
    /// 且必须解码为非空 `[RemoteVersionEntry]`；任何失败显式返回 `.failure`。
    static func decodePayload(_ data: Data) -> Result<[RemoteVersionEntry], UpdateCheckPolicyFailure> {
        guard !data.isEmpty else {
            return .failure(.emptyPayload)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            return .failure(.notArrayPayload)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("[") else {
            return .failure(.notArrayPayload)
        }
        guard let payloadData = trimmed.data(using: .utf8) else {
            return .failure(.decodeFailed("无法按 UTF-8 重新编码载荷"))
        }
        do {
            let entries = try JSONDecoder().decode([RemoteVersionEntry].self, from: payloadData)
            guard !entries.isEmpty else {
                return .failure(.emptyPayload)
            }
            return .success(entries)
        } catch {
            return .failure(.decodeFailed("\(error)"))
        }
    }

    // MARK: - 平台过滤（iOS 只认 .ipa）

    /// 解析条目的 iOS 下载地址：优先 `ipaUrl`（需以 `.ipa` 结尾，大小写不敏感），
    /// 否则当 `url` 以 `.ipa` 结尾时回退取 `url`；无 `.ipa` 的条目返回 nil（绝不接受 `.apk`）。
    static func resolveIPAURL(_ entry: RemoteVersionEntry) -> String? {
        if let ipa = normalized(entry.ipaUrl), ipa.lowercased().hasSuffix(".ipa") {
            return ipa
        }
        if let url = normalized(entry.url), url.lowercased().hasSuffix(".ipa") {
            return url
        }
        return nil
    }

    /// 选取 iOS 候选：先过滤出带 IPA 的条目，再按 `versionCode` 降序；
    /// 同 `versionCode` 时按点分版本名降序，再按 IPA 地址字典序升序（保证确定性）。
    static func selectBestCandidate(_ entries: [RemoteVersionEntry]) -> RemoteVersionEntry? {
        let iosCandidates = entries.filter { resolveIPAURL($0) != nil }
        let sorted = iosCandidates.sorted { lhs, rhs in
            if lhs.versionCode != rhs.versionCode {
                return lhs.versionCode > rhs.versionCode
            }
            let nameOrder = compareVersionNames(lhs.versionName, rhs.versionName)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedDescending
            }
            let leftURL = resolveIPAURL(lhs) ?? ""
            let rightURL = resolveIPAURL(rhs) ?? ""
            return leftURL < rightURL
        }
        return sorted.first
    }

    // MARK: - 版本比较（点分数字为主键）

    /// 点分数字版本名比较：按 `.` 切分、逐段按整数比较（缺失段视为 0，段内取前导数字）。
    /// 某段完全无法解析为数字时回退为字符串比较（纯函数，不产生副作用）。
    static func compareVersionNames(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let leftParts = lhs.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        let rightParts = rhs.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        let count = max(leftParts.count, rightParts.count)
        var sawUnparsable = false
        for index in 0..<count {
            let leftSegment = index < leftParts.count ? leadingInteger(String(leftParts[index])) : 0
            let rightSegment = index < rightParts.count ? leadingInteger(String(rightParts[index])) : 0
            guard let leftValue = leftSegment, let rightValue = rightSegment else {
                sawUnparsable = true
                break
            }
            if leftValue != rightValue {
                return leftValue < rightValue ? .orderedAscending : .orderedDescending
            }
        }
        if sawUnparsable {
            if lhs == rhs { return .orderedSame }
            return lhs < rhs ? .orderedAscending : .orderedDescending
        }
        return .orderedSame
    }

    /// 反查当前版本对应的 `versionCode`：先在版本表中按 `versionName == shortVersion` 匹配
    /// （同名多条时取最低值，以便更高的 versionCode 能被判定为更新），匹配不到时退回本地 build 号（`Int(build)`）。
    static func resolvedCurrentVersionCode(
        entries: [RemoteVersionEntry],
        shortVersion: String,
        build: Int
    ) -> Int? {
        let matched = entries.filter { $0.versionName == shortVersion }
        if let lowest = matched.map({ $0.versionCode }).min() {
            return lowest
        }
        return build
    }

    /// 是否为新版本：`versionName` 点分比较为主键；仅当等名时用 `versionCode` 兜底。
    static func isUpdateAvailable(
        candidate: RemoteVersionEntry,
        entries: [RemoteVersionEntry],
        currentShortVersion: String,
        currentBuild: Int
    ) -> Bool {
        return updateDecision(
            candidate: candidate,
            entries: entries,
            currentShortVersion: currentShortVersion,
            currentBuild: currentBuild
        ).isAvailable
    }

    /// 更新判定明细（含「是否走了 versionCode 兜底」标记，供文案说明）。
    static func updateDecision(
        candidate: RemoteVersionEntry,
        entries: [RemoteVersionEntry],
        currentShortVersion: String,
        currentBuild: Int
    ) -> (isAvailable: Bool, usedVersionCodeFallback: Bool) {
        let order = compareVersionNames(candidate.versionName, currentShortVersion)
        switch order {
        case .orderedDescending:
            return (true, false)
        case .orderedAscending:
            return (false, false)
        case .orderedSame:
            let currentCode = resolvedCurrentVersionCode(
                entries: entries,
                shortVersion: currentShortVersion,
                build: currentBuild
            ) ?? currentBuild
            return (candidate.versionCode > currentCode, true)
        @unknown default:
            return (false, false)
        }
    }

    // MARK: - 版本说明与版本读取

    /// 版本说明文本：按系统语言优先 `zh`/`en`，缺省取第一条；无说明时返回诚实的占位文案。
    static func releaseNotes(_ descriptions: [UpdateDescriptionEntry]?, prefersChinese: Bool) -> String {
        guard let descriptions = descriptions, !descriptions.isEmpty else {
            return "该版本未提供版本说明。"
        }
        let preferredPrefix = prefersChinese ? "zh" : "en"
        if let matched = descriptions.first(where: { $0.lang.lowercased().hasPrefix(preferredPrefix) && !$0.text.isEmpty }) {
            return matched.text
        }
        if let fallback = descriptions.first(where: { !$0.text.isEmpty }) {
            return fallback.text
        }
        return "该版本未提供版本说明。"
    }

    /// 读取当前应用版本（失败时 `shortVersion` 回退 `"0.0.0"`、`build` 回退 1，并标记 `isFallback`）。
    static func readAppVersion(bundle: Bundle) -> (shortVersion: String, build: Int, isFallback: Bool) {
        return readAppVersion(infoDictionary: bundle.infoDictionary)
    }

    /// 纯函数版本读取（便于断言注入字典）。
    static func readAppVersion(infoDictionary: [String: Any]?) -> (shortVersion: String, build: Int, isFallback: Bool) {
        let rawShort = (infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawBuild = (infoDictionary?["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var isFallback = false
        var shortVersion = rawShort
        if shortVersion.isEmpty || leadingInteger(shortVersion) == nil {
            shortVersion = "0.0.0"
            isFallback = true
        }
        let build = Int(rawBuild) ?? 1
        return (shortVersion, build, isFallback)
    }

    // MARK: - 纯函数自检断言（UI 展示 + 未来 XCTest 单一真源）

    static func assertions() -> [UpdateCheckAssertion] {
        var results: [UpdateCheckAssertion] = []

        func check(_ name: String, _ condition: Bool, _ detail: String = "") {
            results.append(UpdateCheckAssertion(name: name, passed: condition, detail: detail))
        }

        // 1. 镜像顺序（中文 / 非中文）
        let zhHosts = mirrorURLs(prefersChinese: true).map { $0.host ?? "" }
        check(
            "中文镜像顺序（jsDelivr → fastly → raw → gh-proxy）",
            zhHosts == ["cdn.jsdelivr.net", "fastly.jsdelivr.net", "raw.githubusercontent.com", "gh-proxy.com"],
            zhHosts.joined(separator: " → ")
        )
        let enHosts = mirrorURLs(prefersChinese: false).map { $0.host ?? "" }
        check(
            "英文镜像顺序（jsDelivr → raw → fastly → gh-proxy）",
            enHosts == ["cdn.jsdelivr.net", "raw.githubusercontent.com", "fastly.jsdelivr.net", "gh-proxy.com"],
            enHosts.joined(separator: " → ")
        )
        check("镜像候选数量为 4", mirrorURLs(prefersChinese: true).count == 4 && mirrorURLs(prefersChinese: false).count == 4)

        // 2. 平台过滤：只有 .apk 的条目必须被跳过
        let androidOnly = RemoteVersionEntry(
            type: "release",
            versionCode: 99,
            versionName: "9.9.9",
            date: nil,
            description: nil,
            url: "https://example.com/FCL-CE-9.9.9.apk",
            ipaUrl: nil
        )
        check("无 ipaUrl 的 .apk 条目 resolveIPAURL 为 nil", resolveIPAURL(androidOnly) == nil)
        let withIPA = RemoteVersionEntry(
            type: "release",
            versionCode: 30,
            versionName: "0.2.10",
            date: "2026.12.25",
            description: [UpdateDescriptionEntry(lang: "zh", text: "中文说明"), UpdateDescriptionEntry(lang: "en", text: "English notes")],
            url: "https://example.com/FCL-CE-0.2.10.apk",
            ipaUrl: "https://example.com/FCL-CE-0.2.10.ipa"
        )
        let ipaFallback = RemoteVersionEntry(
            type: "release",
            versionCode: 29,
            versionName: "0.2.9",
            url: "https://example.com/FCL-CE-0.2.9.IPA",
            ipaUrl: nil
        )
        check("ipaUrl 优先", resolveIPAURL(withIPA) == "https://example.com/FCL-CE-0.2.10.ipa")
        check("url 以 .ipa 结尾时回退（大小写不敏感）", resolveIPAURL(ipaFallback) == "https://example.com/FCL-CE-0.2.9.IPA")

        // 3. 最高版本选择：先过滤再取最大 versionCode
        let oldIPA = RemoteVersionEntry(
            type: "release",
            versionCode: 28,
            versionName: "0.2.8",
            url: "https://example.com/FCL-CE-0.2.8.apk",
            ipaUrl: "https://example.com/FCL-CE-0.2.8.ipa"
        )
        let best = selectBestCandidate([androidOnly, oldIPA, withIPA])
        check(
            "最高 iOS 候选选择（跳过 .apk，取 versionCode=30）",
            best?.versionName == "0.2.10",
            best.map { "\($0.versionName)(code=\($0.versionCode))" } ?? "nil"
        )
        check("无任何 IPA 条目时返回 nil", selectBestCandidate([androidOnly]) == nil)

        // 4. 版本比较
        check("0.2.10 > 0.2.6", compareVersionNames("0.2.10", "0.2.6") == .orderedDescending)
        check("0.2.6 == 0.2.6", compareVersionNames("0.2.6", "0.2.6") == .orderedSame)
        check("0.2.6 < 0.2.10", compareVersionNames("0.2.6", "0.2.10") == .orderedAscending)
        check("缺失段视为 0（0.2 == 0.2.0）", compareVersionNames("0.2", "0.2.0") == .orderedSame)

        // 5. 更新判定：点分版本主键 + 等名 versionCode 兜底
        check(
            "当前 0.2.6 检出 0.2.10",
            isUpdateAvailable(candidate: withIPA, entries: [oldIPA, withIPA], currentShortVersion: "0.2.6", currentBuild: 1)
        )
        let sameNameEntry = RemoteVersionEntry(
            type: "release",
            versionCode: 26,
            versionName: "0.2.6",
            url: "https://example.com/FCL-CE-0.2.6.apk",
            ipaUrl: "https://example.com/FCL-CE-0.2.6.ipa"
        )
        check(
            "同版本同 build 不误报（0.2.6 → 0.2.6，versionCode 相同）",
            !isUpdateAvailable(candidate: sameNameEntry, entries: [sameNameEntry], currentShortVersion: "0.2.6", currentBuild: 1)
        )
        let higherCodeSameName = RemoteVersionEntry(
            type: "release",
            versionCode: 27,
            versionName: "0.2.6",
            url: "https://example.com/FCL-CE-0.2.6r2.apk",
            ipaUrl: "https://example.com/FCL-CE-0.2.6r2.ipa"
        )
        check(
            "同版本更高 versionCode 按兜底判定为更新",
            isUpdateAvailable(candidate: higherCodeSameName, entries: [sameNameEntry, higherCodeSameName], currentShortVersion: "0.2.6", currentBuild: 1)
        )
        check(
            "更低版本不判定为更新（0.2.6 候选 on 0.2.10）",
            !isUpdateAvailable(candidate: sameNameEntry, entries: [sameNameEntry, withIPA], currentShortVersion: "0.2.10", currentBuild: 1)
        )

        // 6. 载荷校验
        if case .success(let entries) = decodePayload(Data("[{\"type\":\"release\",\"versionCode\":30,\"versionName\":\"0.2.10\",\"ipaUrl\":\"https://example.com/a.ipa\"}]".utf8)) {
            check("合法载荷解码成功", entries.count == 1 && entries.first?.versionCode == 30)
        } else {
            check("合法载荷解码成功", false)
        }
        if case .failure = decodePayload(Data("<html>403 Forbidden</html>".utf8)) {
            check("HTML 错误页载荷被拒绝（非 '[' 开头）", true)
        } else {
            check("HTML 错误页载荷被拒绝（非 '[' 开头）", false)
        }
        if case .failure = decodePayload(Data()) {
            check("空载荷被拒绝", true)
        } else {
            check("空载荷被拒绝", false)
        }
        if case .failure = decodePayload(Data("[{\"versionCode\":".utf8)) {
            check("非法 JSON 载荷解码失败", true)
        } else {
            check("非法 JSON 载荷解码失败", false)
        }
        if case .failure = decodePayload(Data("[]".utf8)) {
            check("空数组载荷被拒绝", true)
        } else {
            check("空数组载荷被拒绝", false)
        }

        // 7. 版本说明语言选择
        let notes = withIPA.description
        check(
            "中文环境优先 zh 说明",
            releaseNotes(notes, prefersChinese: true) == "中文说明"
        )
        check(
            "英文环境优先 en 说明",
            releaseNotes(notes, prefersChinese: false) == "English notes"
        )

        // 8. 版本读取（注入字典，不依赖真实 Bundle）
        let parsed = readAppVersion(infoDictionary: [
            "CFBundleShortVersionString": "0.2.6",
            "CFBundleVersion": "1"
        ])
        check("读取 Info.plist 版本 0.2.6 / 1", parsed.shortVersion == "0.2.6" && parsed.build == 1 && !parsed.isFallback)
        let fallback = readAppVersion(infoDictionary: nil)
        check("缺失版本字段时回退 0.0.0 并标记", fallback.shortVersion == "0.0.0" && fallback.isFallback)

        return results
    }

    // MARK: - 私有实现

    private static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// 取字符串的前导十进制数字并转 Int；空或无法解析返回 nil。
    private static func leadingInteger(_ text: String) -> Int? {
        var digits = ""
        for character in text {
            if character.isNumber {
                digits.append(character)
            } else {
                break
            }
        }
        guard !digits.isEmpty else { return nil }
        return Int(digits)
    }
}
