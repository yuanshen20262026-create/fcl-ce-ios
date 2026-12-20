import SwiftUI

/// 日志导出 / 缓存清理（S-02/S-03）。
struct DiagnosticsExportView: View {
    @State private var feedback = ""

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
                Button("导出反馈包") {
                    do {
                        let url = try FeedbackBundleService.shared.exportFile()
                        feedback = "已导出：\(url.lastPathComponent)"
                    } catch {
                        feedback = "导出失败：\(error.localizedDescription)"
                    }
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
    }
}
