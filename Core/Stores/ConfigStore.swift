import Foundation
import Combine

/// 配置仓库：JSON 原子写入，并支持以 AsyncStream 观察变化。
/// AppConfiguration 模型已按架构抽取到 Core/Models/AppConfiguration.swift（Batch A）。
final class ConfigStore: ObservableObject {
    @Published var configuration: AppConfiguration = .standard

    private let location: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(location: URL = Paths.configFile) {
        self.location = location
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.encoder = enc
        self.decoder = dec
        loadSilently()
    }

    func load() -> AppConfiguration {
        loadSilently()
        return configuration
    }

    /// 序列化当前配置（v0.3.1：供稳定配置快照落盘复用同一 JSON 编码口径）。
    func encodedConfiguration() -> Data {
        return (try? encoder.encode(configuration)) ?? Data()
    }

    func save(_ configuration: AppConfiguration) throws {
        self.configuration = configuration
        let data = try encoder.encode(configuration)
        try AtomicFile.write(data, to: location)
    }

    /// 局部更新主题设置（S-05~S-09）。
    func updateTheme(_ theme: ThemeSettings) throws {
        var next = configuration
        next.theme = theme
        try save(next)
    }

    /// 局部更新下载源与并发（S-14）。
    func updateDownloadPreferences(source: DownloadSource, threads: Int) throws {
        var next = configuration
        next.downloadSource = source
        next.downloadThreads = max(1, min(16, threads))
        try save(next)
    }

    /// 局部更新第三方多人联机（陶瓦）开关（N-09，v0.3.3）。
    func updateThirdPartyMultiplayer(_ enabled: Bool) throws {
        var next = configuration
        next.thirdPartyMultiplayerEnabled = enabled
        try save(next)
    }

    /// 局部更新微软登录 Client ID（v0.4.0：用户自备，只存本机 config.json）。
    func updateMicrosoftClientId(_ clientId: String) throws {
        var next = configuration
        let trimmed = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        next.microsoftClientId = trimmed.isEmpty ? nil : trimmed
        try save(next)
    }

    /// 局部更新「启动页公告是否隐藏」（v0.4.0）。
    func updateHideAnnouncement(_ hidden: Bool) throws {
        var next = configuration
        next.hideAnnouncement = hidden
        try save(next)
    }

    /// 当前配置的微软 Client ID（缺省为空串）。
    var microsoftClientId: String {
        configuration.microsoftClientId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// 启动页公告是否已隐藏（缺省不隐藏）。
    var isAnnouncementHidden: Bool {
        configuration.hideAnnouncement ?? false
    }

    /// 第三方多人联机（陶瓦）开关当前值（缺省关闭）。
    var isThirdPartyMultiplayerEnabled: Bool {
        configuration.thirdPartyMultiplayerEnabled ?? false
    }

    /// 以异步流方式观察配置变化（基于 @Published 的 Combine 订阅）。
    func observe() -> AsyncStream<AppConfiguration> {
        AsyncStream { continuation in
            continuation.yield(self.configuration)
            let cancellable = self.$configuration
                .dropFirst()
                .sink { continuation.yield($0) }
            continuation.onTermination = { _ in
                withExtendedLifetime(cancellable) {}
            }
        }
    }

    private func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        configuration = (try? decoder.decode(AppConfiguration.self, from: data)) ?? .standard
    }
}
