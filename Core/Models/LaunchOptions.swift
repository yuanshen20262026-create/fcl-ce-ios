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

    /// 渲染后端选择（策略层在 T03 实现）。
    enum RendererChoice: String, Codable, CaseIterable, Hashable {
        case automatic
        case metalGL
        case metalVulkan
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
