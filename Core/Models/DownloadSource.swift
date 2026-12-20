import Foundation

/// 下载源偏好枚举（独立设计）。
enum DownloadSource: String, Codable, CaseIterable, Hashable {
    case official
    case mirror
    case bmcl
    case custom
}

/// 单个源的候选解析结果（D-03/D-05/D-14）。
struct SourceCandidate: Codable, Identifiable, Hashable {
    var identifier: String
    var source: DownloadSource
    var displayName: String
    var template: String
    var isEnabled: Bool = true

    var id: String { identifier }

    /// 用版本/文件路径替换模板中的占位符，得到最终 URL。
    func resolvedURL(path: String) -> URL? {
        let filled = template.replacingOccurrences(of: "{path}", with: path)
        return URL(string: filled)
    }
}
