import SwiftUI
import UIKit

/// 外置登录表单（A-03/A-04/AUTH-05）：服务器（只读）+ 用户名 / 密码 + 角色选择。
/// 被 `CreateAccountDialog`（外置）与 `ExternalLoginView` 复用，不重复实现两份。
struct ExternalLoginForm: View {
    @EnvironmentObject private var container: AppContainer
    /// 目标认证服务器（由账户页左列选定的服务器传入）。
    let server: AuthServer
    /// 成功后回调（用于关闭弹窗）。
    var onCompleted: (() -> Void)? = nil

    @State private var username: String = ""
    @State private var password: String = ""
    @State private var status: String = ""
    @State private var isBusy: Bool = false
    @State private var profiles: [YggdrasilAuthService.GameProfile] = []
    @State private var outcome: YggdrasilAuthOutcome?
    @State private var clientToken: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                serverSection
                credentialSection
                actionSection
                if profiles.count > 1 {
                    roleSection
                }
                statusSection
            }
            .padding()
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("认证服务器")
                .font(.subheadline.bold())
            Text(server.name)
                .font(.footnote)
            Text(server.baseURL)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("在浏览器打开该服务器（注册 / 管理角色）") {
                if let url = URL(string: server.baseURL) {
                    UIApplication.shared.open(url, options: [:], completionHandler: nil)
                }
            }
            .font(.caption)
        }
    }

    private var credentialSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("用户名 / 邮箱", text: $username)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            SecureField("密码", text: $password)
                .textFieldStyle(.roundedBorder)
        }
    }

    private var actionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                authenticate()
            } label: {
                HStack(spacing: 6) {
                    if isBusy { ProgressView() }
                    Text(isBusy ? "正在登录…" : "登录并获取角色")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isBusy || username.isEmpty || password.isEmpty)
            Text("登录成功后会把真实令牌写入本机 Keychain；令牌绝不写日志。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private var roleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("选择角色（\(profiles.count) 个）")
                .font(.subheadline.bold())
            ForEach(profiles) { profile in
                Button {
                    finalize(profile: profile)
                } label: {
                    HStack {
                        Image(systemName: "person.crop.circle")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.name).font(.footnote)
                            Text(profile.identifier)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !status.isEmpty {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Text("外置登录走 authlib-injector / Yggdrasil 公开协议；iOS 侧不内嵌任何第三方鉴权代码。未真机验证。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 流程

    private func authenticate() {
        isBusy = true
        status = "正在认证…"
        profiles = []
        outcome = nil
        let token = AuthProtocol.newClientToken()
        clientToken = token
        Task {
            let result = await YggdrasilAuthService.shared.authenticate(
                server: server,
                username: username,
                password: password,
                clientToken: token
            )
            await MainActor.run {
                isBusy = false
                switch result {
                case .failure(let error):
                    status = error.recoverSuggestion.map { "失败：\(error.reason)；\($0)" } ?? "失败：\(error.reason)"
                case .success(let value):
                    outcome = value
                    let list = YggdrasilAuthService.gameProfiles(from: value)
                    profiles = list
                    if list.isEmpty {
                        status = "认证成功但该账号没有可用角色，请先在服务器网页创建角色"
                        return
                    }
                    if list.count == 1 {
                        finalize(profile: list[0])
                    } else {
                        status = "请选择要使用的角色"
                    }
                }
            }
        }
    }

    private func finalize(profile: YggdrasilAuthService.GameProfile) {
        guard let outcome else {
            status = "认证数据缺失，请重新登录"
            return
        }
        let account = YggdrasilAuthService.shared.makeAccount(
            outcome: outcome,
            profile: profile,
            server: server,
            clientToken: clientToken
        )
        do {
            try container.accountStore.upsert(account)
        } catch {
            status = "账户写入失败：\(error.localizedDescription)"
            return
        }
        var config = container.configStore.configuration
        config.activeAccountIdentifier = account.identifier
        try? container.configStore.save(config)
        status = "已添加外置账户：\(profile.name)"
        Logging.note("外置账户已添加：\(profile.name)")
        onCompleted?()
    }
}

/// 独立弹窗形态（保留给旧调用点）：先选服务器，再进表单。
struct ExternalLoginView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    @State private var selectedServerId: String = ""

    private var servers: [AuthServer] { container.authServerStore.list() }

    private var selectedServer: AuthServer? {
        servers.first(where: { $0.identifier == selectedServerId }) ?? servers.first
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if let server = selectedServer {
                    HStack {
                        Text("服务器").font(.footnote)
                        Picker("服务器", selection: $selectedServerId) {
                            ForEach(servers) { item in
                                Text(item.name).tag(item.identifier)
                            }
                        }
                        .pickerStyle(.menu)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                    ExternalLoginForm(server: server, onCompleted: {
                        presentationMode.wrappedValue.dismiss()
                    })
                    .environmentObject(container)
                } else {
                    Text("尚未添加认证服务器，请先在账户页「添加认证服务器」。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding()
                    Spacer()
                }
            }
            .navigationTitle("外置登录")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear {
                if selectedServerId.isEmpty {
                    selectedServerId = servers.first?.identifier ?? ""
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
