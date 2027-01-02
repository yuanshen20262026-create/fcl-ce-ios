import SwiftUI

/// 当前选中实例解析：右列版本卡片、侧边栏「管理」回退判定、管理页「游戏设置」分区共用同一口径。
enum ShellSelection {
    /// 优先取配置里的 `activeProfileIdentifier`；配置为空或指向已删除实例时回退到实例列表首个。
    static func currentProfile(profileStore: ProfileStore, configStore: ConfigStore) -> LauncherProfile? {
        let profiles = profileStore.list()
        let activeId = configStore.configuration.activeProfileIdentifier ?? ""
        if !activeId.isEmpty, let matched = profiles.first(where: { $0.identifier == activeId }) {
            return matched
        }
        return profiles.first
    }

    /// 当前选中账户（同样「配置优先，其次首个」）。
    static func currentAccount(accountStore: AccountStore, configStore: ConfigStore) -> Account? {
        let accounts = accountStore.list()
        let activeId = configStore.configuration.activeAccountIdentifier ?? ""
        if !activeId.isEmpty, let matched = accounts.first(where: { $0.identifier == activeId }) {
            return matched
        }
        return accounts.first
    }
}

/// 启动动作控制器：把启动逻辑从 `LaunchView` 抽出来，供右列 / 折叠卡片条 / 侧边栏共用。
/// 说明：`fullScreenCover` 挂在 `ShellContainerView` 上，本类只负责打快照与置上下文。
final class LaunchActionController: ObservableObject {
    /// 非 nil 时以全屏方式展示游戏页（`fullScreenCover(item:)`），点「退出」置回 nil 关闭。
    @Published var launchContext: GameLaunchContext?

    /// 点击「启动」：先打稳定配置快照（L-08），再打开全屏游戏页。
    /// 真正的 `LaunchService.launch` 由 `GameSurfaceView` 等表面就绪后再调用（避免 `R3_SURFACE_UNREGISTERED`）。
    func launch(
        profileId: String,
        profiles: ProfileStore,
        accountStore: AccountStore,
        options: LaunchOptions,
        snapshotStore: LaunchSnapshotStore,
        configStore: ConfigStore
    ) {
        guard !profileId.isEmpty else { return }
        captureStableSnapshot(
            profileId: profileId,
            options: options,
            snapshotStore: snapshotStore,
            configStore: configStore
        )
        launchContext = GameLaunchContext(
            profileId: profileId,
            profiles: profiles,
            accountStore: accountStore,
            options: options
        )
    }

    /// 启动前打稳定配置快照（L-08）；落盘失败只记日志，不阻塞启动，但绝不静默（日志可查）。
    private func captureStableSnapshot(
        profileId: String,
        options: LaunchOptions,
        snapshotStore: LaunchSnapshotStore,
        configStore: ConfigStore
    ) {
        let data = configStore.encodedConfiguration()
        do {
            _ = try snapshotStore.capture(
                profileId: profileId,
                configuration: data,
                rendererTag: options.renderer.rawValue,
                note: "启动前快照",
                options: options
            )
        } catch {
            Logging.error("稳定配置快照保存失败：\(error.localizedDescription)")
        }
    }
}

/// 右侧面板（宽约 25%）：下载进度 + 账户卡片 + 版本卡片 + 启动按钮。
struct ShellRightColumn: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var navigation: ShellNavigationState
    @EnvironmentObject private var launchAction: LaunchActionController

    @State private var showRendererPicker = false
    @State private var showTaskPanel = false

    private var pendingCount: Int {
        container.downloadService.pendingCount()
    }

    var body: some View {
        VStack(spacing: 10) {
            if pendingCount > 0 {
                ShellDownloadBanner(showTaskPanel: $showTaskPanel)
            }
            ShellAccountCard()
            ShellVersionCard()
            Spacer(minLength: 0)
            ShellLaunchButton(showRendererPicker: $showRendererPicker)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.thinMaterial)
        .confirmationDialog("选择渲染器", isPresented: $showRendererPicker, titleVisibility: .visible) {
            ForEach(LaunchOptions.RendererChoice.allCases, id: \.self) { choice in
                Button(choice.rawValue) { applyRenderer(choice) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("长按启动按钮可直接切换渲染器（对齐安卓版）")
        }
        .sheet(isPresented: $showTaskPanel) {
            DownloadTaskPanelView().environmentObject(container)
        }
    }

    private func applyRenderer(_ choice: LaunchOptions.RendererChoice) {
        var config = container.configStore.configuration
        config.launchOptions.renderer = choice
        try? container.configStore.save(config)
        Logging.note("渲染器已切换：\(choice.rawValue)")
    }
}

/// 紧凑模式（iPhone 竖屏）顶部折叠卡片条：把右列内容折叠成可横滑的卡片。
struct ShellFoldedCardStrip: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var launchAction: LaunchActionController

    @State private var showRendererPicker = false
    @State private var showTaskPanel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ShellAccountCard(compact: true)
                        .frame(width: 200)
                    ShellVersionCard(compact: true)
                        .frame(width: 200)
                    ShellLaunchButton(compact: true, showRendererPicker: $showRendererPicker)
                        .frame(width: 132)
                }
                .padding(.horizontal, 2)
            }
            if container.downloadService.pendingCount() > 0 {
                ShellDownloadBanner(showTaskPanel: $showTaskPanel)
            }
        }
        .confirmationDialog("选择渲染器", isPresented: $showRendererPicker, titleVisibility: .visible) {
            ForEach(LaunchOptions.RendererChoice.allCases, id: \.self) { choice in
                Button(choice.rawValue) {
                    var config = container.configStore.configuration
                    config.launchOptions.renderer = choice
                    try? container.configStore.save(config)
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("长按启动按钮可直接切换渲染器（对齐安卓版）")
        }
        .sheet(isPresented: $showTaskPanel) {
            DownloadTaskPanelView().environmentObject(container)
        }
    }
}

// MARK: - 卡片组件

/// 下载进度条（对应安卓 `DownloadSlidePanel` 的波浪进度入口：有任务才出现）。
struct ShellDownloadBanner: View {
    @EnvironmentObject private var container: AppContainer
    @Binding var showTaskPanel: Bool

    var body: some View {
        Button {
            showTaskPanel = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("下载队列").font(.caption).bold()
                    Text("\(container.downloadService.pendingCount()) 项待处理")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.12))
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

/// 账户卡片：头像 + 名称 + 副标题（点 → 账户页）。
struct ShellAccountCard: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var navigation: ShellNavigationState
    var compact: Bool = false

    private var account: Account? {
        ShellSelection.currentAccount(
            accountStore: container.accountStore,
            configStore: container.configStore
        )
    }

    var body: some View {
        Button {
            navigation.open(.account)
        } label: {
            HStack(spacing: 8) {
                AccountAvatarView(
                    account: account,
                    size: compact ? 30 : 40,
                    skinImage: account.flatMap { container.skinPreviewService.loadLocalSkin(for: $0.identifier) }
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(account?.playerName ?? "添加账户")
                        .font(compact ? .caption : .subheadline)
                        .lineLimit(1)
                    Text(account?.kindDisplayName ?? "点击创建或选择账户")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06))
            )
        }
        .buttonStyle(PlainButtonStyle())
        .accessibilityLabel(Text("账户卡片"))
    }
}

/// 版本卡片：图标 + 版本名 + 组件摘要 + 齿轮（点卡片→版本页，点齿轮→该实例设置）。
struct ShellVersionCard: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var navigation: ShellNavigationState
    var compact: Bool = false

    @State private var settingsProfile: LauncherProfile?

    private var profile: LauncherProfile? {
        ShellSelection.currentProfile(
            profileStore: container.profileStore,
            configStore: container.configStore
        )
    }

    private var summary: String {
        guard let profile else { return "尚未选择实例" }
        return "\(profile.minecraftVersion), \(profile.loader.displayName)"
    }

    var body: some View {
        HStack(spacing: 6) {
            Button {
                navigation.open(.version)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: profile?.isFavorite == true ? "star.fill" : "square.stack.3d.up")
                        .font(.system(size: compact ? 14 : 18))
                        .foregroundStyle(profile?.isFavorite == true ? Color.yellow : Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile?.title ?? "未选择版本")
                            .font(compact ? .caption : .subheadline)
                            .lineLimit(1)
                        Text(summary)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(false)

            Button {
                settingsProfile = profile
            } label: {
                Image(systemName: "gearshape")
                    .font(.caption)
                    .foregroundStyle(profile == nil ? Color.secondary : Color.primary)
                    .padding(6)
            }
            .buttonStyle(PlainButtonStyle())
            .disabled(profile == nil)
            .accessibilityLabel(Text("实例设置"))
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06))
        )
        .sheet(item: $settingsProfile) { selected in
            NavigationView {
                VersionSettingsView(profile: selected).environmentObject(container)
            }
            .navigationViewStyle(.stack)
        }
    }
}

/// 启动按钮：点击启动，长按选渲染器（对齐安卓 `MainActivity` 的启动/长按分支）。
struct ShellLaunchButton: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var launchAction: LaunchActionController
    var compact: Bool = false
    @Binding var showRendererPicker: Bool

    private var profile: LauncherProfile? {
        ShellSelection.currentProfile(
            profileStore: container.profileStore,
            configStore: container.configStore
        )
    }

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(profile == nil ? Color.secondary.opacity(0.25) : Color.accentColor)
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                    if !compact {
                        Text("启动游戏").font(.subheadline).bold()
                    }
                }
                .foregroundStyle(.white)
            }
            .frame(height: compact ? 44 : 50)
            .contentShape(Rectangle())
            .onTapGesture { startLaunch() }
            .onLongPressGesture(minimumDuration: 0.4) {
                if profile != nil { showRendererPicker = true }
            }
            if !compact {
                Text("未真机验证，本版仍不能进游戏（长按可切换渲染器）")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
        }
        .opacity(profile == nil ? 0.6 : 1.0)
        .accessibilityLabel(Text("启动游戏"))
    }

    private func startLaunch() {
        guard let profile else { return }
        launchAction.launch(
            profileId: profile.identifier,
            profiles: container.profileStore,
            accountStore: container.accountStore,
            options: container.configStore.configuration.launchOptions,
            snapshotStore: container.snapshotStore,
            configStore: container.configStore
        )
    }
}
