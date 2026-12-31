import SwiftUI
import UIKit

/// 日志导出 / 缓存清理（S-02/S-03）+ 诊断报告复制（L-10）+ 反馈包系统分享（L-09，v0.3.1）。
struct DiagnosticsExportView: View {
    @State private var feedback = ""
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false

    private let diagnostics = DiagnosticsService.shared

    var body: some View {
        Form {
            Section("日志") {
                Button("导出诊断包") {
                    do {
                        let url = try diagnostics.exportCrashBundle()
                        feedback = "已导出：\(url.lastPathComponent)"
                    } catch {
                        feedback = "导出失败：\(error.localizedDescription)"
                    }
                }
                Button("导出反馈包并分享") {
                    exportFeedbackBundle()
                }
                Button("复制诊断报告") {
                    copyDiagnosticReport()
                }
                Button("导出游戏日志并分享（latestlog.txt）") {
                    exportGameLog()
                }
            }
            Section("缓存") {
                Button("清空模组远程缓存") {
                    let files = (try? FileManager.default.contentsOfDirectory(at: Paths.cacheRoot, includingPropertiesForKeys: nil)) ?? []
                    for file in files where file.lastPathComponent.hasPrefix("mod-") {
                        try? FileManager.default.removeItem(at: file)
                    }
                    feedback = "已清理 \(files.count) 项缓存条目"
                }
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("日志与缓存")
        .sheet(isPresented: $showShareSheet) {
            ActivityShareSheet(items: shareItems)
        }
    }

    /// 生成脱敏反馈包并弹出系统分享面板；失败给出明确中文原因（不静默）。
    private func exportFeedbackBundle() {
        do {
            let url = try FeedbackBundleService.shared.exportFile()
            guard FileManager.default.fileExists(atPath: url.path) else {
                feedback = "导出失败：反馈包文件未生成（\(url.lastPathComponent)）"
                return
            }
            feedback = "已生成反馈包：\(url.lastPathComponent)（已打开系统分享面板）"
            shareItems = [url]
            showShareSheet = true
            Logging.note("反馈包已生成并打开分享面板：\(url.lastPathComponent)")
        } catch {
            feedback = "导出失败：\(error.localizedDescription)"
        }
    }

    /// 复制诊断报告文本到系统剪贴板（L-10）；空文本明确提示失败。
    private func copyDiagnosticReport() {
        let report = diagnostics.currentDiagnosticReport()
        guard !report.isEmpty else {
            feedback = "复制失败：诊断报告为空"
            return
        }
        UIPasteboard.general.string = report
        feedback = "已复制诊断报告到剪贴板（\(report.count) 字符）"
        Logging.note("已复制诊断报告（\(report.count) 字符）")
    }

    /// 游戏日志尾部保留上限（512 KB）。
    private static let maxGameLogBytes = 512 * 1024

    /// 导出 R3 常驻 JVM 的 stdout/stderr 脱敏日志 `latestlog.txt`（R3 排障出口）：
    /// 读取 → 取尾部 ≤ 512KB（字节截断，容错解码）→ 二次 `Redaction.sanitize` → 原子写入
    /// `Paths.cacheRoot/applogs-<stamp>.txt` → 打开系统分享面板；失败给明确中文原因。
    private func exportGameLog() {
        let source = Paths.applicationSupportRoot.appendingPathComponent("latestlog.txt")
        guard FileManager.default.fileExists(atPath: source.path) else {
            feedback = "未找到 latestlog.txt（可能尚未启动过游戏，或 JVM 还没开始输出日志）"
            return
        }
        do {
            let data = try Data(contentsOf: source)
            let tail = Self.tailBytes(of: data, maxBytes: Self.maxGameLogBytes)
            let truncated = tail.count < data.count
            // 按字节截断可能切到多字节 UTF-8 开头，用容错解码避免崩溃。
            let decoded = String(decoding: tail, as: UTF8.self)
            let sanitized = Redaction.sanitize(decoded)
            var lines: [String] = []
            lines.append("=== FCL-CE 游戏日志 latestlog.txt（已脱敏，尾部截断可能） ===")
            lines.append("版本：\(FeedbackBundleService.versionText)")
            lines.append(truncated
                ? "说明：原文 \(data.count) 字节，仅保留尾部 \(tail.count) 字节（UTF-8 多字节字符可能被截断，已容错解码）"
                : "说明：原文 \(data.count) 字节（完整导出）")
            lines.append("--- 日志内容 ---")
            lines.append(sanitized)
            let payload = Data(lines.joined(separator: "\n").utf8)
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let target = Paths.cacheRoot.appendingPathComponent("applogs-\(stamp).txt")
            try AtomicFile.write(payload, to: target)
            feedback = "已生成游戏日志：\(target.lastPathComponent)（\(payload.count) 字节，已打开系统分享面板）"
            shareItems = [target]
            showShareSheet = true
            Logging.note("游戏日志已导出并打开分享面板：\(target.lastPathComponent)（\(payload.count) 字节，截断=\(truncated)）")
        } catch {
            feedback = "导出失败：\(error.localizedDescription)"
        }
    }

    /// 取字节尾部（不切字符串，交给 `String(decoding:as:)` 容错解码）。
    private static func tailBytes(of data: Data, maxBytes: Int) -> Data {
        guard maxBytes > 0, data.count > maxBytes else { return data }
        return data.suffix(maxBytes)
    }
}
