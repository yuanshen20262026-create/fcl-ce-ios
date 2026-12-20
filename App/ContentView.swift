import SwiftUI

/// 根视图：TabView 承载启动 / 版本 / 下载 / 管理 / 账户 / 设置六个功能页。
struct ContentView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap

    var body: some View {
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
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .environmentObject(bootstrap)
    }
}
