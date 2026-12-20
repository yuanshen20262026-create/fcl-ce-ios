import Foundation

/// 诊断服务：统一日志读取与崩溃包导出（骨架）。
/// T04 将实现实时文件尾部轮询与凭据脱敏。
final class DiagnosticsService {
    static let shared = DiagnosticsService()

    /// 日志行索引：字符偏移 + 行内容（L-05），供虚拟滚动按需取用。
    struct LineRecord {
        var offset: Int
        var text: String
    }

    /// 读取指定通道已有日志并结束流（骨架）。
    func streamLogs(channel: Logging.Channel = .launcher) -> AsyncStream<String> {
        AsyncStream { continuation in
            let url = self.logFile(channel)
            let data = AtomicFile.readIfExists(from: url) ?? Data()
            continuation.yield(String(data: data, encoding: .utf8) ?? "")
            continuation.finish()
        }
    }

    /// 按行建立偏移索引（L-05）：避免整份日志反复切分。
    func indexLines(_ text: String) -> [LineRecord] {
        var records: [LineRecord] = []
        var offset = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            records.append(LineRecord(offset: offset, text: String(line)))
            offset += line.count + 1
        }
        return records
    }

    /// 规则命中结论（L-06）：委托 DiagnosticsRuleService。
    func conclusions(for text: String) -> [String] {
        DiagnosticsRuleService.shared.match(text).map { $0.conclusion }
    }

    /// 导出脱敏后的诊断包（骨架：当前仅合并两路日志为文本）。
    func exportCrashBundle() throws -> URL {
        try Paths.ensureDirectories()
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let target = Paths.cacheRoot.appendingPathComponent("diagnostics-\(stamp).txt")
        let launcher = String(data: AtomicFile.readIfExists(from: logFile(.launcher)) ?? Data(), encoding: .utf8) ?? ""
        let game = String(data: AtomicFile.readIfExists(from: logFile(.game)) ?? Data(), encoding: .utf8) ?? ""
        let combined = "=== 启动器日志 ===\n\(launcher)\n=== 游戏日志 ===\n\(game)\n"
        try AtomicFile.write(Data(combined.utf8), to: target)
        Logging.note("已导出诊断包：\(target.lastPathComponent)")
        return target
    }

    private func logFile(_ channel: Logging.Channel) -> URL {
        Paths.logsRoot.appendingPathComponent(channel == .launcher ? "launcher.log" : "game.log")
    }
}
