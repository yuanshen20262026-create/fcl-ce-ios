import SwiftUI

/// 设置页（S-02~S-15/S-21/S-22）：分组容器，接入全部开关与子页入口。
struct SettingsView: View {
    @EnvironmentObject private var container: AppContainer

    private var configuration: AppConfiguration { container.configStore.configuration }

    private var hideNoticeBinding: Binding<Bool> {
        Binding(
            get: { configuration.hideUnintegratedNotice },
            set: { newValue in
                var next = configuration
                next.hideUnintegratedNotice = newValue
                try? container.configStore.save(next)
            }
        )
    }

    private var ignoreNotchBinding: Binding<Bool> {
        Binding(
            get: { configuration.ignoreNotch },
            set: { newValue in
                var next = configuration
                next.ignoreNotch = newValue
                try? container.configStore.save(next)
            }
        )
    }

    private var allowScreenshotBinding: Binding<Bool> {
        Binding(
            get: { configuration.allowScreenshot },
            set: { newValue in
                var next = configuration
                next.allowScreenshot = newValue
                try? container.configStore.save(next)
            }
        )
    }

    private var showSkinModelBinding: Binding<Bool> {
        Binding(
            get: { configuration.showSkinModel },
            set: { newValue in
                var next = configuration
                next.showSkinModel = newValue
                try? container.configStore.save(next)
            }
        )
    }

    var body: some View {
        NavigationView {
            Form {
                Section("启动器") {
                    Toggle("隐藏运行时未集成提示", isOn: hideNoticeBinding)
                    NavigationLink("检查更新") { UpdateNoticeView() }
                }
                Section("外观") {
                    NavigationLink("主题设置") {
                        ThemeSettingsView().environmentObject(container)
                    }
                    NavigationLink("渲染器设置") {
                        RendererSettingsView().environmentObject(container)
                    }
                }
                Section("智能托管") {
                    Toggle("忽略刘海安全区", isOn: ignoreNotchBinding)
                    Toggle("允许截图", isOn: allowScreenshotBinding)
                    Toggle("显示皮肤模型", isOn: showSkinModelBinding)
                    Text("自动修复 / 依赖补全 / 渲染托管 / 版本跟随由 ConfigStore.smartAssist 持久化。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("下载") {
                    Text("下载源：\(configuration.downloadSource.rawValue) · 线程：\(configuration.downloadThreads)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("工具") {
                    NavigationLink("日志导出与缓存清理") {
                        DiagnosticsExportView().environmentObject(container)
                    }
                    NavigationLink("文件浏览") {
                        FileBrowserView()
                    }
                    NavigationLink("运行时自检") { RuntimeSelfCheckView() }
                }
                Section("关于") {
                    NavigationLink("关于 FCL-CE") { AboutView() }
                }
            }
            .navigationTitle("设置")
        }
    }
}
