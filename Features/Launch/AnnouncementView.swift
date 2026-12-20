import SwiftUI

/// 固定非官方声明公告（L-11）：本地内置，不含远程接口。
struct AnnouncementView: View {
    private let officialURL = "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label("社区非官方版声明", systemImage: "exclamationmark.shield")
                    .font(.title3.bold())
                Text("本应用为社区开发的非官方版，与 FCL-Team 官方无关。")
                Text("原项目署名：FCL-Team。本项目遵循 GPL-3.0 开源。")
                if let url = URL(string: officialURL) {
                    Link("官方发布地址", destination: url)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("公告")
    }
}
