import SwiftUI

/// 离线账户一次性合规提示（A-08）。
struct OfflineNoticeView: View {
    @AppStorage("fclce.offline.notice.accepted") private var accepted = false
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("离线账户提示", systemImage: "info.circle")
                .font(.title3.bold())
            Text("离线账户不会连接微软服务器，也无法使用正版多人游戏服务。")
            Text("凭据仅保存在本机，不会上传。请遵守相关法律法规与游戏服务条款。")
            Toggle("我已了解", isOn: $accepted)
            Button("继续") { presentationMode.wrappedValue.dismiss() }
                .disabled(!accepted)
        }
        .padding()
    }
}
