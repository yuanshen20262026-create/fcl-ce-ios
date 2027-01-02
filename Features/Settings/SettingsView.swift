import SwiftUI

/// 设置页（S-02~S-15；v0.4.0 按安卓 `ui_setting` 重做）：4 个分区
/// 全局游戏设置 / 启动器 / 插件 / 关于。
/// 插件分区明确写明 iOS 不支持及原因（安卓插件是 APK 形态），不留空 Tab。
struct SettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @EnvironmentObject private var themeStore: ThemeStore

    @State private var section: SettingSection = .gameSettings
    @State private var clientIdInput: String = ""
    @State private var clientIdFeedback: String = ""

    private var configuration: AppConfiguration { container.configStore.configuration }
    private var options: LaunchOptions { configuration.launchOptions }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                sectionTabs
                Divider()
                sectionContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                clientIdInput = container.configStore.microsoftClientId
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 分区 Tab

    private var sectionTabs: some View {
        HStack(spacing: 6) {
            ForEach(SettingSection.allCases) { item in
                Button {
                    section = item
                } label: {
                    Text(item.rawValue)
                        .font(.caption)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(section == item ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                        )
                        .foregroundStyle(section == item ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch section {
        case .gameSettings: gameSettingsForm
        case .launcher: launcherForm
        case .plugins: pluginForm
        case .about: aboutForm
        }
    }

    // MARK: - 全局游戏设置

    private var gameSettingsForm: some View {
        Form {
            Section("渲染器") {
                Picker("渲染后端", selection: Binding(
                    get: { options.renderer },
                    set: { newValue in updateOptions { $0.renderer = newValue } }
                )) {
                    ForEach(LaunchOptions.RendererChoice.allCases, id: \.self) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                NavigationLink("渲染器兼容规则") {
                    RendererSettingsView().environmentObject(container)
                }
            }
            Section("Java 与内存") {
                Stepper("起始堆：\(options.heapMinimumMB) MB", value: Binding(
                    get: { options.heapMinimumMB },
                    set: { newValue in updateOptions { $0.heapMinimumMB = newValue } }
                ), in: 256...4096, step: 256)
                Stepper("最大堆：\(options.heapMaximumMB) MB", value: Binding(
                    get: { options.heapMaximumMB },
                    set: { newValue in updateOptions { $0.heapMaximumMB = newValue } }
                ), in: 512...16384, step: 512)
                Picker("调优预设", selection: Binding(
                    get: { options.jvmTuningPreset },
                    set: { newValue in updateOptions { $0.jvmTuningPreset = newValue } }
                )) {
                    Text("均衡").tag("balanced")
                    Text("低内存").tag("lowMemory")
                    Text("高性能").tag("highPerformance")
                }
            }
            Section("分辨率与显示") {
                Stepper("分辨率：\(options.resolution == 0 ? "跟随系统" : "\(options.resolution)")", value: Binding(
                    get: { options.resolution },
                    set: { newValue in updateOptions { $0.resolution = newValue } }
                ), in: 0...4096, step: 100)
                Toggle("全屏", isOn: Binding(
                    get: { options.fullscreen },
                    set: { newValue in updateOptions { $0.fullscreen = newValue } }
                ))
            }
            Section {
                Text("以上为全局默认值；单个实例还可在实例设置页覆盖。未真机验证，本版仍不能进游戏。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 启动器

    private var launcherForm: some View {
        Form {
            Section("外观") {
                NavigationLink("主题设置") {
                    ThemeSettingsView().environmentObject(container)
                }
                Picker("UI 缩放", selection: Binding(
                    get: { themeStore.settings.uiScale },
                    set: { newValue in applyUIScale(newValue) }
                )) {
                    ForEach(UIScale.levels, id: \.value) { level in
                        Text("\(level.percent)%").tag(level.value)
                    }
                }
                Toggle("隐藏运行时未集成提示", isOn: Binding(
                    get: { configuration.hideUnintegratedNotice },
                    set: { newValue in
                        var next = configuration
                        next.hideUnintegratedNotice = newValue
                        try? container.configStore.save(next)
                    }
                ))
            }
            Section("公告") {
                Toggle("隐藏启动页公告", isOn: Binding(
                    get: { container.configStore.isAnnouncementHidden },
                    set: { newValue in
                        try? container.configStore.updateHideAnnouncement(newValue)
                    }
                ))
                Text("启动页公告可在启动页直接点「隐藏」，也可在这里恢复显示。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section {
                TextField("Azure 应用（客户端）ID", text: $clientIdInput)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("保存 Client ID") {
                    try? container.configStore.updateMicrosoftClientId(clientIdInput)
                    clientIdFeedback = container.configStore.microsoftClientId.isEmpty
                        ? "已清空 Client ID"
                        : "Client ID 已保存到本机配置"
                }
                if !clientIdFeedback.isEmpty {
                    Text(clientIdFeedback)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Text("微软正版登录使用设备码流程，需要你自己在 Azure 注册的公共客户端 ID（开启「允许公共客户端流」）。本应用不内嵌任何第三方凭据；该值只存本机 config.json，不进日志与诊断包。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } header: {
                Text("微软登录 Client ID")
            }
            Section("下载") {
                Picker("下载源", selection: Binding(
                    get: { configuration.downloadSource },
                    set: { newValue in
                        var next = configuration
                        next.downloadSource = newValue
                        try? container.configStore.save(next)
                    }
                )) {
                    ForEach(DownloadSource.allCases, id: \.self) { source in
                        Text(source.rawValue).tag(source)
                    }
                }
                Stepper("下载线程：\(configuration.downloadThreads)", value: Binding(
                    get: { configuration.downloadThreads },
                    set: { newValue in
                        var next = configuration
                        next.downloadThreads = max(1, min(16, newValue))
                        try? container.configStore.save(next)
                    }
                ), in: 1...16)
                Text("版本清单固定按「官方 → BMCL → 磁盘缓存」三级回退拉取；下载源偏好用于后续的文件下载。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("工具") {
                NavigationLink("检查更新") { UpdateNoticeView() }
                NavigationLink("日志导出与缓存清理") {
                    DiagnosticsExportView().environmentObject(container)
                }
                NavigationLink("文件浏览") {
                    FileBrowserView()
                }
                NavigationLink("运行时自检") { RuntimeSelfCheckView() }
            }
        }
    }

    // MARK: - 插件

    private var pluginForm: some View {
        Form {
            Section("插件") {
                Label("iOS 版不支持插件", systemImage: "puzzlepiece.extension")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)
                Text("安卓版的插件体系以 APK 形态加载（插件市场 / 安装 / 启用 / 卸载），依赖 Android 的包管理器与反射加载机制；iOS 既没有 APK 生态，也不允许运行未签名的第三方可执行代码，因此本版不提供插件分区内容。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("对应安卓清单项 S-17（插件页）在 iOS 口径中标为「不适用」，本轮未做移植；如未来提供能力，会以应用内只读的扩展配置形式实现，而不是运行动态代码。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section {
                Text("本页保留明确的不可用说明，而不是一个空白 Tab（与安卓 4 分区布局保持一致）。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 关于

    private var aboutForm: some View {
        Form {
            Section("关于") {
                NavigationLink("关于 FCL-CE") { AboutView() }
                NavigationLink("社区非官方版声明") { AnnouncementView() }
            }
            Section("署名与许可") {
                Text("本项目遵循 GPL-3.0 开源；原项目署名为 FCL-Team。本应用为社区非官方版，与 FCL-Team 官方无关。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let url = URL(string: "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5") {
                    Link("官方发布地址", destination: url)
                        .font(.caption)
                }
            }
            Section("诚实的边界") {
                Text("本版新增完整版本清单与三类账户登录，但游戏运行时（JVM / Metal / JIT / 输入注入）仍未接通：未真机验证，本版仍不能进游戏。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 写入辅助

    private func updateOptions(_ mutate: (inout LaunchOptions) -> Void) {
        var config = container.configStore.configuration
        mutate(&config.launchOptions)
        try? container.configStore.save(config)
    }

    private func applyUIScale(_ value: Int) {
        var next = themeStore.settings
        next.uiScale = UIScale.clamp(value)
        do {
            try themeStore.apply(next)
        } catch {
            Logging.error("UI 缩放保存失败：\(error.localizedDescription)")
        }
    }
}

/// 设置页 4 个分区（顺序与安卓 `ui_setting` 的 Tab 一致）。
enum SettingSection: String, CaseIterable, Identifiable {
    case gameSettings = "全局游戏设置"
    case launcher = "启动器"
    case plugins = "插件"
    case about = "关于"

    var id: String { rawValue }
}
