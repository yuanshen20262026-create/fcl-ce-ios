import SwiftUI

/// 下载页占位：T04 接入版本目录、模组仓库、断点续传与 SHA1 校验。
struct DownloadHomeView: View {
    var body: some View {
        NavigationView {
            List {
                Section {
                    Label("版本目录", systemImage: "square.stack.3d.down.right")
                    Text("下载引擎将在 T04 接入：支持官方清单、断点续传与 SHA1 校验。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Text("当前队列：0")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("下载")
        }
    }
}
