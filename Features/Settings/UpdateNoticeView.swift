import SwiftUI
import UIKit

/// 更新提示（四态：检查中 / 已是最新 / 发现新版本 / 检查失败）。
/// D4 决策：iOS 侧载版不做应用内自更新，只给提示、IPA 下载链接与侧载说明。
struct UpdateNoticeView: View {
    /// 四态（失败态绝不显示「已是最新」）。
    enum Phase {
        case checking
        case upToDate(UpdateCheckService.UpdateNotice)
        case available(UpdateCheckService.UpdateNotice)
        case failed(FclError)
    }

    @State private var phase: Phase = .checking
    @State private var copiedIPA = false
    @State private var showAssertions = false

    private let checker = UpdateCheckService.shared

    private static let policyAssertions = UpdateCheckPolicy.assertions()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch phase {
                case .checking:
                    checkingCard
                case .upToDate(let notice):
                    upToDateCard(notice)
                case .available(let notice):
                    availableCard(notice)
                case .failed(let error):
                    failedCard(error)
                }
                assertionsSection
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("检查更新")
        .task {
            await runCheck()
        }
    }

    // MARK: - 四态卡片

    private var checkingCard: some View {
        let mirrorCount = UpdateCheckPolicy.mirrorURLs(prefersChinese: UpdateCheckPolicy.prefersChinese()).count
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在检查更新（依次尝试 \(mirrorCount) 个镜像）…")
                    .font(.headline)
            }
            Text("镜像顺序：jsDelivr → fastly → raw.githubusercontent → gh-proxy；每个镜像最多 6 秒，总预算 15 秒。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func upToDateCard(_ notice: UpdateCheckService.UpdateNotice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(notice.title, systemImage: "checkmark.seal")
                .font(.title3.bold())
            Text("当前版本：\(notice.currentVersion)")
            Text("最新版本：\(notice.latestVersion)")
            if let releaseDate = notice.releaseDate, !releaseDate.isEmpty {
                Text("发布日期：\(releaseDate)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(notice.message)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let url = URL(string: notice.documentURL) {
                Link("打开官方发布页 / 侧载文档", destination: url)
            }
            Button("重新检查") {
                Task { await runCheck() }
            }
            .buttonStyle(.bordered)
            Text("iOS 侧载版不提供应用内自动更新，请手动下载 IPA 并用 TrollStore 重装。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func availableCard(_ notice: UpdateCheckService.UpdateNotice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(notice.title, systemImage: "arrow.down.circle.fill")
                .font(.title3.bold())
                .foregroundStyle(.green)
            Text("\(notice.currentVersion) → \(notice.latestVersion)")
                .font(.subheadline.bold())
            if let releaseDate = notice.releaseDate, !releaseDate.isEmpty {
                Text("发布日期：\(releaseDate)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(notice.message)
                .font(.footnote)
                .foregroundStyle(.secondary)

            if let ipaURL = notice.ipaURL, let url = URL(string: ipaURL) {
                Divider()
                Link("下载 IPA（系统浏览器打开）", destination: url)
                    .font(.subheadline.bold())
                Text(ipaURL)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Button(copiedIPA ? "已复制 IPA 链接" : "复制 IPA 链接") {
                    UIPasteboard.general.string = ipaURL
                    copiedIPA = true
                    Logging.note("已复制 IPA 链接到剪贴板（用户主动操作）")
                }
                .buttonStyle(.bordered)
            } else {
                Text("该版本条目未提供可用的 .ipa 链接，不提供下载按钮。")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Divider()
            Text("侧载说明（本应用不自动安装）")
                .font(.subheadline.bold())
            Text("· TrollStore 设备：下载 IPA 后用 TrollStore 覆盖安装。\n· iOS 17.0.1 及以上：使用 AltStore / SideStore 重签后安装。\n· 本应用不调用 itms-services、不自动下载、不自动安装。")
                .font(.caption)
                .foregroundStyle(.secondary)

            if let url = URL(string: notice.documentURL) {
                Link("打开官方发布页 / 侧载文档", destination: url)
            }
            Button("重新检查") {
                Task { await runCheck() }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private func failedCard(_ error: FclError) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("检查更新失败", systemImage: "exclamationmark.triangle.fill")
                .font(.title3.bold())
                .foregroundStyle(.orange)
            Text("错误码：\(error.code)")
                .font(.footnote.bold())
            Text(error.reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let suggestion = error.recoverSuggestion, !suggestion.isEmpty {
                Text(suggestion)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("未能确认是否存在新版本（不显示「已是最新」）：以上为真实的失败原因。")
                .font(.caption)
                .foregroundStyle(.orange)
            Button("重试") {
                Task { await runCheck() }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 纯函数自检（默认收起）

    private var assertionsSection: some View {
        let passed = Self.policyAssertions.filter { $0.passed }.count
        let total = Self.policyAssertions.count
        return DisclosureGroup("纯函数自检：\(passed)/\(total) 通过", isExpanded: $showAssertions) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Self.policyAssertions) { assertion in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(assertion.passed ? "✓" : "✗") \(assertion.name)")
                            .font(.caption)
                            .foregroundStyle(assertion.passed ? Color.secondary : Color.orange)
                        if !assertion.detail.isEmpty {
                            Text(assertion.detail)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 动作

    private func runCheck() async {
        phase = .checking
        copiedIPA = false
        let result = await checker.check()
        switch result {
        case .success(let notice):
            if notice.isUpdateAvailable {
                phase = .available(notice)
            } else {
                phase = .upToDate(notice)
            }
        case .failure(let error):
            phase = .failed(error)
            Logging.error("更新检查失败（\(error.code)）：\(error.reason)")
        }
    }
}
