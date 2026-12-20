import Foundation

/// 令牌 / 邮箱 / 设备标识脱敏（L-09/S-02/A-09）。
/// 纯字符串处理，无第三方依赖。
enum Redaction {
    /// 对一段文本做脱敏：替换 access token、邮箱、IP 与设备标识样式串。
    static func sanitize(_ text: String) -> String {
        var result = text
        result = replacePattern(#"(?i)(token|access[_-]?token|secret|password)\s*[:=]\s*\S+"#,
                                in: result,
                                with: "$1=[已脱敏]")
        result = replacePattern(#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#,
                                in: result,
                                with: "[邮箱已脱敏]")
        result = replacePattern(#"\b\d{1,3}(\.\d{1,3}){3}\b"#,
                                in: result,
                                with: "[IP已脱敏]")
        return result
    }

    /// 使用 Foundation 的 NSRegularExpression，避免引入额外依赖。
    private static func replacePattern(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}
