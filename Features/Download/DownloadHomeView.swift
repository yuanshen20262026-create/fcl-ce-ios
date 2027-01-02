import SwiftUI

/// 下载页（D-01；v0.4.0 按安卓 `ui_download` 重做）：8 个**等宽**标签 + 内容页。
/// 「游戏」标签 = 版本清单页（`VersionCatalogListView`，可装任意版本）；
/// 任务面板入口从导航栏按钮改为顶部右侧的任务按钮（宽屏时右列也有进度入口）。
struct DownloadHomeView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var selectedCategory: SourceCatalogService.Category = .game
    @State private var showTaskPanel = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                tabBar
                Divider()
                content
            }
            .navigationTitle("下载")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showTaskPanel) {
                DownloadTaskPanelView()
                    .environmentObject(container)
            }
        }
        .navigationViewStyle(.stack)
    }

    /// 8 个等宽标签（顺序与安卓一致：游戏 / 整合包 / 模组 / 蓝图 / 资源包 / 世界 / 光影 / 收藏）。
    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(SourceCatalogService.Category.allCases) { category in
                Button {
                    selectedCategory = category
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: category.iconName)
                            .font(.system(size: 14))
                        Text(category.rawValue)
                            .font(.system(size: 10))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(selectedCategory == category ? Color.accentColor : Color.secondary)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(selectedCategory == category ? Color.accentColor.opacity(0.14) : Color.clear)
                    )
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
        .overlay(alignment: .topTrailing) {
            Button {
                showTaskPanel = true
            } label: {
                Image(systemName: "list.bullet")
                    .font(.caption)
                    .padding(6)
            }
            .accessibilityLabel(Text("下载任务"))
        }
    }

    @ViewBuilder
    private var content: some View {
        if selectedCategory == .game {
            VersionCatalogListView()
        } else {
            SharedCatalogView(category: selectedCategory)
        }
    }
}
