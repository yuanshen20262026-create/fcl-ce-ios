import SwiftUI

/// 共享下载目录页（D-12/D-13）：各标签复用的搜索/分类/收藏列表。
/// v0.4.0：**不再用示例数据充当「游戏」分类** —— 游戏分类直接走版本清单（`VersionCatalogListView`）；
/// 其余分类保留既有示例条目并在界面明确标注「示例数据」，避免把演示数据当真实下载源。
struct SharedCatalogView: View {
    @EnvironmentObject private var container: AppContainer
    let category: SourceCatalogService.Category

    @State private var keyword = ""
    @State private var onlyFavorites = false

    private let catalog = SourceCatalogService()

    var body: some View {
        if category == .game {
            VersionCatalogListView()
        } else {
            sampleCatalogBody
        }
    }

    private var sampleCatalogBody: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("搜索 \(category.rawValue)", text: $keyword)
                    .textFieldStyle(.roundedBorder)
                Toggle("仅收藏", isOn: $onlyFavorites)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }
            .padding(.horizontal)

            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Text("当前为示例数据：该分类的真实聚合数据源属 P1，界面与入口已就位。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal)

            List {
                if visibleEntries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                        Text("没有匹配的条目").font(.footnote).foregroundStyle(.secondary)
                        Text("真实数据源将在后续批次接入；当前展示内置示例。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                } else {
                    ForEach(visibleEntries) { entry in
                        HStack {
                            Image(systemName: entry.isFavorite ? "star.fill" : entry.category.iconName)
                                .foregroundStyle(entry.isFavorite ? .yellow : .blue)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.title).font(.headline)
                                Text("\(entry.sourceTag) · \(entry.versionLabel)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(entry.summary)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
    }

    private var allEntries: [SourceCatalogService.CatalogEntry] {
        var entries = catalog.sampleEntries()
        // 让收藏分组包含若干示例条目，便于展示分组切换。
        if let index = entries.indices.first {
            entries[index].isFavorite = true
        }
        return entries
    }

    private var visibleEntries: [SourceCatalogService.CatalogEntry] {
        let target: SourceCatalogService.Category = onlyFavorites ? .favorites : category
        return catalog.filter(entries: allEntries, category: target, keyword: keyword)
    }
}
