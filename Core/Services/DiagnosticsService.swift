import Foundation
import UIKit

/// 诊断服务：统一日志读取、诊断报告生成与崩溃包导出。
/// v0.3.1：新增纯函数 `composeReport` / `excerpt` 与一键复制用的 `currentDiagnosticReport()`（L-10）。
final class DiagnosticsService {
    static let shared = DiagnosticsService()

    /// 日志行索引：字符偏移 + 行内容（L-05），供虚拟滚动按需取用。
    struct LineRecord {
        var offset: Int
        var text: String
    }

    /// 读取指定通道已有日志并结束流（实时尾部轮询仍待后续批次）。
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

    // MARK: - 诊断报告（L-10，v0.3.1）

    /// 纯函数：只保留日志尾部 `maxLines` 行（避免整份长日志入剪贴板）。
    static func excerpt(_ text: String, maxLines: Int = 80) -> String {
        guard maxLines > 0 else { return "" }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    /// 纯函数：拼装结构化诊断报告文本（确定性；日志片段经 `Redaction` 脱敏）。
    static func composeReport(
        versionText: String,
        deviceModel: String,
        systemVersion: String,
        conclusions: [String],
        logExcerpt: String,
        generatedAt: String
    ) -> String {
        let conclusionBlock: String
        if conclusions.isEmpty {
            conclusionBlock = "未匹配到已知问题规则"
        } else {
            conclusionBlock = conclusions.enumerated()
                .map { "\($0.offset + 1). \($0.element)" }
                .joined(separator: "\n")
        }
        let safeExcerpt = Redaction.sanitize(logExcerpt)
        let excerptBlock = safeExcerpt.isEmpty ? "（无日志）" : safeExcerpt
        return """
        === FCL-CE 诊断报告（社区非官方版）===
        生成时间：\(generatedAt)
        版本：\(versionText)
        设备：\(deviceModel) / iOS \(systemVersion)
        --- 诊断结论 ---
        \(conclusionBlock)
        --- 日志尾部（已脱敏）---
        \(excerptBlock)
        """
    }

    /// 纯函数：统一的报告时间戳格式（ISO 8601）。
    static func timestamp(_ date: Date = Date()) -> String {
        let formatter = ISO8601DateFormatter()
        return formatter.string(from: date)
    }

    /// 读取两路日志并生成当前诊断报告文本（供「复制诊断报告」按钮使用）。
    func currentDiagnosticReport() -> String {
        let launcher = String(data: AtomicFile.readIfExists(from: logFile(.launcher)) ?? Data(), encoding: .utf8) ?? ""
        let game = String(data: AtomicFile.readIfExists(from: logFile(.game)) ?? Data(), encoding: .utf8) ?? ""
        let combined = game.isEmpty ? launcher : launcher + "\n" + game
        let matched = DiagnosticsRuleService.shared.match(combined).map { rule -> String in
            rule.remedy.isEmpty ? rule.conclusion : "\(rule.conclusion)（建议：\(rule.remedy)）"
        }
        return Self.composeReport(
            versionText: FeedbackBundleService.versionText,
            deviceModel: UIDevice.current.model,
            systemVersion: UIDevice.current.systemVersion,
            conclusions: matched,
            logExcerpt: Self.excerpt(combined, maxLines: 80),
            generatedAt: Self.timestamp()
        )
    }

    /// 导出合并后的诊断包（日志文本）。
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
