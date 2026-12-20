import SwiftUI

/// 管理页：汇总模组 / 世界 / 蓝图三类索引数量（数据来自各 Store 骨架）。
struct ManageHomeView: View {
    @StateObject private var mods = ModStore()
    @StateObject private var worlds = WorldStore()
    @StateObject private var blueprints = BlueprintStore()

    private var allModCount: Int {
        mods.grouped.values.reduce(0) { $0 + $1.count }
    }

    private var allWorldCount: Int {
        worlds.grouped.values.reduce(0) { $0 + $1.count }
    }

    private var allBlueprintCount: Int {
        blueprints.grouped.values.reduce(0) { $0 + $1.count }
    }

    var body: some View {
        NavigationView {
            List {
                countRow(icon: "cube.transparent", title: "模组", count: allModCount)
                countRow(icon: "map", title: "世界", count: allWorldCount)
                countRow(icon: "square.grid.3x3", title: "蓝图", count: allBlueprintCount)
                Section {
                    Text("导入 / 依赖求解将在 T04–T05 接入。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("管理")
        }
    }

    private func countRow(icon: String, title: String, count: Int) -> some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Text("\(count)")
                .foregroundStyle(.secondary)
        }
    }
}
