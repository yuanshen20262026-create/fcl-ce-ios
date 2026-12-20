import SwiftUI

/// 版本详情 + 快速切换/收藏（V-10/V-11）。
struct VersionDetailView: View {
    @EnvironmentObject private var container: AppContainer
    let profile: LauncherProfile

    var body: some View {
        List {
            Section("实例信息") {
                detailRow("名称", profile.title)
                detailRow("游戏版本", profile.minecraftVersion)
                detailRow("加载器", profile.loader.displayName)
                detailRow("创建时间", DateFormatting.display(profile.createdAt))
                if let launched = profile.lastLaunchedAt {
                    detailRow("最近启动", DateFormatting.relative(launched))
                }
                if let renderer = profile.rendererOverride {
                    detailRow("渲染覆盖", renderer.rawValue)
                }
            }
            Section {
                Button(action: toggleFavorite) {
                    Label(profile.isFavorite ? "取消收藏" : "收藏置顶",
                          systemImage: profile.isFavorite ? "star.fill" : "star")
                }
                NavigationLink("版本设置") {
                    VersionSettingsView(profile: profile)
                        .environmentObject(container)
                }
            }
            Section {
                Text("从本页可快速切换渲染/内存等设置。游戏执行仍为「仅启动器模式」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("版本详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// iOS 15 兼容的键值行（不使用 iOS 16 的 LabeledContent）。
    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }

    private func toggleFavorite() {
        try? container.profileStore.toggleFavorite(identifier: profile.identifier)
    }
}
