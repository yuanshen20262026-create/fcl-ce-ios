import SwiftUI

/// 渲染器选择 / 兼容提示 / 设备推荐 / 托管 / 每版本覆盖（SH-04~SH-11 策略侧）。
struct RendererSettingsView: View {
    @EnvironmentObject private var container: AppContainer

    private var options: LaunchOptions { container.configStore.configuration.launchOptions }

    var body: some View {
        Form {
            Section("渲染后端") {
                Picker("渲染器", selection: Binding(
                    get: { options.renderer },
                    set: { newValue in
                        var config = container.configStore.configuration
                        config.launchOptions.renderer = newValue
                        try? container.configStore.save(config)
                    }
                )) {
                    ForEach(LaunchOptions.RendererChoice.allCases, id: \.self) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
            }
            Section("智能托管") {
                Toggle("渲染器托管", isOn: Binding(
                    get: { container.configStore.configuration.smartAssist.rendererManaged },
                    set: { newValue in
                        var config = container.configStore.configuration
                        config.smartAssist.rendererManaged = newValue
                        try? container.configStore.save(config)
                    }
                ))
                Toggle("版本跟随", isOn: Binding(
                    get: { container.configStore.configuration.smartAssist.versionFollow },
                    set: { newValue in
                        var config = container.configStore.configuration
                        config.smartAssist.versionFollow = newValue
                        try? container.configStore.save(config)
                    }
                ))
            }
            Section("每版本覆盖") {
                ForEach(container.profileStore.all) { profile in
                    HStack {
                        Text(profile.title).font(.footnote)
                        Spacer()
                        Text(profile.rendererOverride?.rawValue ?? "跟随全局")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Text("渲染器实际执行依赖运行时（Batch E 之后）。规则提示从 renderer_compat.json 读取。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("渲染器")
    }
}
