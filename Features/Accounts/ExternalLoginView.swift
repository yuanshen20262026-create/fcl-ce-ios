import SwiftUI

/// 外置登录角色选择 / 令牌刷新（A-03/A-04）：服务器 → 账号密码 → 角色列表。
struct ExternalLoginView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    @State private var username = ""
    @State private var password = ""
    @State private var profiles: [YggdrasilAuthService.GameProfile] = []
    @State private var status = ""
    @State private var isBusy = false

    private var servers: [AuthServer] { container.authServerStore.list() }
    @State private var selectedServerId: String = ""

    private let auth = YggdrasilAuthService.shared

    var body: some View {
        NavigationView {
            Form {
                Section("认证服务器") {
                    Picker("服务器", selection: $selectedServerId) {
                        ForEach(servers) { server in
                            Text(server.name).tag(server.identifier)
                        }
                    }
                    .pickerStyle(.menu)
                }
                Section("凭据") {
                    TextField("用户名", text: $username)
                        .textFieldStyle(.roundedBorder)
                    SecureField("密码", text: $password)
                        .textFieldStyle(.roundedBorder)
                }
                Section {
                    Button(action: authenticate) {
                        if isBusy { ProgressView() } else { Text("登录并获取角色") }
                    }
                    .disabled(isBusy || username.isEmpty || password.isEmpty)
                }
                if !profiles.isEmpty {
                    Section("选择角色") {
                        ForEach(profiles) { profile in
                            Button(profile.name) { select(profile) }
                        }
                    }
                }
                Section("状态") {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("外置登录")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear {
                if selectedServerId.isEmpty { selectedServerId = servers.first?.identifier ?? "" }
            }
        }
    }

    private func authenticate() {
        guard let server = servers.first(where: { $0.identifier == selectedServerId }) else {
            status = "请先选择服务器"
            return
        }
        isBusy = true
        status = "正在认证…"
        Task {
            let result = await auth.authenticate(server: server, username: username, password: password)
            await MainActor.run {
                isBusy = false
                switch result {
                case .success(let list):
                    profiles = list
                    status = list.isEmpty ? "未找到角色" : "请选择角色"
                case .failure(let error):
                    status = "失败：\(error.reason)"
                }
            }
        }
    }

    private func select(_ profile: YggdrasilAuthService.GameProfile) {
        guard let server = servers.first(where: { $0.identifier == selectedServerId }) else { return }
        let account = auth.makeAccount(profile: profile, server: server)
        try? container.accountStore.upsert(account)
        status = "已添加账户：\(profile.name)"
        presentationMode.wrappedValue.dismiss()
    }
}
