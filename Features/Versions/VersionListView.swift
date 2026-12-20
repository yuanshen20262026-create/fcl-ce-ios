import SwiftUI

/// 版本 / 实例列表（V-01/V-02/V-11）：搜索、筛选、收藏置顶、CRUD、跳转安装。
struct VersionListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showAdd = false
    @State private var showInstall = false
    @State private var keyword = ""
    @State private var onlyFavorites = false
    @State private var newTitle = ""

    private var visibleProfiles: [LauncherProfile] {
        let normalized = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return container.profileStore.sortedForDisplay().filter { profile in
            if onlyFavorites && !profile.isFavorite { return false }
            if normalized.isEmpty { return true }
            return profile.title.lowercased().contains(normalized)
                || profile.minecraftVersion.lowercased().contains(normalized)
        }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        TextField("搜索版本", text: $keyword)
                            .textFieldStyle(.roundedBorder)
                        Toggle("收藏", isOn: $onlyFavorites)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }
                }
                Section {
                    ForEach(visibleProfiles) { profile in
                        NavigationLink(destination: VersionDetailView(profile: profile)) {
                            HStack {
                                Image(systemName: profile.isFavorite ? "star.fill" : "square.stack.3d.up")
                                    .foregroundStyle(profile.isFavorite ? .yellow : .secondary)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(profile.title).font(.headline)
                                    Text("\(profile.minecraftVersion) · \(profile.loader.displayName)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .onDelete { indexSet in
                        let ids = indexSet.map { visibleProfiles[$0].identifier }
                        for id in ids {
                            try? container.profileStore.delete(identifier: id)
                        }
                    }
                } header: {
                    Text("本地实例（\(visibleProfiles.count)）")
                }
            }
            .navigationTitle("版本")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("新建实例") { showAdd = true }
                        Button("安装版本") { showInstall = true }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAdd) { addSheet }
            .sheet(isPresented: $showInstall) {
                VersionInstallView()
                    .environmentObject(container)
            }
        }
    }

    private var addSheet: some View {
        NavigationView {
            Form {
                Section("实例名称") {
                    TextField("例如：生存 1.20.1", text: $newTitle)
                }
                Section {
                    Button("创建") {
                        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        try? container.profileStore.save(.sample(title: trimmed))
                        newTitle = ""
                        showAdd = false
                    }
                }
            }
            .navigationTitle("新建实例")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAdd = false }
                }
            }
        }
    }
}
