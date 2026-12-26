import Foundation

/// 一次启动所需的参数集合（独立设计）。
struct LaunchOptions: Codable, Hashable {
    var runtimeTag: String
    var extraJvmArguments: [String]
    var heapMinimumMB: Int
    var heapMaximumMB: Int
    var renderer: RendererChoice
    var wantsJit: Bool
    var gameDirectoryName: String

    // Batch A 增量字段
    var resolution: Int = 0
    var fullscreen: Bool = false
    var jvmTuningPreset: String = "balanced"
    // v0.3.1：配置的 Java 主版本（仅启动器层记录，运行时待真机）
    var javaMajorVersion: Int? = nil

    /// 渲染后端选择（策略层在后续批次实现）。
    enum RendererChoice: String, Codable, CaseIterable, Hashable {
        case automatic
        case metalGL
        case metalVulkan
    }

    /// JVM 调优预设（独立设计）。
    enum TuningPreset: String, Codable, CaseIterable, Hashable {
        case balanced
        case lowMemory
        case highPerformance
    }

    /// 默认参数：D2 主流档的中等堆配置。
    static let standard = LaunchOptions(
        runtimeTag: "runtime-not-integrated",
        extraJvmArguments: [],
        heapMinimumMB: 512,
        heapMaximumMB: 1024,
        renderer: .automatic,
        wantsJit: true,
        gameDirectoryName: "default"
    )
}
