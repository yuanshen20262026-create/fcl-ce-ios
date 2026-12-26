import SwiftUI
import UIKit
import Combine

/// 崩溃诊断页（L-05~L-10）：长日志虚拟滚动（按行索引）+ 诊断结论 + 修复/回退/导出/复制。
/// v0.3.1：回退稳定配置真正写回 `ConfigStore`（经 `SnapshotRollback` 纯函数合并），
/// 新增「复制诊断报告」写剪贴板，反馈包导出接入 `ActivityShareSheet`。
/// v0.3.2（L-05）：日志改为 `Timer`（0.8 秒）增量尾部轮询（`LogTailReader` 偏移读取，
/// 截断/轮转回退从头读），支持开始/暂停跟随并显示「实时跟随中/已暂停」，离开页面停止。
struct CrashDiagnosisView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    @State private var logLines: [String] = []
    @State private var conclusions: [DiagnosisRule] = []
    @State private var feedback = ""
    @State private var shareItems: [Any] = []
    @State private var showShareSheet = false
    // L-05（v0.3.2）：日志实时尾部轮询（增量偏移 + 定时器 + 开始/暂停）。
    @State private var isFollowing = true
    @State private var tailOffset: UInt64 = 0
    @State private var followStatus = "实时跟随中（每 0.8 秒增量读取）"

    private let diagnostics = DiagnosticsService.shared
    private let ruleService = DiagnosticsRuleService.shared
    private let tailTimer = Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()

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

                HStack(spacing: 8) {
                    Button(isFollowing ? "暂停跟随" : "开始跟随") {
                        toggleFollowing()
                    }
                    .buttonStyle(.bordered)
                    Text(followStatus)
                        .font(.caption)
                        .foregroundStyle(isFollowing ? Color.secondary : Color.orange)
                    Spacer()
                }

                HStack(spacing: 12) {
                    Button("一键修复") { quickFix() }
                    Button("回退稳定配置") { rollback() }
                    Button("导出反馈包") { exportFeedback() }
                    Button("复制诊断报告") { copyDiagnosticReport() }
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
            .onAppear(perform: startFollowing)
            .onDisappear(perform: stopFollowing)
            .onReceive(tailTimer) { _ in
                if isFollowing { pollTail() }
            }
            .sheet(isPresented: $showShareSheet) {
                ActivityShareSheet(items: shareItems)
            }
        }
    }

    /// 开始实时跟随：重置偏移并立即读取已有日志。
    private func startFollowing() {
        isFollowing = true
        followStatus = "实时跟随中（每 0.8 秒增量读取）"
        tailOffset = 0
        logLines = []
        pollTail()
    }

    /// 页面关闭/消失时停止轮询（定时器订阅随视图生命周期结束）。
    private func stopFollowing() {
        isFollowing = false
        followStatus = "已暂停（离开页面已停止读取）"
    }

    /// 切换开始 / 暂停跟随。
    private func toggleFollowing() {
        isFollowing.toggle()
        if isFollowing {
            followStatus = "实时跟随中（每 0.8 秒增量读取）"
            pollTail()
        } else {
            followStatus = "已暂停"
        }
    }

    /// 增量读取日志尾部并追加：文件截断/轮转时从头读并清空旧行；始终保留最多 500 行。
    private func pollTail() {
        let result = diagnostics.logTail(channel: .launcher, offset: tailOffset)
        if result.truncated {
            logLines = []
            Logging.note("日志尾部轮询检测到截断/轮转，已从头读取")
        }
        tailOffset = result.newOffset
        if !result.lines.isEmpty {
            logLines.append(contentsOf: result.lines)
            if logLines.count > 500 {
                logLines = Array(logLines.suffix(500))
            }
        }
        conclusions = ruleService.match(logLines.joined(separator: "\n"))
    }

    private func quickFix() {
        var options = container.configStore.configuration.launchOptions
        options.renderer = .automatic
        options.heapMaximumMB = min(options.heapMaximumMB, 1024)
        var config = container.configStore.configuration
        config.launchOptions = options
        do {
            try container.configStore.save(config)
            feedback = "已将渲染器切回自动、最大堆限制到 1024 MB"
        } catch {
            feedback = "修复失败：配置写入失败（\(error.localizedDescription)）"
        }
    }

    /// L-08：定位最新稳定快照 → 纯函数合并启动参数 → 原子写回 ConfigStore，成功/失败都明确反馈。
    private func rollback() {
        let profileId = container.configStore.configuration.activeProfileIdentifier ?? ""
        guard let latest = container.snapshotStore.list(profileId: profileId).first,
              let snapshot = container.snapshotStore.snapshot(id: latest.identifier) else {
            feedback = "回退失败：暂无可回退的稳定快照"
            return
        }
        let current = container.configStore.configuration
        switch SnapshotRollback.apply(snapshot: snapshot, to: current.launchOptions) {
        case .failure(let error):
            feedback = "回退失败：\(error.reason)"
            Logging.error("稳定配置回退失败：\(error.reason)")
        case .success(let applied):
            var next = current
            next.launchOptions = applied.options
            do {
                try container.configStore.save(next)
                feedback = "已回退到稳定快照（\(DateFormatting.display(snapshot.capturedAt))）：\(applied.fieldLabels.joined(separator: "、"))"
                Logging.structured("已回退稳定配置快照", fields: [
                    "snapshot": snapshot.identifier,
                    "fields": applied.fieldLabels.joined(separator: ",")
                ])
            } catch {
                feedback = "回退失败：配置写入失败（\(error.localizedDescription)）"
                Logging.error("稳定配置回退写入失败：\(error.localizedDescription)")
            }
        }
    }

    /// L-09：导出脱敏反馈包后弹出系统分享面板；失败给出明确中文原因。
    private func exportFeedback() {
        do {
            let url = try FeedbackBundleService.shared.exportFile()
            guard FileManager.default.fileExists(atPath: url.path) else {
                feedback = "导出失败：反馈包文件未生成（\(url.lastPathComponent)）"
                return
            }
            feedback = "已生成反馈包：\(url.lastPathComponent)（已打开系统分享面板）"
            shareItems = [url]
            showShareSheet = true
        } catch {
            feedback = "导出失败：\(error.localizedDescription)"
        }
    }

    /// L-10：把当前诊断结论 + 日志尾部生成报告文本并写入剪贴板。
    private func copyDiagnosticReport() {
        let conclusionTexts = conclusions.map { rule -> String in
            rule.remedy.isEmpty ? rule.conclusion : "\(rule.conclusion)（建议：\(rule.remedy)）"
        }
        let report = DiagnosticsService.composeReport(
            versionText: FeedbackBundleService.versionText,
            deviceModel: UIDevice.current.model,
            systemVersion: UIDevice.current.systemVersion,
            conclusions: conclusionTexts,
            logExcerpt: DiagnosticsService.excerpt(logLines.joined(separator: "\n"), maxLines: 80),
            generatedAt: DiagnosticsService.timestamp()
        )
        guard !report.isEmpty else {
            feedback = "复制失败：诊断报告为空"
            return
        }
        UIPasteboard.general.string = report
        feedback = "已复制诊断报告到剪贴板（\(report.count) 字符）"
        Logging.note("崩溃诊断页已复制诊断报告（\(report.count) 字符）")
    }
}
