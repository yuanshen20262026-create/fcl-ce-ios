import SwiftUI

/// 崩溃诊断页（L-05~L-10）：长日志虚拟滚动（按行索引）+ 诊断结论 + 修复/回退/导出。
struct CrashDiagnosisView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    @State private var logLines: [String] = []
    @State private var conclusions: [DiagnosisRule] = []
    @State private var feedback = ""

    private let diagnostics = DiagnosticsService.shared
    private let ruleService = DiagnosticsRuleService.shared

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 10) {
                Section {
                    Text("诊断结论").font(.headline)
                    if conclusions.isEmpty {
                        Text("未匹配到已知问题。").font(.footnote).foregroundStyle(.secondary)
                    } else {
                        ForEach(conclusions) { rule in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rule.conclusion).font(.footnote)
                                if !rule.remedy.isEmpty {
                                    Text("建议：\(rule.remedy)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                Divider()

                // LazyVStack 虚拟化：避免整份日志一次性入内存。
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(logLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: .infinity)

                HStack(spacing: 12) {
                    Button("一键修复") { quickFix() }
                    Button("回退稳定配置") { rollback() }
                    Button("导出反馈包") { exportFeedback() }
                }
                .font(.caption)
                if !feedback.isEmpty {
                    Text(feedback).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("崩溃诊断")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        let stream = diagnostics.streamLogs(channel: .launcher)
        Task {
            for await text in stream {
                let lines = text.split(separator: "\n").map(String.init)
                await MainActor.run {
                    logLines = Array(lines.suffix(500))
                    conclusions = ruleService.match(text)
                }
            }
        }
    }

    private func quickFix() {
        var options = container.configStore.configuration.launchOptions
        options.renderer = .automatic
        options.heapMaximumMB = min(options.heapMaximumMB, 1024)
        var config = container.configStore.configuration
        config.launchOptions = options
        try? container.configStore.save(config)
        feedback = "已将渲染器切回自动、最大堆限制到 1024 MB"
    }

    private func rollback() {
        let profileId = container.configStore.configuration.activeProfileIdentifier ?? ""
        guard let latest = container.snapshotStore.list(profileId: profileId).first,
              let snapshot = container.snapshotStore.snapshot(id: latest.identifier) else {
            feedback = "暂无可回退的稳定快照"
            return
        }
        // 快照为配置二进制；此处仅登记回退意图，实际写入由后续批次解析配置结构。
        feedback = "已定位快照（\(DateFormatting.display(snapshot.capturedAt))）；配置回退将在后续批次落地"
    }

    private func exportFeedback() {
        do {
            let url = try FeedbackBundleService.shared.exportFile()
            feedback = "已生成反馈包：\(url.lastPathComponent)"
        } catch {
            feedback = "导出失败：\(error.localizedDescription)"
        }
    }
}
