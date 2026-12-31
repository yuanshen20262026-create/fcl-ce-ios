import SwiftUI

/// 版本 / 实例列表（V-01/V-02/V-11）：搜索、筛选、收藏置顶、CRUD、跳转安装。
struct VersionListView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showAdd = false
    @State private var showInstall = false
    @State private var keyword = ""
    @State private var onlyFavorites = false
    @State private var newTitle = ""
    /// P0-3：新建实例时必须能填写「游戏版本」，且要与 .minecraft/versions/ 下的目录名一致。
    @State private var newVersion = "1.20.1"
    /// 新建实例失败原因（校验提示 / 保存异常），在 sheet 内如实显示，不静默失败。
    @State private var addError = ""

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
                        Button("新建实例") {
                            addError = ""
                            showAdd = true
                        }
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
                    TextField("例如：生存 1.16.5", text: $newTitle)
                }
                Section {
                    TextField("版本号（如 1.16.5）", text: $newVersion)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("游戏版本")
                } footer: {
                    Text("版本号须与 .minecraft/versions/ 下的目录名一致（例如导入 versions/1.16.5 后填 1.16.5）；启动前会校验 versions/<版本>/ 与 <版本>.json。未真机验证，本版仍不能进游戏。")
                }
                Section {
                    Button("创建") { createProfile() }
                    if !addError.isEmpty {
                        Text(addError)
                            .font(.footnote)
                            .foregroundStyle(.orange)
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

    /// P0-3：按用户填写的名称与游戏版本创建实例（directoryName 约定与 `sample` 一致：等于 identifier）。
    /// 校验失败 / 保存异常都在 sheet 内给出明确中文原因，不静默失败。
    private func createProfile() {
        addError = ""
        let trimmedTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVersion = newVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            addError = "请填写实例名称"
            return
        }
        guard !trimmedVersion.isEmpty else {
            addError = "请填写游戏版本号，如 1.16.5"
            return
        }
        let identifier = UUID().uuidString
        let profile = LauncherProfile(
            identifier: identifier,
            title: trimmedTitle,
            minecraftVersion: trimmedVersion,
            loader: .plain,
            directoryName: identifier,
            createdAt: Date(),
            remark: ""
        )
        do {
            try container.profileStore.save(profile)
        } catch let error as FclError {
            addError = "创建失败：\(error.reason)；未真机验证，本版仍不能进游戏"
            return
        } catch {
            addError = "创建失败：\(error.localizedDescription)；未真机验证，本版仍不能进游戏"
            return
        }
        newTitle = ""
        newVersion = "1.20.1"
        addError = ""
        showAdd = false
    }
}
