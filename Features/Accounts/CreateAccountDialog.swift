import SwiftUI

/// 创建账户弹窗（对齐安卓 `CreateAccountDialog`）：三种账户各用独立内容，不共用一张表单。
/// - 离线：名称输入 + 校验（非空 / 去首尾空格 / 重名提示），不再自动拼 `PlayerN`；
/// - 微软：设备码界面（`MicrosoftLoginPanel`）；
/// - 外置：服务器（只读）+ 用户名密码 + 角色选择（`ExternalLoginForm`）。
struct CreateAccountDialog: View {
    enum Mode: String, CaseIterable, Identifiable {
        case offline = "离线"
        case microsoft = "微软"
        case external = "外置"

        var id: String { rawValue }
    }

    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    /// 打开时的默认类型（由账户页左列入口决定）。
    var initialMode: Mode = .offline
    /// 外置登录预设服务器（由左列服务器条目传入）。
    var presetServer: AuthServer? = nil

    @State private var mode: Mode = .offline
    @State private var offlineName: String = ""
    @State private var offlineError: String = ""
    @State private var selectedServerId: String = ""

    private var servers: [AuthServer] { container.authServerStore.list() }

    private var activeServer: AuthServer? {
        if let presetServer { return presetServer }
        return servers.first(where: { $0.identifier == selectedServerId }) ?? servers.first
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("账户类型", selection: $mode) {
                    ForEach(Mode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                Divider()

                switch mode {
                case .offline:
                    offlineContent
                case .microsoft:
                    MicrosoftLoginPanel(onCompleted: { presentationMode.wrappedValue.dismiss() })
                        .environmentObject(container)
                case .external:
                    externalContent
                }
            }
            .navigationTitle("创建账户")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear {
                mode = initialMode
                selectedServerId = presetServer?.identifier ?? servers.first?.identifier ?? ""
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 离线账户

    private var offlineContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("离线账户")
                    .font(.subheadline.bold())
                Text("离线账户只在本机使用，不发任何网络请求。名称会用作游戏内玩家名。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("玩家名（例如 Steve）", text: $offlineName)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !offlineError.isEmpty {
                    Text(offlineError)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Button {
                    createOffline()
                } label: {
                    Label("创建离线账户", systemImage: "person.crop.circle.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Text("创建后可在账户卡片里打开「皮肤」进行本地皮肤编辑（Steve / Alex + 预览）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    private func createOffline() {
        offlineError = ""
        let trimmed = offlineName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            offlineError = "请填写玩家名（不能为空白）"
            return
        }
        let existing = container.accountStore.list()
        if existing.contains(where: { $0.playerName.lowercased() == trimmed.lowercased() }) {
            offlineError = "已存在同名账户「\(trimmed)」，请换一个名称"
            return
        }
        let account = AuthService.shared.createOffline(playerName: trimmed)
        do {
            try container.accountStore.upsert(account)
        } catch {
            offlineError = "创建失败：\(error.localizedDescription)"
            return
        }
        var config = container.configStore.configuration
        config.activeAccountIdentifier = account.identifier
        try? container.configStore.save(config)
        Logging.note("离线账户已创建：\(trimmed)")
        presentationMode.wrappedValue.dismiss()
    }

    // MARK: - 外置账户

    private var externalContent: some View {
        VStack(spacing: 0) {
            if servers.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "server.rack").font(.title2).foregroundStyle(.secondary)
                    Text("尚未添加认证服务器")
                        .font(.footnote)
                    Text("请先在账户页左列点「添加认证服务器」，再回到这里登录。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                Spacer()
            } else if let server = activeServer {
                if presetServer == nil {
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
                }
                ExternalLoginForm(server: server, onCompleted: {
                    presentationMode.wrappedValue.dismiss()
                })
                .environmentObject(container)
            }
        }
    }
}
