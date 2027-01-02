import Foundation

/// 智能托管开关组（S-13）。
struct SmartAssist: Codable, Hashable {
    var autoRepair: Bool = false
    var autoDependency: Bool = false
    var rendererManaged: Bool = false
    var versionFollow: Bool = false

    static let standard = SmartAssist()
}

/// 应用偏好配置模型（从 ConfigStore.swift 抽出并扩展，Batch A）。
struct AppConfiguration: Codable, Hashable {
    var activeProfileIdentifier: String? = nil
    var activeAccountIdentifier: String? = nil
    var launchOptions: LaunchOptions
    var hideUnintegratedNotice: Bool
    var preferredLanguageTag: String

    // 批次 A 扩展字段
    var theme: ThemeSettings = .standard
    var downloadSource: DownloadSource = .official
    var versionListSource: DownloadSource = .official
    var downloadThreads: Int = 4
    var smartAssist: SmartAssist = .standard
    var ignoreNotch: Bool = false
    var allowScreenshot: Bool = true
    var autoExitAfterLaunch: Bool = false
    var showSkinModel: Bool = true
    var fullscreenInput: Bool = false

    /// v0.3.3（N-09）：第三方多人联机（陶瓦 Terracotta）总开关。
    /// 可选类型 → 旧 `config.json` 缺该字段时解码为 nil（不破坏既有配置）。
    var thirdPartyMultiplayerEnabled: Bool? = nil

    /// v0.4.0：微软登录用 Client ID（**用户自备**，只存本机配置；包内不内嵌任何凭据）。
    var microsoftClientId: String? = nil

    /// v0.4.0：启动页公告是否已隐藏（隐藏后持久化，设置页可恢复）。
    var hideAnnouncement: Bool? = nil

    static let standard = AppConfiguration(
        activeProfileIdentifier: nil,
        activeAccountIdentifier: nil,
        launchOptions: .standard,
        hideUnintegratedNotice: false,
        preferredLanguageTag: "zh-Hans"
    )
}
