import SwiftUI
import UIKit

/// 账户页（A-01~A-04；v0.4.0 按安卓 `ui_account` 重做）：
/// - 左列约 30%：「创建账户」标题 + 离线 + 微软 + 认证服务器列表 + 「添加认证服务器」；
/// - 右列约 70%：账户卡片列表（选中圆点 / 头像 / 名称 / 类型或服务器名 / 刷新 / 复制 UUID / 编辑 / 皮肤 / 删除）。
/// 窄屏（iPhone 竖屏）时左列自动折成顶部按钮区，避免横向溢出。
struct AccountListView: View {
    @EnvironmentObject private var container: AppContainer

    @State private var showCreateDialog = false
    @State private var dialogMode: CreateAccountDialog.Mode = .offline
    @State private var dialogServer: AuthServer?
    @State private var showServerManager = false
    @State private var editingAccount: Account?
    @State private var skinAccount: Account?
    @State private var renameText = ""
    @State private var busyAccountId: String?
    @State private var feedback = ""

    private var accounts: [Account] { container.accountStore.list() }
    private var servers: [AuthServer] { container.authServerStore.list() }

    private var activeAccountId: String? {
        container.configStore.configuration.activeAccountIdentifier
    }

    var body: some View {
        NavigationView {
            GeometryReader { proxy in
                let wide = proxy.size.width >= 520
                Group {
                    if wide {
                        HStack(alignment: .top, spacing: 0) {
                            leftColumn
                                .frame(width: max(150, proxy.size.width * 0.30))
                            Divider()
                            rightColumn
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 0) {
                            compactLeftBar
                            Divider()
                            rightColumn
                        }
                    }
                }
            }
            .navigationTitle("账户")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showCreateDialog) {
                CreateAccountDialog(initialMode: dialogMode, presetServer: dialogServer)
                    .environmentObject(container)
            }
            .sheet(isPresented: $showServerManager) {
                NavigationView {
                    AuthServerListView()
                        .environmentObject(container)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { showServerManager = false }
                            }
                        }
                }
                .navigationViewStyle(.stack)
            }
            .sheet(item: $editingAccount) { account in
                renameSheet(for: account)
            }
            .sheet(item: $skinAccount) { account in
                NavigationView {
                    SkinEditorView(account: account)
                        .environmentObject(container)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("关闭") { skinAccount = nil }
                            }
                        }
                }
                .navigationViewStyle(.stack)
            }
            .onAppear {
                autoRefreshIfNeeded()
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 左列

    private var leftColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("创建账户")
                    .font(.subheadline.bold())
                Divider()
                entryButton(title: "离线账户", icon: "person.crop.circle") {
                    dialogMode = .offline
                    dialogServer = nil
                    showCreateDialog = true
                }
                entryButton(title: "微软账户", icon: "person.badge.key") {
                    dialogMode = .microsoft
                    dialogServer = nil
                    showCreateDialog = true
                }
                Divider()
                Text("认证服务器")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if servers.isEmpty {
                    Text("尚无认证服务器")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(servers) { server in
                        entryButton(
                            title: server.name,
                            subtitle: server.baseURL,
                            icon: "server.rack"
                        ) {
                            dialogMode = .external
                            dialogServer = server
                            showCreateDialog = true
                        }
                    }
                }
                entryButton(title: "添加认证服务器", icon: "plus.circle") {
                    showServerManager = true
                }
                if !feedback.isEmpty {
                    Text(feedback)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
        }
    }

    /// 窄屏：把左列压成一行按钮 + 服务器入口。
    private var compactLeftBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                entryButton(title: "离线账户", icon: "person.crop.circle") {
                    dialogMode = .offline
                    dialogServer = nil
                    showCreateDialog = true
                }
                entryButton(title: "微软账户", icon: "person.badge.key") {
                    dialogMode = .microsoft
                    dialogServer = nil
                    showCreateDialog = true
                }
                entryButton(title: "添加认证服务器", icon: "plus.circle") {
                    showServerManager = true
                }
                ForEach(servers) { server in
                    entryButton(title: server.name, icon: "server.rack") {
                        dialogMode = .external
                        dialogServer = server
                        showCreateDialog = true
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    private func entryButton(
        title: String,
        subtitle: String? = nil,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.footnote)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.footnote).lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - 右列

    private var rightColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("账户（\(accounts.count)）")
                    .font(.subheadline.bold())
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                if accounts.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("还没有账户").font(.footnote)
                        Text("用左侧入口创建离线 / 微软正版 / 外置认证账户。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else {
                    ForEach(accounts) { account in
                        accountCard(account)
                            .padding(.horizontal, 12)
                    }
                }
            }
            .padding(.bottom, 16)
        }
    }

    private func accountCard(_ account: Account) -> some View {
        let selected = account.identifier == activeAccountId
        let skinImage = container.skinPreviewService.loadLocalSkin(for: account.identifier)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    select(account)
                } label: {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel(Text(selected ? "已选中账户" : "选择账户"))

                AccountAvatarView(account: account, size: 40, skinImage: skinImage)

                VStack(alignment: .leading, spacing: 2) {
                    Text(account.playerName).font(.headline).lineLimit(1)
                    Text(account.kindDisplayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Text(account.identifier)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if busyAccountId == account.identifier {
                    ProgressView()
                }
            }
            HStack(spacing: 6) {
                cardButton("刷新", icon: "arrow.clockwise") { refresh(account) }
                cardButton("复制 UUID", icon: "doc.on.doc") { copyUUID(account) }
                cardButton("编辑", icon: "pencil") { editingAccount = account }
                cardButton("皮肤", icon: "photo") { skinAccount = account }
                cardButton("删除", icon: "trash") { delete(account) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
    }

    private func cardButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.caption)
                Text(title)
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
        }
        .buttonStyle(PlainButtonStyle())
        .disabled(busyAccountId != nil)
    }

    // MARK: - 改名弹窗

    private func renameSheet(for account: Account) -> some View {
        NavigationView {
            Form {
                Section("玩家名") {
                    TextField("名称", text: $renameText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Section {
                    Button("保存") { commitRename(account) }
                    Button("取消") { editingAccount = nil }
                }
            }
            .navigationTitle("编辑账户")
            .onAppear { renameText = account.playerName }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 账户操作

    private func select(_ account: Account) {
        var config = container.configStore.configuration
        config.activeAccountIdentifier = account.identifier
        try? container.configStore.save(config)
        feedback = "当前账户：\(account.playerName)"
    }

    private func copyUUID(_ account: Account) {
        UIPasteboard.general.string = account.identifier
        feedback = "已复制 \(account.playerName) 的 UUID"
    }

    private func commitRename(_ account: Account) {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            feedback = "名称不能为空"
            return
        }
        let duplicated = container.accountStore.list().contains {
            $0.identifier != account.identifier
                && $0.playerName.lowercased() == trimmed.lowercased()
        }
        if duplicated {
            feedback = "已存在同名账户「\(trimmed)」"
            return
        }
        do {
            try container.accountStore.rename(id: account.identifier, to: trimmed)
            feedback = "已改名为 \(trimmed)"
            editingAccount = nil
        } catch {
            feedback = "改名失败：\(error.localizedDescription)"
        }
    }

    private func delete(_ account: Account) {
        do {
            try container.accountStore.remove(identifier: account.identifier)
        } catch {
            feedback = "删除失败：\(error.localizedDescription)"
            return
        }
        // 同步清理本地皮肤文件。
        _ = container.skinPreviewService.deleteLocalSkin(for: account.identifier)
        if activeAccountId == account.identifier {
            var config = container.configStore.configuration
            config.activeAccountIdentifier = nil
            try? container.configStore.save(config)
        }
        feedback = "已删除账户：\(account.playerName)"
    }

    private func refresh(_ account: Account) {
        busyAccountId = account.identifier
        feedback = "正在刷新令牌…"
        Task {
            let result = await AuthService.shared.refresh(
                account: account,
                accountStore: container.accountStore,
                configStore: container.configStore
            )
            await MainActor.run {
                busyAccountId = nil
                switch result {
                case .success(let updated):
                    feedback = "令牌已刷新：\(updated.playerName)"
                case .failure(let error):
                    if let suggestion = error.recoverSuggestion, !suggestion.isEmpty {
                        feedback = "刷新失败：\(error.reason)；\(suggestion)"
                    } else {
                        feedback = "刷新失败：\(error.reason)"
                    }
                }
            }
        }
    }

    /// 当前账户令牌过期时自动刷新一次（只针对非离线账户）。
    private func autoRefreshIfNeeded() {
        guard let activeId = activeAccountId,
              let account = container.accountStore.account(for: activeId),
              account.kind != .offline,
              account.tokenIsExpired() else { return }
        refresh(account)
    }
}

/// 账户头像：有本地皮肤取纹理，否则圆形底色 + 首字母。
struct AccountAvatarView: View {
    let account: Account?
    var size: CGFloat = 40
    var skinImage: UIImage? = nil

    var body: some View {
        ZStack {
            if let skinImage {
                Image(uiImage: skinImage)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle().fill(Color.accentColor.opacity(0.15))
                Text(account?.avatarInitial ?? "?")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.primary.opacity(0.12), lineWidth: 1))
    }
}
