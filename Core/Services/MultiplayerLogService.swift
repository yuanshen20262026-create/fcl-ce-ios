import Foundation

/// 联机操作日志与导出（v0.3.3 新增「导出联机日志」，N-09）。
/// - 内存 + `logs/multiplayer.log` 记录本次联机操作事件（节点刷新 / 端口探测 / 隧道启停 / 陶瓦状态流转）；
/// - 导出时把 `logs/launcher.log` 尾部（≤32KB、≤400 行）与操作记录合并落盘到 `Paths.tempRoot`，供系统分享。
final class MultiplayerLogService {
    static let shared = MultiplayerLogService()

    /// 导出时 `launcher.log` 最多读取的尾部字节数。
    static let launcherTailMaxBytes = 32768
    /// 导出时 `launcher.log` 最多保留的行数。
    static let launcherTailMaxLines = 400

    /// 内存事件记录（仅本次会话）。
    private(set) var events: [String] = []

    private init() {}

    /// 落盘日志文件位置：`logs/multiplayer.log`。
    static var logFileURL: URL {
        Paths.logsRoot.appendingPathComponent("multiplayer.log")
    }

    /// 记录一条联机操作事件：加时间戳并脱敏，追加到内存与 `logs/multiplayer.log`。
    func record(_ event: String) {
        let line = "[\(Self.timestamp())] \(Redaction.sanitize(event))"
        events.append(line)
        if let payload = (line + "\n").data(using: .utf8) {
            try? AtomicFile.append(payload, to: Self.logFileURL)
        }
    }

    /// 读取数据尾部文本（纯函数，确定性截断）：
    /// 字节数超过 `maxBytes` 时只取尾部并丢弃被截断的首行（可能不完整）；再保留最后 `maxLines` 行。
    static func tailText(
        from data: Data,
        maxBytes: Int = launcherTailMaxBytes,
        maxLines: Int = launcherTailMaxLines
    ) -> String? {
        guard !data.isEmpty else { return nil }
        let truncatedBytes = data.count > maxBytes
        var slice = truncatedBytes ? Data(data.suffix(maxBytes)) : data
        var text: String?
        if let decoded = String(data: slice, encoding: .utf8) {
            text = decoded
        } else {
            // 截断可能落在多字节字符中间：最多再丢 3 字节重试一次。
            for _ in 0..<3 {
                guard !slice.isEmpty else { break }
                slice = Data(slice.dropFirst(1))
                if let decoded = String(data: slice, encoding: .utf8) {
                    text = decoded
                    break
                }
            }
        }
        guard var lines = text?.components(separatedBy: .newlines) else { return nil }
        if truncatedBytes, !lines.isEmpty {
            lines.removeFirst()
        }
        if lines.count > maxLines {
            lines = Array(lines.suffix(maxLines))
        }
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    /// 合并日志文本（纯函数）：两段都为空返回 nil；否则返回带分段标题的导出文本。
    static func composeLog(launcherTail: String?, events: String?) -> String? {
        let launcher = (launcherTail ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let eventText = (events ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var sections: [String] = []
        if !launcher.isEmpty {
            sections.append("[launcher.log 尾部]\n\(launcher)")
        }
        if !eventText.isEmpty {
            sections.append("[联机操作记录]\n\(eventText)")
        }
        guard !sections.isEmpty else { return nil }
        let header = "# FCL-CE iOS 联机日志\n"
            + "# 导出时间：\(timestamp())\n"
            + "# 内容：launcher.log 尾部（最多 \(launcherTailMaxBytes) 字节 / \(launcherTailMaxLines) 行）+ 本次联机操作记录\n"
        return header + "\n" + sections.joined(separator: "\n\n") + "\n"
    }

    /// 读取 `logs/multiplayer.log` 文本（不存在/为空返回 nil）。
    static func readEventLogText() -> String? {
        guard let data = AtomicFile.readIfExists(from: logFileURL), !data.isEmpty else { return nil }
        return tailText(from: data, maxBytes: 65536, maxLines: 500)
    }

    /// 导出联机日志到 `Paths.tempRoot`；无任何日志时明确失败（不生成空文件冒充成功）。
    func exportLog() -> Result<URL, FclError> {
        let launcherURL = Paths.logsRoot.appendingPathComponent("launcher.log")
        let launcherData = AtomicFile.readIfExists(from: launcherURL) ?? Data()
        let launcherTail = Self.tailText(from: launcherData)
        let eventsText = Self.readEventLogText()
        guard let composed = Self.composeLog(launcherTail: launcherTail, events: eventsText) else {
            return .failure(FclError.make(
                "MULTIPLAYER_LOG_EMPTY",
                "暂无可导出的联机日志：尚无联机操作记录，且 logs/launcher.log 不存在或为空"
            ))
        }
        let url = Paths.tempRoot.appendingPathComponent("fclce-multiplayer-log-\(Self.fileStamp()).log")
        do {
            try AtomicFile.write(Data(composed.utf8), to: url)
            return .success(url)
        } catch {
            return .failure(FclError.make(
                "MULTIPLAYER_LOG_WRITE_FAILED",
                "写入联机日志失败：\(error.localizedDescription)"
            ))
        }
    }

    private static func timestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private static func fileStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
