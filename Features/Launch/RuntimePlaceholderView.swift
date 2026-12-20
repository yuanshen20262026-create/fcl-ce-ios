import SwiftUI

/// 仅启动器模式提示页 + JIT 引导链接（L-12/D-04/S-01）。
struct RuntimePlaceholderView: View {
    @State private var showGuide = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wrench")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text("仅启动器模式")
                .font(.headline)
            Text("当前版本为最小可运行骨架：界面与数据层可用，Java 运行时、Metal 渲染与 JIT 桥接尚未集成（T03）。")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("查看侧载 / JIT 引导") { showGuide = true }
                .font(.caption)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .sheet(isPresented: $showGuide) {
            NavigationView {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("侧载与 JIT 引导")
                            .font(.title2.bold())
                        Text("iOS 14.0β2–16.6.1 / 16.7RC / 17.0：用 TrollStore 安装自动获得 JIT。")
                        Text("iOS 17.0.1+：用 AltStore / SideStore 重签，配合外接电脑开启 JIT。")
                        if let url = URL(string: "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5") {
                            Link("官方发布页", destination: url)
                        }
                    }
                    .padding()
                }
                .navigationTitle("JIT 引导")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { showGuide = false }
                    }
                }
            }
        }
    }
}
