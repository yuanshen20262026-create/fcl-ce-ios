import Foundation

/// 一个可启动的游戏实例配置。字段与命名均为 Swift 侧独立设计。
struct LauncherProfile: Codable, Identifiable, Hashable {
    var identifier: String
    var title: String
    var minecraftVersion: String
    var loader: LoaderFlavor
    var directoryName: String
    var createdAt: Date
    var remark: String

    // Batch A 增量字段（收藏置顶 / 最近启动 / 每版本渲染覆盖）
    var isFavorite: Bool = false
    var lastLaunchedAt: Date? = nil
    var rendererOverride: LaunchOptions.RendererChoice? = nil

    var id: String { identifier }

    /// 加载器类型，独立于任何 Android 侧枚举命名。
    enum LoaderFlavor: String, Codable, CaseIterable, Hashable {
        case plain
        case fabric
        case forge
        case quilt
        case neoforge
        case liteLoader
        case optiFine

        var displayName: String {
            switch self {
            case .plain: return "原版"
            case .fabric: return "Fabric"
            case .forge: return "Forge"
            case .quilt: return "Quilt"
            case .neoforge: return "NeoForge"
            case .liteLoader: return "LiteLoader"
            case .optiFine: return "OptiFine"
            }
        }
    }

    /// 实例运行目录（相对 Application Support/FCL-CE）。
    var runDirectory: URL {
        Paths.profilesRoot.appendingPathComponent(directoryName, isDirectory: true)
    }

    /// 基础完整性校验。
    func passesBasicValidation() -> Bool {
        !identifier.isEmpty && !title.isEmpty && !minecraftVersion.isEmpty && !directoryName.isEmpty
    }

    /// 生成一个最小可用实例（用于骨架演示）。
    static func sample(identifier: String = UUID().uuidString, title: String) -> LauncherProfile {
        LauncherProfile(
            identifier: identifier,
            title: title,
            minecraftVersion: "1.20.1",
            loader: .plain,
            directoryName: identifier,
            createdAt: Date(),
            remark: ""
        )
    }
}
