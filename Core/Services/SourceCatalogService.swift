import Foundation

/// 8 标签目录聚合、搜索、分类、收藏（D-01/D-12/D-13）。
final class SourceCatalogService {
    /// 下载页的 8 个标签（D-01）。
    enum Category: String, CaseIterable, Identifiable, Hashable {
        case game = "游戏"
        case modpack = "整合包"
        case mod = "模组"
        case blueprint = "蓝图"
        case resourcePack = "资源包"
        case world = "世界"
        case shader = "光影"
        case favorites = "收藏"

        var id: String { rawValue }

        var iconName: String {
            switch self {
            case .game: return "gamecontroller"
            case .modpack: return "square.stack.3d.up"
            case .mod: return "cube.transparent"
            case .blueprint: return "square.grid.3x3"
            case .resourcePack: return "paintbrush"
            case .world: return "map"
            case .shader: return "sparkles"
            case .favorites: return "star"
            }
        }
    }

    /// 目录条目（跨源统一模型）。
    struct CatalogEntry: Identifiable, Hashable {
        var identifier: String
        var title: String
        var category: Category
        var sourceTag: String
        var versionLabel: String
        var summary: String
        var downloadURL: String? = nil
        var isFavorite: Bool = false

        var id: String { identifier }
    }

    /// 按分类与关键词过滤（D-12 聚合搜索）。
    func filter(entries: [CatalogEntry], category: Category, keyword: String) -> [CatalogEntry] {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { entry in
            let categoryMatch: Bool
            if category == .favorites {
                categoryMatch = entry.isFavorite
            } else {
                categoryMatch = entry.category == category
            }
            guard categoryMatch else { return false }
            if normalized.isEmpty { return true }
            return entry.title.lowercased().contains(normalized)
                || entry.summary.lowercased().contains(normalized)
                || entry.sourceTag.lowercased().contains(normalized)
        }
    }

    /// 内置示例目录（骨架数据；真实数据源在后续批次接入）。
    func sampleEntries() -> [CatalogEntry] {
        [
            CatalogEntry(identifier: "sample-game", title: "示例版本目录", category: .game,
                         sourceTag: "官方", versionLabel: "1.20.1", summary: "从版本清单安装原版游戏"),
            CatalogEntry(identifier: "sample-mod", title: "示例模组仓库", category: .mod,
                         sourceTag: "镜像", versionLabel: "1.20.1", summary: "搜索并下载模组")
        ]
    }
}
