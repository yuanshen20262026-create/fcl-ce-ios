import SwiftUI

/// 根视图：最底层铺主题背景（渐变 / 系统 / 图片 / 内置壁纸循环视频），
/// 上层是自绘三栏壳 `ShellContainerView`（替换 v0.3.x 的 `TabView`），并注入共享容器与主题 Store。
struct ContentView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var themeStore: ThemeStore

    var body: some View {
        ZStack {
            ThemeBackgroundView(settings: themeStore.settings)
                .ignoresSafeArea()
            ShellContainerView()
                .background(Color.clear)
        }
        // S-05（v0.3.0）：UI 缩放六档经 iOS 15 可用的 dynamicTypeSize 映射生效（75%~200%）。
        .dynamicTypeSize(UIScale.dynamicTypeSize(for: themeStore.settings.uiScale))
        .environmentObject(bootstrap)
        .environmentObject(container)
        .environmentObject(themeStore)
        // v0.4.0：版本清单视图模型（下载页「游戏」标签与版本页共用唯一实例）。
        .environmentObject(container.versionCatalogStore)
    }
}
