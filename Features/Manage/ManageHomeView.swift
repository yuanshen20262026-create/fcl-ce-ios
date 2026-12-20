import SwiftUI

/// 管理页：模组/世界/蓝图/资源包/光影/整合包六类入口（各计数来自共享 Store）。
struct ManageHomeView: View {
    @EnvironmentObject private var container: AppContainer

    private var allModCount: Int { container.modStore.grouped.values.reduce(0) { $0 + $1.count } }
    private var allWorldCount: Int { container.worldStore.grouped.values.reduce(0) { $0 + $1.count } }
    private var allBlueprintCount: Int { container.blueprintStore.grouped.values.reduce(0) { $0 + $1.count } }
    private var allResourcePackCount: Int { container.resourcePackStore.list().count }
    private var allShaderPackCount: Int { container.shaderPackStore.list().count }
    private var allModpackCount: Int { container.modpackStore.list().count }

    var body: some View {
        NavigationView {
            List {
                NavigationLink(destination: ModListView().environmentObject(container)) {
                    countRow(icon: "cube.transparent", title: "模组", count: allModCount)
                }
                NavigationLink(destination: WorldListView().environmentObject(container)) {
                    countRow(icon: "map", title: "世界", count: allWorldCount)
                }
                NavigationLink(destination: BlueprintListView().environmentObject(container)) {
                    countRow(icon: "square.grid.3x3", title: "蓝图", count: allBlueprintCount)
                }
                NavigationLink(destination: ResourcePackListView().environmentObject(container)) {
                    countRow(icon: "paintbrush", title: "资源包", count: allResourcePackCount)
                }
                NavigationLink(destination: ShaderPackListView().environmentObject(container)) {
                    countRow(icon: "sparkles", title: "光影", count: allShaderPackCount)
                }
                NavigationLink(destination: ModpackListView().environmentObject(container)) {
                    countRow(icon: "square.stack.3d.up", title: "整合包", count: allModpackCount)
                }
            }
            .navigationTitle("管理")
        }
    }

    private func countRow(icon: String, title: String, count: Int) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text("\(count)").foregroundStyle(.secondary)
        }
    }
}
