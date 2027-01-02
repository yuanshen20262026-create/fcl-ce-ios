import SwiftUI

/// 版本清单列表（VER-03，挂在「下载 → 游戏」标签）：
/// 四个勾选式过滤（正式版 / 快照 / 旧版 / 愚人节，可叠加）+ 搜索 + 刷新 + 加载态 + 失败重试 + 列表。
/// 清单支持官方 → BMCL → 磁盘缓存三级回退，不截断条目数。
struct VersionCatalogListView: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var catalogStore: VersionCatalogStore

    @State private var selectedEntry: GameVersionEntry?

    private var entries: [GameVersionEntry] {
        catalogStore.visibleEntries()
    }

    var body: some View {
        VStack(spacing: 8) {
            filterBar
            searchBar
            sourceBar
            content
        }
        .task {
            await catalogStore.loadIfNeeded()
        }
        .sheet(item: $selectedEntry) { entry in
            NavigationView {
                VersionInstallView(entry: entry)
                    .environmentObject(container)
            }
            .navigationViewStyle(.stack)
        }
    }

    // MARK: - 过滤 / 搜索 / 来源

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(VersionTag.allCases, id: \.self) { tag in
                    let on = catalogStore.isFilterOn(tag)
                    Button {
                        catalogStore.toggle(tag)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: on ? "checkmark.square.fill" : "square")
                            Text(tag.displayName).font(.caption)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(on ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                        )
                        .foregroundStyle(on ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.top, 6)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            TextField("搜索版本号（如 1.20.1）", text: $catalogStore.keyword)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Button {
                Task { await catalogStore.reload(force: true) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 10)
    }

    @ViewBuilder
    private var sourceBar: some View {
        switch catalogStore.state {
        case .idle:
            EmptyView()
        case .loading:
            HStack(spacing: 6) {
                ProgressView()
                Text("正在拉取版本清单（官方 → BMCL → 缓存）…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
        case .loaded(let source, let count):
            HStack(spacing: 6) {
                Text("来源：\(source.displayName) · 清单 \(count) 条 · 当前显示 \(entries.count) 条")
                    .font(.caption2)
                    .foregroundStyle(source == .cache ? Color.orange : Color.secondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
        case .failed(let reason):
            HStack(spacing: 6) {
                Text("清单拉取失败：\(reason)")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Spacer(minLength: 0)
                Button("重试") {
                    Task { await catalogStore.reload(force: true) }
                }
                .font(.caption2)
            }
            .padding(.horizontal, 10)
        }
    }

    // MARK: - 列表

    @ViewBuilder
    private var content: some View {
        if entries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "shippingbox")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                if case .loading = catalogStore.state {
                    Text("正在加载版本清单…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("没有符合条件的版本")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("默认只勾「正式版」；勾选「快照 / 旧版 / 愚人节」可查看更多版本。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(entries) { entry in
                        Button {
                            selectedEntry = entry
                        } label: {
                            entryRow(entry)
                        }
                        .buttonStyle(PlainButtonStyle())
                        .padding(.horizontal, 10)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func entryRow(_ entry: GameVersionEntry) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.identifier)
                    .font(.subheadline)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(entry.channel.displayName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if VersionFilterEngine.isAprilFools(id: entry.identifier) {
                        Text("愚人节")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    Text(DateFormatting.displayDate(entry.publishedAt))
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
}

/// 安装确认页（VER-04）：版本信息 + 加载器单选 + 开始安装 + 进度。
/// 诚实边界：本版只保证「原版」真安装；其它加载器仅合成元数据（真实安装器 P1）。
struct VersionInstallView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode

    /// 要安装的版本条目（来自版本清单，带真实 `url`）。
    let entry: GameVersionEntry

    @State private var loader: LauncherProfile.LoaderFlavor = .plain
    @State private var messages: [String] = []
    @State private var isInstalling = false
    @State private var finished = false

    private let installService = VersionInstallService()

    var body: some View {
        Form {
            Section("版本") {
                infoRow("版本号", entry.identifier)
                infoRow("类型", entry.channel.displayName)
                infoRow("发布日期", DateFormatting.displayDate(entry.publishedAt))
                VStack(alignment: .leading, spacing: 2) {
                    Text("版本 JSON 地址").font(.caption).foregroundStyle(.secondary)
                    Text(entry.manifestURL)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .truncationMode(.middle)
                }
            }
            Section {
                Picker("加载器", selection: $loader) {
                    ForEach(LauncherProfile.LoaderFlavor.allCases, id: \.self) { flavor in
                        Text(flavor.displayName).tag(flavor)
                    }
                }
                if loader != .plain {
                    Text("除「原版」外的加载器本版只合成元数据（版本 JSON 里的加载器标记），真实安装器（下载安装脚本与库）属 P1，请勿当成已装好。")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("加载器")
            }
            Section {
                Button(action: startInstall) {
                    HStack(spacing: 6) {
                        if isInstalling { ProgressView() }
                        Text(isInstalling ? "正在安装…" : (finished ? "重新安装" : "开始安装"))
                    }
                }
                .disabled(isInstalling)
            }
            if !messages.isEmpty {
                Section("进度") {
                    ForEach(Array(messages.enumerated()), id: \.offset) { item in
                        Text(item.element).font(.footnote)
                    }
                }
            }
            Section {
                Text("安装流程：清单条目 url → 版本 JSON（含继承链父版本，按官方 → BMCL 候选回退）→ 注册实例 → jar 与依赖库入队（带 SHA1 校验）。assetIndex 全量资源与真实加载器安装属 P1。未真机验证，本版仍不能进游戏。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("安装版本")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { presentationMode.wrappedValue.dismiss() }
            }
        }
        .onAppear {
            if messages.isEmpty {
                messages = ["准备安装 \(entry.identifier)（\(entry.channel.displayName)）"]
            }
        }
    }

    /// iOS 15 没有 `LabeledContent`（iOS 16+），用最小自绘行替代。
    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.footnote)
        }
    }

    private func startInstall() {
        isInstalling = true
        finished = false
        messages = ["开始安装 \(entry.identifier)…"]
        let stream = AsyncStream<VersionInstallService.InstallProgress> { continuation in
            Task {
                let result = await installService.install(
                    entry: entry,
                    loader: loader,
                    progress: continuation
                )
                await MainActor.run {
                    switch result {
                    case .success(let profile):
                        do {
                            try container.profileStore.save(profile)
                            messages.append("安装完成：\(profile.title)（已在版本页可见）")
                            // 没有选中实例时自动设为选中（与右列版本卡片联动）。
                            if container.configStore.configuration.activeProfileIdentifier == nil {
                                var config = container.configStore.configuration
                                config.activeProfileIdentifier = profile.identifier
                                try? container.configStore.save(config)
                            }
                            finished = true
                        } catch {
                            messages.append("安装完成但实例注册失败：\(error.localizedDescription)")
                        }
                    case .failure(let error):
                        messages.append("失败：\(error.reason)")
                    }
                    isInstalling = false
                }
            }
        }
        Task {
            for await progress in stream {
                await MainActor.run {
                    append(progress)
                }
            }
        }
    }

    private func append(_ progress: VersionInstallService.InstallProgress) {
        switch progress {
        case .fetchingManifest(let id): messages.append("拉取版本 JSON：\(id)")
        case .applyingLoader(let name): messages.append("应用加载器：\(name)（仅合成元数据）")
        case .downloading(let id, let value): messages.append(String(format: "下载 %@：%.0f%%", id, value * 100))
        case .verified(let id): messages.append("校验通过：\(id)")
        case .registering(let id): messages.append("注册实例：\(id)")
        case .finished(let id): messages.append("完成：\(id)")
        case .failed(let id, let error): messages.append("失败 \(id)：\(error.reason)")
        }
    }
}
