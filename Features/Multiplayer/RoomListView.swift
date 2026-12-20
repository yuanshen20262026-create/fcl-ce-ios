import SwiftUI
import UIKit

/// 开房 / 加入 + 隧道启停 + 地址复制（N-02/N-05/N-09）。
struct RoomListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var address = ""
    @State private var feedback = ""

    private var accountId: String? { container.configStore.configuration.activeAccountIdentifier }

    var body: some View {
        Form {
            Section("局域网") {
                Button("开启局域网房间") { hostLAN() }
                Text("需同一 Wi-Fi。实际开房依赖运行时网络栈。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("加入服务器") {
                TextField("服务器地址", text: $address)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                Button("加入") { join() }
            }
            Section("中继隧道") {
                Text(MultiplayerService.shared.tunnelStatus())
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote) }
            }
        }
        .navigationTitle("开房 / 加入")
    }

    private func hostLAN() {
        let session = MultiplayerService.shared.hostLAN(accountIdentifier: accountId)
        try? container.sessionStore.upsert(session)
        feedback = "局域网会话已记录；运行时网络栈待接入"
    }

    private func join() {
        switch MultiplayerService.shared.join(address: address, accountIdentifier: accountId) {
        case .success(let session):
            try? container.sessionStore.upsert(session)
            UIPasteboard.general.string = address
            feedback = "已记录并复制地址：\(address)"
        case .failure(let error):
            feedback = "失败：\(error.reason)"
        }
    }
}
