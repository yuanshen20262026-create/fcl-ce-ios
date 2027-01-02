import SwiftUI
import UIKit

/// 微软正版登录（AUTH-01 设备码流程）：验证码可复制 + 打开浏览器 + 轮询等待 + 取消。
/// 说明：Client ID 由用户自备（不内嵌任何凭据），本页可直接填写（与「设置 → 启动器」同一字段）。
struct MicrosoftLoginPanel: View {
    @EnvironmentObject private var container: AppContainer
    /// 登录成功回调（由 `CreateAccountDialog` 传入以关闭弹窗）。
    var onCompleted: (() -> Void)? = nil

    @State private var clientIdInput: String = ""
    @State private var stageText: String = "点击开始后获取验证码"
    @State private var userCode: String = ""
    @State private var verificationUri: String = ""
    @State private var statusMessage: String = ""
    @State private var isRunning: Bool = false
    @State private var didCopy: Bool = false
    @State private var pollTask: Task<Void, Never>?

    private var savedClientId: String {
        container.configStore.microsoftClientId
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                clientIdSection
                if !userCode.isEmpty {
                    deviceCodeSection
                }
                if !verificationUri.isEmpty {
                    Button {
                        AuthService.shared.openVerificationPage(urlString: verificationUri)
                    } label: {
                        Label("打开浏览器完成确认", systemImage: "safari")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                actionSection
                statusSection
            }
            .padding()
        }
        .onAppear {
            clientIdInput = savedClientId
        }
        .onDisappear {
            // 离开页面即停轮询，避免后台空转。
            pollTask?.cancel()
            if isRunning {
                MicrosoftAuthService.shared.cancel()
            }
        }
    }

    // MARK: - Client ID

    private var clientIdSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("微软登录 Client ID（用户自备）")
                .font(.subheadline.bold())
            Text("本应用不内嵌任何第三方 OAuth 凭据。请填入你自己在 Azure 注册的应用（客户端）ID，并开启「允许公共客户端流（设备码）」。")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField("Azure 应用（客户端）ID", text: $clientIdInput)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("保存") {
                    try? container.configStore.updateMicrosoftClientId(clientIdInput)
                    statusMessage = savedClientId.isEmpty ? "未填写 Client ID" : "Client ID 已保存到本机配置"
                }
                .buttonStyle(.bordered)
            }
            Text("该值只存本机 config.json，不进日志、不进诊断包；也可在「设置 → 启动器 → 微软登录 Client ID」修改。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 验证码

    private var deviceCodeSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("设备验证码")
                .font(.subheadline.bold())
            HStack(spacing: 8) {
                Text(userCode)
                    .font(.system(.title2, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
                Button {
                    UIPasteboard.general.string = userCode
                    didCopy = true
                } label: {
                    Label(didCopy ? "已复制" : "复制", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
            }
            Text("请在手机或电脑浏览器打开下面地址，输入上面的验证码：
\(verificationUri)")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    // MARK: - 操作

    private var actionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isRunning {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(stageText).font(.footnote)
                }
                Button("取消登录") { cancelLogin() }
                    .buttonStyle(.bordered)
            } else {
                Button {
                    startLogin()
                } label: {
                    Label("开始微软登录", systemImage: "person.badge.key")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(savedClientId.isEmpty)
                if savedClientId.isEmpty {
                    Text("尚未配置 Client ID：先在上方填入并点「保存」，或到「设置 → 启动器」填写（不静默失败）。")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("登录会依次完成：获取设备码 → 等待浏览器确认 → Xbox 账号校验 → XSTS 授权 → Minecraft 登录 → 拥有校验 → 读取游戏档案。令牌只存本机 Keychain，绝不写入日志。未真机验证。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 流程

    private func startLogin() {
        let clientId = savedClientId
        guard !clientId.isEmpty else {
            statusMessage = MicrosoftAuthService.clientIdMissingError().reason
            return
        }
        isRunning = true
        didCopy = false
        userCode = ""
        verificationUri = ""
        statusMessage = ""
        stageText = MicrosoftAuthStage.deviceCode.label
        pollTask = Task {
            let result = await MicrosoftAuthService.shared.signIn(
                clientId: clientId,
                onDeviceCode: { session in
                    userCode = session.userCode
                    verificationUri = session.verificationUri
                    stageText = MicrosoftAuthStage.tokenPoll.label
                    if let instruction = session.instruction, !instruction.isEmpty {
                        statusMessage = instruction
                    }
                },
                onStage: { stage in
                    stageText = stage.label
                }
            )
            handle(result)
        }
    }

    private func cancelLogin() {
        MicrosoftAuthService.shared.cancel()
        pollTask?.cancel()
        pollTask = nil
        isRunning = false
        stageText = "已取消"
        statusMessage = "已取消微软登录（轮询已停止）"
    }

    private func handle(_ result: Result<MicrosoftExchangeResult, FclError>) {
        isRunning = false
        pollTask = nil
        switch result {
        case .failure(let error):
            stageText = "登录未完成"
            if let suggestion = error.recoverSuggestion, !suggestion.isEmpty {
                statusMessage = "\(error.reason)；\(suggestion)"
            } else {
                statusMessage = error.reason
            }
        case .success(let exchange):
            let account = Account(
                identifier: exchange.profileUUID,
                playerName: exchange.profileName,
                kind: .microsoft,
                accessToken: exchange.mcAccessToken,
                tokenExpiresAt: exchange.expiresAt,
                authServer: nil,
                skinModel: "steve",
                capeHash: nil,
                authServerName: nil,
                refreshToken: exchange.liveRefreshToken,
                clientToken: nil,
                skinFile: nil
            )
            do {
                try container.accountStore.upsert(account)
            } catch {
                statusMessage = "令牌已获取但账户写入失败：\(error.localizedDescription)"
                return
            }
            var config = container.configStore.configuration
            config.activeAccountIdentifier = account.identifier
            try? container.configStore.save(config)
            stageText = "登录完成"
            statusMessage = "已添加微软账户：\(account.playerName)"
            Logging.note("微软账户已添加：\(account.playerName)")
            onCompleted?()
        }
    }
}

/// 独立弹窗形态（保留给旧调用点；账户页新流程使用 `CreateAccountDialog`）。
struct MicrosoftLoginView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            MicrosoftLoginPanel(onCompleted: {
                presentationMode.wrappedValue.dismiss()
            })
            .environmentObject(container)
            .navigationTitle("微软登录")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
