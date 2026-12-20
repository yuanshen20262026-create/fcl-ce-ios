import Foundation
import Combine

/// 应用偏好配置模型（独立设计）。
struct AppConfiguration: Codable, Hashable {
    var activeProfileIdentifier: String?
    var activeAccountIdentifier: String?
    var launchOptions: LaunchOptions
    var hideUnintegratedNotice: Bool
    var preferredLanguageTag: String

    static let standard = AppConfiguration(
        activeProfileIdentifier: nil,
        activeAccountIdentifier: nil,
        launchOptions: .standard,
        hideUnintegratedNotice: false,
        preferredLanguageTag: "zh-Hans"
    )
}

/// 配置仓库：JSON 原子写入，并支持以 AsyncStream 观察变化。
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

    func save(_ configuration: AppConfiguration) throws {
        self.configuration = configuration
        let data = try encoder.encode(configuration)
        try AtomicFile.write(data, to: location)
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
