import SwiftUI

/// 版本详情 + 快速切换/收藏（V-10/V-11）。
/// v0.3.7 P0-3：「游戏版本」改为可编辑（须与 `.minecraft/versions/` 下的目录名一致，
/// 否则启动前的版本目录校验必失败）；保存结果如实显示，仍保留「未真机验证，本版仍不能进游戏」口径。
struct VersionDetailView: View {
    @EnvironmentObject private var container: AppContainer
    /// 进入页面时的实例快照（用于定位与兜底展示）。
    private let profile: LauncherProfile

    /// 本地可变的实例副本：保存后同步更新，页面展示立即反映最新值。
    @State private var currentProfile: LauncherProfile
    /// 游戏版本输入框内容。
    @State private var editedVersion: String
    /// 保存结果文案与语义标记。
    @State private var versionSaveMessage: String = ""
    @State private var versionSaveFailed: Bool = false

    init(profile: LauncherProfile) {
        self.profile = profile
        _currentProfile = State(initialValue: profile)
        _editedVersion = State(initialValue: profile.minecraftVersion)
    }

    var body: some View {
        List {
            Section("实例信息") {
                detailRow("名称", profile.title)
                detailRow("游戏版本", currentProfile.minecraftVersion)
                detailRow("加载器", profile.loader.displayName)
                detailRow("创建时间", DateFormatting.display(profile.createdAt))
                if let launched = profile.lastLaunchedAt {
                    detailRow("最近启动", DateFormatting.relative(launched))
                }
                if let renderer = profile.rendererOverride {
                    detailRow("渲染覆盖", renderer.rawValue)
                }
            }
            Section {
                TextField("版本号（如 1.16.5）", text: $editedVersion)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("保存游戏版本") { saveMinecraftVersion() }
                if !versionSaveMessage.isEmpty {
                    Text(versionSaveMessage)
                        .font(.footnote)
                        .foregroundStyle(versionSaveFailed ? Color.orange : Color.secondary)
                }
            } header: {
                Text("编辑游戏版本")
            } footer: {
                Text("版本号须与 .minecraft/versions/ 下的目录名一致（例如导入 versions/1.16.5 后填 1.16.5）；启动前会校验 versions/<版本>/ 与 <版本>.json。未真机验证，本版仍不能进游戏。")
            }
            Section {
                Button(action: toggleFavorite) {
                    Label(currentProfile.isFavorite ? "取消收藏" : "收藏置顶",
                          systemImage: currentProfile.isFavorite ? "star.fill" : "star")
                }
                NavigationLink("版本设置") {
                    VersionSettingsView(profile: currentProfile)
                        .environmentObject(container)
                }
            }
            Section {
                Text("从本页可快速切换渲染/内存等设置。游戏执行仍为「仅启动器模式」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("版本详情")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { syncFromStore() }
    }

    /// iOS 15 兼容的键值行（不使用 iOS 16 的 LabeledContent）。
    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
        }
    }

    /// 从 ProfileStore 同步最新实例（其它页面可能已改过收藏/版本）；不动用户正在输入的草稿。
    private func syncFromStore() {
        guard let latest = container.profileStore.list().first(where: { $0.identifier == profile.identifier }) else {
            return
        }
        currentProfile = latest
        if editedVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || editedVersion == profile.minecraftVersion {
            editedVersion = latest.minecraftVersion
        }
    }

    /// P0-3：保存游戏版本。trim 非空后复制 profile 改写 `minecraftVersion` 并落盘。
    private func saveMinecraftVersion() {
        let trimmed = editedVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            versionSaveFailed = true
            versionSaveMessage = "保存失败：游戏版本号不能为空"
            return
        }
        var updated = currentProfile
        updated.minecraftVersion = trimmed
        guard updated.passesBasicValidation() else {
            versionSaveFailed = true
            versionSaveMessage = "保存失败：实例字段不完整（名称/版本号/目录名不能为空）"
            return
        }
        do {
            try container.profileStore.save(updated)
            currentProfile = updated
            editedVersion = trimmed
            versionSaveFailed = false
            versionSaveMessage = "已保存：游戏版本 = \(trimmed)"
            Logging.structured("实例游戏版本已保存", fields: [
                "profileId": updated.identifier,
                "version": trimmed,
                "state": "未真机验证，本版仍不能进游戏"
            ])
        } catch {
            versionSaveFailed = true
            versionSaveMessage = "保存失败：\(error.localizedDescription)"
        }
    }

    private func toggleFavorite() {
        try? container.profileStore.toggleFavorite(identifier: currentProfile.identifier)
        if let latest = container.profileStore.list().first(where: { $0.identifier == currentProfile.identifier }) {
            currentProfile = latest
        }
    }
}
