import SwiftUI

/// 下载页（D-01）：8 标签容器 + 共享下载页模型 + 全局任务面板入口。
struct DownloadHomeView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var selectedCategory: SourceCatalogService.Category = .game
    @State private var showTaskPanel = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // 8 标签横向滚动条
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(SourceCatalogService.Category.allCases) { category in
                            Button(action: { selectedCategory = category }) {
                                VStack(spacing: 4) {
                                    Image(systemName: category.iconName)
                                    Text(category.rawValue).font(.caption)
                                }
                                .foregroundStyle(selectedCategory == category ? .blue : .secondary)
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }

                SharedCatalogView(category: selectedCategory)
            }
            .navigationTitle("下载")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showTaskPanel = true }) {
                        Image(systemName: "list.bullet")
                    }
                }
            }
            .sheet(isPresented: $showTaskPanel) {
                DownloadTaskPanelView()
                    .environmentObject(container)
            }
        }
    }
}
