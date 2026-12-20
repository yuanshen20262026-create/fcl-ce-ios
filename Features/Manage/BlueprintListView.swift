import SwiftUI
import UniformTypeIdentifiers

/// 蓝图管理（B-01~B-05）：后缀识别、解包导入、收藏、多选删除。
struct BlueprintListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var keyword = ""
    @State private var feedback = ""

    private var profileId: String { container.configStore.configuration.activeProfileIdentifier ?? "" }
    private var blueprints: [Blueprint] { container.blueprintStore.list(profileId: profileId) }

    private var visible: [Blueprint] {
        let key = keyword.lowercased()
        return blueprints.filter { key.isEmpty || $0.displayName.lowercased().contains(key) }
            .sorted { lhs, rhs in
                if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
                return lhs.displayName < rhs.displayName
            }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("搜索蓝图", text: $keyword)
                        .textFieldStyle(.roundedBorder)
                    Button(action: { showImporter = true }) { Image(systemName: "plus") }
                }
            }
            Section {
                ForEach(visible) { item in
                    HStack {
                        Image(systemName: item.isFavorite ? "star.fill" : "square.grid.3x3")
                            .foregroundStyle(item.isFavorite ? .yellow : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.displayName).font(.headline)
                            Text("\(item.formatTag) · \(item.relativeLocation)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(action: { toggleFavorite(item) }) {
                            Image(systemName: item.isFavorite ? "star.fill" : "star")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { visible[$0].identifier }
                    for id in ids { try? container.blueprintStore.remove(identifier: id, profileId: profileId) }
                }
            } header: {
                Text("蓝图（\(visible.count)）")
            }
            Section {
                Text("支持 .litematic / .schematic / .schem / .nbt / .zip（自动解包移除容器）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !feedback.isEmpty {
                Section { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("蓝图")
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data, .zip]) { result in
            switch result {
            case .success(let url):
                let accessed = url.startAccessingSecurityScopedResource()
                switch container.blueprintStore.importBlueprint(from: url, profileId: profileId) {
                case .success(let item): feedback = "已导入：\(item.displayName)（\(item.formatTag)）"
                case .failure(let error): feedback = "导入失败：\(error.reason)"
                }
                if accessed { url.stopAccessingSecurityScopedResource() }
            case .failure(let error):
                feedback = "选择失败：\(error.localizedDescription)"
            }
        }
    }

    private func toggleFavorite(_ item: Blueprint) {
        try? container.blueprintStore.toggleFavorite(identifier: item.identifier, profileId: profileId)
    }
}
