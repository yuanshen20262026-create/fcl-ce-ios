import SwiftUI

/// 版本 / 实例列表：展示本地实例，支持新建与删除（JSON 原子写入）。
struct VersionListView: View {
    @StateObject private var store = ProfileStore()
    @State private var showAdd = false
    @State private var newTitle = ""

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(store.all) { profile in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(profile.title).font(.headline)
                            Text("\(profile.minecraftVersion) · \(profile.loader.displayName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { indexSet in
                        let ids = indexSet.map { store.all[$0].identifier }
                        for id in ids {
                            try? store.delete(identifier: id)
                        }
                    }
                } header: {
                    Text("本地实例（\(store.all.count)）")
                }
            }
            .navigationTitle("版本")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showAdd = true }) {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                addSheet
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
                        try? store.save(.sample(title: trimmed))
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
