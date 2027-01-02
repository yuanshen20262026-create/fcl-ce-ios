import Foundation

/// 版本渠道（由版本清单 `type` 字段归一）。
/// 归一后只有五类 + 未知，便于与安卓版「正式版 / 快照 / 旧版」四类过滤对齐。
enum VersionChannel: String, Codable, Hashable, CaseIterable {
    case release
    case snapshot
    case pending
    case unobfuscated
    case oldBeta
    case oldAlpha
    case unknown

    /// 用户可见的渠道文案。
    var displayName: String {
        switch self {
        case .release: return "正式版"
        case .snapshot: return "快照"
        case .pending: return "待定快照"
        case .unobfuscated: return "未混淆快照"
        case .oldBeta: return "旧版 Beta"
        case .oldAlpha: return "旧版 Alpha"
        case .unknown: return "未知类型"
        }
    }
}

/// 过滤标签（四类过滤的判定依据，可叠加）。
enum VersionTag: String, Hashable, CaseIterable {
    case release
    case snapshot
    case old
    case aprilFools

    /// 用户可见的过滤项文案。
    var displayName: String {
        switch self {
        case .release: return "正式版"
        case .snapshot: return "快照"
        case .old: return "旧版"
        case .aprilFools: return "愚人节"
        }
    }
}

/// 版本清单过滤器（位掩码，四类可任意叠加）。
/// 默认只勾「正式版」，与安卓版默认态一致。
struct VersionFilter: OptionSet, Hashable {
    let rawValue: Int

    init(rawValue: Int) {
        self.rawValue = rawValue
    }

    static let release = VersionFilter(rawValue: 1 << 0)
    static let snapshot = VersionFilter(rawValue: 1 << 1)
    static let old = VersionFilter(rawValue: 1 << 2)
    static let aprilFools = VersionFilter(rawValue: 1 << 3)

    /// 默认过滤：只显示正式版。
    static let `default`: VersionFilter = [.release]

    /// 全选四个过滤位（便于「全部显示」）。
    static let all: VersionFilter = [.release, .snapshot, .old, .aprilFools]

    /// 与标签集合做交集判定（空交集即不命中）。
    func matches(tags: Set<VersionTag>) -> Bool {
        for tag in tags {
            switch tag {
            case .release: if contains(.release) { return true }
            case .snapshot: if contains(.snapshot) { return true }
            case .old: if contains(.old) { return true }
            case .aprilFools: if contains(.aprilFools) { return true }
            }
        }
        return false
    }
}

/// 清单条目：一个可安装的 Minecraft 版本。
/// `manifestURL` 必须是清单里每条目的 `url`（安装版本 JSON 就靠它），不允许写死占位地址。
struct GameVersionEntry: Codable, Hashable, Identifiable {
    /// 清单 `id`（如 `1.20.1` / `23w13a_or_b`）。
    var identifier: String
    /// 归一后的渠道。
    var channel: VersionChannel
    /// 清单 `releaseTime`（无则回退 `time`）。
    var publishedAt: Date
    /// 清单条目 `url`（版本 JSON 的真实地址）。
    var manifestURL: String

    var id: String { identifier }

    /// 用户可见的类型文案（列表副标题用）。
    var channelDisplayName: String { channel.displayName }
}

/// 清单来源（三级回退的落点）。
enum VersionCatalogSource: String, Codable, Hashable {
    case official
    case bmcl
    case cache

    /// 用户可见的来源文案（缓存必须明确标注「缓存」）。
    var displayName: String {
        switch self {
        case .official: return "官方"
        case .bmcl: return "BMCL 镜像"
        case .cache: return "缓存"
        }
    }
}

/// 一次清单拉取的完整快照（含来源与抓取时间，便于展示「来源：缓存」）。
struct VersionCatalogSnapshot: Codable, Hashable {
    var entries: [GameVersionEntry]
    var source: VersionCatalogSource
    var fetchedAt: Date
    var latestRelease: String?
    var latestSnapshot: String?
}

/// 过滤 / 分类 / 排序的纯函数引擎（零网络、零 IO，可在 Linux 直接断言）。
enum VersionFilterEngine {
    /// 已知愚人节版本（官方清单里出现过的愚人节快照 / 特别版）。
    static let knownAprilFoolsIDs: Set<String> = [
        "15w14a",
        "1.rv-pre1",
        "3D Shareware v1.34",
        "20w14infinite",
        "22w13oneblockatatime",
        "23w13a_or_b",
        "24w14potato",
        "25w14craftmine"
    ]

    /// 把清单 `type` 归一成渠道。未知类型归 `.unknown`（不丢弃条目）。
    static func channel(fromType raw: String) -> VersionChannel {
        switch raw.lowercased() {
        case "release": return .release
        case "snapshot": return .snapshot
        case "pending": return .pending
        case "unobfuscated": return .unobfuscated
        case "old_beta": return .oldBeta
        case "old_alpha": return .oldAlpha
        default: return .unknown
        }
    }

    /// 愚人节版本识别：已知集合命中 ∪ 版本号规则命中。
    static func isAprilFools(id: String) -> Bool {
        if knownAprilFoolsIDs.contains(id) { return true }
        let lower = id.lowercased()
        if lower.hasSuffix("_a_or_b") { return true }
        if lower.contains("oneblockatatime") { return true }
        if lower.contains("craftmine") { return true }
        if lower.contains("infinite") { return true }
        if lower.contains("shareware") { return true }
        return false
    }

    /// 一个条目命中的全部标签（渠道标签 + 愚人节标签）。
    static func tags(for entry: GameVersionEntry) -> Set<VersionTag> {
        var tags: Set<VersionTag> = []
        switch entry.channel {
        case .release: tags.insert(.release)
        case .snapshot, .pending, .unobfuscated: tags.insert(.snapshot)
        case .oldBeta, .oldAlpha: tags.insert(.old)
        case .unknown: break
        }
        if isAprilFools(id: entry.identifier) { tags.insert(.aprilFools) }
        return tags
    }

    /// 按过滤位 + 关键词过滤（关键词对 `id` 做大小写不敏感包含匹配）。
    /// 说明：过滤器为空时返回空列表（用户取消全部勾选即无结果，与安卓一致）。
    static func apply(filter: VersionFilter, keyword: String, to entries: [GameVersionEntry]) -> [GameVersionEntry] {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { entry in
            guard filter.matches(tags: tags(for: entry)) else { return false }
            if normalized.isEmpty { return true }
            return entry.identifier.lowercased().contains(normalized)
        }
    }

    /// 排序：发布日期倒序，同日按版本号升序稳定兜底。
    static func sort(_ entries: [GameVersionEntry]) -> [GameVersionEntry] {
        entries.sorted { lhs, rhs in
            if lhs.publishedAt != rhs.publishedAt {
                return lhs.publishedAt > rhs.publishedAt
            }
            return lhs.identifier.localizedStandardCompare(rhs.identifier) == .orderedAscending
        }
    }

    /// 过滤 + 排序的组合快捷入口（UI 列表直接调用）。
    static func visibleEntries(
        filter: VersionFilter,
        keyword: String,
        from entries: [GameVersionEntry]
    ) -> [GameVersionEntry] {
        sort(apply(filter: filter, keyword: keyword, to: entries))
    }
}
