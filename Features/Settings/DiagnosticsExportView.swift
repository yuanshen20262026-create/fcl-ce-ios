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
}
