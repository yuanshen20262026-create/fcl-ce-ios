import SwiftUI

/// 版本页（V-01/V-02/V-11；v0.4.0 按安卓 `page_version_list` 重做）：
/// - 左列约 30%：搜索框 + 实例列表 + 刷新 + 新建实例 + 渲染器；
/// - 右列约 70%：分类 Tab（全部 / Fabric / Forge / NeoForge / 其他）+ 实例列表。
/// 「安装版本」入口已从这里移除（改到「下载 → 游戏」标签的版本清单页）。
/// 窄屏（iPhone 竖屏）时左右列改为上下堆叠，避免横向溢出。
struct VersionListView: View {
    @EnvironmentObject private var container: AppContainer

    @State private var keyword = ""
    @State private var category: VersionCategoryTab = .all
    @State private var showAdd = false
    @State private var showRendererPicker = false
    @State private var newTitle = ""
    /// P0-3：新建实例时必须能填写「游戏版本」，且要与 .minecraft/versions/ 下的目录名一致。
    @State private var newVersion = "1.20.1"
    /// 新建实例失败原因（校验提示 / 保存异常），在 sheet 内如实显示，不静默失败。
    @State private var addError = ""
    @State private var feedback = ""

    private var allProfiles: [LauncherProfile] {
        container.profileStore.sortedForDisplay()
    }

    private var normalizedKeyword: String {
        keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 左列：搜索命中的实例。
    private var leftProfiles: [LauncherProfile] {
        guard !normalizedKeyword.isEmpty else { return allProfiles }
        return allProfiles.filter { profile in
            profile.title.lowercased().contains(normalizedKeyword)
                || profile.minecraftVersion.lowercased().contains(normalizedKeyword)
        }
    }

    /// 右列：分类 Tab 过滤后的实例（沿用搜索关键词）。
    private var rightProfiles: [LauncherProfile] {
        leftProfiles.filter { category.matches($0.loader) }
    }

    private var activeProfileId: String? {
        ShellSelection.currentProfile(
            profileStore: container.profileStore,
            configStore: container.configStore
        )?.identifier
    }

    var body: some View {
        NavigationView {
            GeometryReader { proxy in
                let wide = proxy.size.width >= 520
                Group {
                    if wide {
                        HStack(alignment: .top, spacing: 0) {
                            leftColumn
                                .frame(width: max(170, proxy.size.width * 0.30))
                            Divider()
                            rightColumn
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 0) {
                            compactBar
                            Divider()
                            rightColumn
                        }
                    }
                }
            }
            .navigationTitle("版本")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showAdd) { addSheet }
            .confirmationDialog("选择渲染器", isPresented: $showRendererPicker, titleVisibility: .visible) {
                ForEach(LaunchOptions.RendererChoice.allCases, id: \.self) { choice in
                    Button(choice.rawValue) {
                        var config = container.configStore.configuration
                        config.launchOptions.renderer = choice
                        try? container.configStore.save(config)
                        feedback = "渲染器已设为 \(choice.rawValue)"
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("渲染器设置会写入全局启动参数（每个实例还可在实例设置里覆盖）")
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 左列

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("搜索版本", text: $keyword)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 10)
            leftList
            Divider()
            VStack(spacing: 6) {
                Button {
                    refreshList()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button {
                    addError = ""
                    showAdd = true
                } label: {
                    Label("新建实例", systemImage: "plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                Button {
                    showRendererPicker = true
                } label: {
                    Label("渲染器", systemImage: "wand.and.stars").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                if !feedback.isEmpty {
                    Text(feedback)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .padding(.top, 10)
    }

    /// 窄屏：把搜索与三个按钮压成一行工具条。
    private var compactBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("搜索版本", text: $keyword)
                .textFieldStyle(.roundedBorder)
            HStack(spacing: 6) {
                Button {
                    refreshList()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                Button {
                    addError = ""
                    showAdd = true
                } label: {
                    Label("新建", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                Button {
                    showRendererPicker = true
                } label: {
                    Label("渲染器", systemImage: "wand.and.stars")
                }
                .buttonStyle(.bordered)
                Spacer(minLength: 0)
            }
            if !feedback.isEmpty {
                Text(feedback).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var leftList: some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                if leftProfiles.isEmpty {
                    Text("没有匹配的实例")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    ForEach(leftProfiles) { profile in
                        profileRow(profile)
                            .padding(.horizontal, 10)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - 右列

    private var rightColumn: some View {
        VStack(spacing: 0) {
            categoryTabs
            Divider()
            ScrollView {
                LazyVStack(spacing: 8) {
                    if rightProfiles.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "square.stack.3d.up.slash")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                            Text(category == .all ? "还没有实例" : "没有 \(category.rawValue) 实例")
                                .font(.footnote)
                            Text("可在「下载 → 游戏」标签选择任意版本安装，或用左列「新建实例」。")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    } else {
                        ForEach(rightProfiles) { profile in
                            NavigationLink(destination: VersionDetailView(profile: profile)) {
                                profileDetailRow(profile)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .padding(.horizontal, 12)
                        }
                    }
                }
                .padding(.vertical, 10)
            }
        }
    }

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VersionCategoryTab.allCases) { tab in
                    Button {
                        category = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(category == tab ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                            )
                            .foregroundStyle(category == tab ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    // MARK: - 行

    private func profileRow(_ profile: LauncherProfile) -> some View {
        let selected = profile.identifier == activeProfileId
        return Button {
            select(profile)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: profile.isFavorite ? "star.fill" : "square.stack.3d.up")
                    .foregroundStyle(profile.isFavorite ? Color.yellow : (selected ? Color.accentColor : Color.secondary))
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.title).font(.footnote).lineLimit(1)
                    Text("\(profile.minecraftVersion) · \(profile.loader.displayName)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .font(.caption)
                }
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04))
            )
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func profileDetailRow(_ profile: LauncherProfile) -> some View {
        HStack(spacing: 10) {
            Image(systemName: profile.isFavorite ? "star.fill" : "square.stack.3d.up")
                .foregroundStyle(profile.isFavorite ? Color.yellow : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(profile.title).font(.subheadline).lineLimit(1)
                Text("\(profile.minecraftVersion) · \(profile.loader.displayName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let launched = profile.lastLaunchedAt {
                    Text("最近启动：\(DateFormatting.display(launched))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    // MARK: - 操作

    private func select(_ profile: LauncherProfile) {
        var config = container.configStore.configuration
        config.activeProfileIdentifier = profile.identifier
        try? container.configStore.save(config)
        feedback = "已选中实例：\(profile.title)"
    }

    /// 刷新实例列表（当前为读取内存仓库并清掉搜索关键词；磁盘扫描能力沿用既有 store）。
    private func refreshList() {
        keyword = ""
        feedback = "已刷新：\(container.profileStore.list().count) 个实例"
    }

    // MARK: - 新建实例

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
        .navigationViewStyle(.stack)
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
        // 没有选中实例时自动设为选中（与右列版本卡片联动）。
        if container.configStore.configuration.activeProfileIdentifier == nil {
            var config = container.configStore.configuration
            config.activeProfileIdentifier = identifier
            try? container.configStore.save(config)
        }
        newTitle = ""
        newVersion = "1.20.1"
        addError = ""
        showAdd = false
    }
}

/// 版本页右列的分类 Tab（对齐安卓 `page_version_list` 的分类：全部 / Fabric / Forge / NeoForge / 其他）。
enum VersionCategoryTab: String, CaseIterable, Identifiable {
    case all = "全部"
    case fabric = "Fabric"
    case forge = "Forge"
    case neoforge = "NeoForge"
    case others = "其他"

    var id: String { rawValue }

    /// 该分类是否包含某个加载器实例。
    /// 说明：加载器版本探测属 P1（VER-06），本版按实例已记录的加载器类型过滤。
    func matches(_ loader: LauncherProfile.LoaderFlavor) -> Bool {
        switch self {
        case .all:
            return true
        case .fabric:
            return loader == .fabric
        case .forge:
            return loader == .forge
        case .neoforge:
            return loader == .neoforge
        case .others:
            return loader != .fabric && loader != .forge && loader != .neoforge
        }
    }
}
