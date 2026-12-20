import SwiftUI

/// 更新提示 + 侧载文档跳转（S-01/D-04/T-14，D4 决策）。
struct UpdateNoticeView: View {
    @State private var notice: UpdateCheckService.UpdateNotice = UpdateCheckService.UpdateNotice(
        currentVersion: "0.2.6",
        latestVersion: "0.2.6",
        title: "检查中",
        message: "",
        documentURL: "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"
    )

    private let checker = UpdateCheckService.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Label(notice.title, systemImage: "arrow.triangle.2.circlepath")
                    .font(.title3.bold())
                Text("当前版本：\(notice.currentVersion)")
                Text("最新版本：\(notice.latestVersion)")
                Text(notice.message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let url = URL(string: notice.documentURL) {
                    Link("打开官方发布页 / 侧载文档", destination: url)
                }
                Text("iOS 侧载版不提供应用内自动更新，请手动下载 IPA 并用 TrollStore 重装。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("检查更新")
        .task {
            if case .success(let result) = await checker.check() {
                notice = result
            }
        }
    }
}
