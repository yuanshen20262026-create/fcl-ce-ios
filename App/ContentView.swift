import SwiftUI

/// 根视图：最底层铺主题背景（渐变 / 系统 / 图片 / 内置壁纸循环视频），
/// 上层为 TabView 承载八个功能域页面，注入共享容器与主题 Store。
struct ContentView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var themeStore: ThemeStore

    var body: some View {
        ZStack {
            ThemeBackgroundView(settings: themeStore.settings)
                .ignoresSafeArea()
            TabView {
                LaunchView()
                    .tabItem { Label("启动", systemImage: "play.circle") }
                VersionListView()
                    .tabItem { Label("版本", systemImage: "square.stack.3d.up") }
                DownloadHomeView()
                    .tabItem { Label("下载", systemImage: "arrow.down.circle") }
                ManageHomeView()
                    .tabItem { Label("管理", systemImage: "folder") }
                AccountListView()
                    .tabItem { Label("账户", systemImage: "person.crop.circle") }
                MultiplayerHomeView()
                    .tabItem { Label("联机", systemImage: "network") }
                ControlPaletteView()
                    .tabItem { Label("工具", systemImage: "wrench.and.screwdriver") }
                SettingsView()
                    .tabItem { Label("设置", systemImage: "gearshape") }
            }
            .background(Color.clear)
        }
        // S-05（v0.3.0）：UI 缩放六档经 iOS 15 可用的 dynamicTypeSize 映射生效（75%~200%）。
        .dynamicTypeSize(UIScale.dynamicTypeSize(for: themeStore.settings.uiScale))
        .environmentObject(bootstrap)
        .environmentObject(container)
        .environmentObject(themeStore)
    }
}
