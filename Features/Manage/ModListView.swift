import SwiftUI

/// 模组列表（M-01/M-11/M-13）：扫描索引、排序、搜索、导入前快检。
struct ModListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var keyword = ""
    @State private var activeOnly = false
    @State private var showImport = false
    @State private var importedName = ""
    @State private var importFeedback = ""

    private var profileId: String { container.configStore.configuration.activeProfileIdentifier ?? "" }

    private var visibleMods: [ModInfo] {
        let normalized = keyword.lowercased()
        return container.modStore.list(profileId: profileId)
            .filter { mod in
                if activeOnly && !mod.isActive { return false }
                if normalized.isEmpty { return true }
                return mod.preferredName.lowercased().contains(normalized)
                    || mod.versionLabel.lowercased().contains(normalized)
            }
            .sorted { $0.preferredName < $1.preferredName }
    }

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("搜索模组", text: $keyword)
                        .textFieldStyle(.roundedBorder)
                    Toggle("启用", isOn: $activeOnly)
                        .toggleStyle(.switch)
                        .labelsHidden()
                }
            }
            Section {
                ForEach(visibleMods) { mod in
                    NavigationLink(destination: ModInfoView(mod: mod).environmentObject(container)) {
                        HStack {
                            Image(systemName: mod.isActive ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(mod.isActive ? .green : .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(mod.preferredName).font(.headline)
                                Text("\(mod.versionLabel) · \(mod.loader.displayName)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("模组（\(visibleMods.count)）")
            }
            Section {
                NavigationLink("依赖与冲突") {
                    ModDependencyView().environmentObject(container)
                }
            }
            if !importFeedback.isEmpty {
                Section {
                    Text(importFeedback).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("模组")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: { showImport = true }) { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $showImport) { importSheet }
    }

    private var importSheet: some View {
        NavigationView {
            Form {
                Section("模组文件名") {
                    TextField("例如：jei-1.20.1.jar", text: $importedName)
                }
                Section {
                    Button("快检并导入") { quickImport() }
                }
                Section {
                    Text("导入前按加载器与游戏版本快检（M-11）。真实文件导入用系统文件面板，后续批次接入。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("导入模组")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { showImport = false } }
            }
        }
    }

    private func quickImport() {
        let name = importedName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let candidate = ModInfo(
            identifier: UUID().uuidString,
            fileName: name,
            displayName: name,
            versionLabel: "未知",
            targetMinecraft: container.profileStore.list().first?.minecraftVersion ?? "",
            loader: .plain,
            requiredBy: [],
            conflictingWith: [],
            isActive: true
        )
        let targetVersion = container.profileStore.list().first(where: { $0.identifier == profileId })?.minecraftVersion ?? candidate.targetMinecraft
        if let error = DependencyResolver.shared.preimportCheck(
            candidate: candidate,
            minecraftVersion: targetVersion,
            loader: .plain
        ) {
            importFeedback = "快检未通过：\(error.reason)"
        } else {
            try? container.modStore.upsert(candidate, profileId: profileId)
            importFeedback = "已导入：\(name)"
        }
        importedName = ""
        showImport = false
    }
}
