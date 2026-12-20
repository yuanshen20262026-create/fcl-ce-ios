import SwiftUI
import UIKit
import AuthenticationServices

/// 微软 OAuth 登录（A-02）：进度/取消 + Client ID 输入。
struct MicrosoftLoginView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode
    @State private var clientId = ""
    @State private var status = "请输入自有微软 OAuth Client ID"
    @State private var isBusy = false

    private let auth = AuthService.shared

    var body: some View {
        NavigationView {
            Form {
                Section("Client ID") {
                    TextField("应用（客户端）ID", text: $clientId)
                        .textFieldStyle(.roundedBorder)
                    Text("不内嵌第三方凭据；请填入你自己在 Azure 注册的 Client ID。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button(action: startLogin) {
                        if isBusy { ProgressView() } else { Text("开始登录") }
                    }
                    .disabled(isBusy || clientId.isEmpty)
                }
                Section("状态") {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("微软登录")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
    }

    private func startLogin() {
        isBusy = true
        status = "正在打开授权页面…"
        guard let anchor = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) else {
            status = "无法获取窗口，登录取消"
            isBusy = false
            return
        }
        auth.signInWithMicrosoft(from: anchor, clientId: clientId) { result in
            DispatchQueue.main.async {
                isBusy = false
                switch result {
                case .success(let account):
                    try? container.accountStore.upsert(account)
                    status = "登录成功：\(account.playerName)"
                    presentationMode.wrappedValue.dismiss()
                case .cancelled:
                    status = "已取消登录"
                case .failed(let error):
                    status = "失败：\(error.reason)"
                }
            }
        }
    }
}
