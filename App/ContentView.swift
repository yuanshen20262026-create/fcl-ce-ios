import SwiftUI

/// 根视图：TabView 承载八个功能域页面（Batch A 由 6 页扩为 8 页）。
/// 联机/工具页当前为内联占位，TODO(Batch D) 替换为完整功能视图。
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
            multiplayerTab
                .tabItem { Label("联机", systemImage: "network") }
            toolsTab
                .tabItem { Label("工具", systemImage: "wrench.and.screwdriver") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
    }

    /// TODO(Batch D)：替换为 MultiplayerHomeView。
    private var multiplayerTab: some View {
        NavigationView {
            List {
                Label("多人联机教程入口", systemImage: "book")
                Text("局域网开房 / 加入与节点配置将在后续批次接入。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("联机")
        }
    }

    /// TODO(Batch D)：替换为 Controls 域的触控布局编辑器。
    private var toolsTab: some View {
        NavigationView {
            List {
                Label("触控布局编辑器", systemImage: "hand.tap")
                Text("布局编辑与分享码将在后续批次接入。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .navigationTitle("工具")
        }
    }
}
