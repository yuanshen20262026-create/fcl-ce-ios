import Foundation
import Combine

/// 依赖装配容器（Batch A）：集中构造 Store/Service 单例并注入环境，
/// 避免各 View 各自 StateObject 造成状态不同步。
final class AppContainer: ObservableObject {
    // 配置与实例
    let configStore = ConfigStore()
    let profileStore = ProfileStore()
    let accountStore = AccountStore()
    let authServerStore = AuthServerStore()

    // 管理域
    let modStore = ModStore()
    let worldStore = WorldStore()
    let blueprintStore = BlueprintStore()
    let layoutStore = LayoutStore()
    let resourcePackStore = ResourcePackStore()
    let shaderPackStore = ShaderPackStore()
    let modpackStore = ModpackStore()
    let modPresetStore = ModPresetStore()

    // 下载与版本
    let downloadTaskStore = DownloadTaskStore()
    let snapshotStore = LaunchSnapshotStore()

    // 联机
    let relayNodeStore = RelayNodeStore()
    let sessionStore = MultiplayerSessionStore()

    // 主题（依赖 ConfigStore）
    lazy var themeStore: ThemeStore = ThemeStore(configStore: configStore)

    /// 共享服务单例（无 UI 依赖）。
    let versionRepository = VersionRepository.shared
    let downloadService = DownloadService.shared
    let launchService = LaunchService.shared
    let diagnosticsService = DiagnosticsService.shared
    let feedbackBundleService = FeedbackBundleService.shared

    // 管理域服务（Batch C）
    let dependencyResolver = DependencyResolver.shared
    let worldBackupService = WorldBackupService.shared
    let modpackService = ModpackService.shared

    // 账户/联机/工具服务（Batch D）
    let authService = AuthService.shared
    let yggdrasilAuthService = YggdrasilAuthService.shared
    let multiplayerService = MultiplayerService.shared
    let diagnosticsRuleService = DiagnosticsRuleService.shared
    let layoutShareCodec = LayoutShareCodec.shared
    let skinPreviewService = SkinPreviewService.shared

    // v0.4.0：版本清单（官方 → BMCL → 缓存三级回退）与微软正版登录（设备码 + 五段交换）
    let versionCatalogService = VersionCatalogService.shared
    let versionCatalogStore = VersionCatalogStore()
    let microsoftAuthService = MicrosoftAuthService.shared

    init() {
        Logging.note("依赖装配容器已构造")
    }
}
