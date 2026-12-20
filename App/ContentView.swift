import SwiftUI

/// 根视图：TabView 承载八个功能域页面，注入共享容器。
struct ContentView: View {
    @EnvironmentObject private var bootstrap: AppBootstrap
    @EnvironmentObject private var container: AppContainer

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
            MultiplayerHomeView()
                .tabItem { Label("联机", systemImage: "network") }
            ControlPaletteView()
                .tabItem { Label("工具", systemImage: "wrench.and.screwdriver") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .environmentObject(bootstrap)
        .environmentObject(container)
    }
}
