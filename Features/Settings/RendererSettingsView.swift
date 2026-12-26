import SwiftUI

/// 渲染器选择 / 兼容提示 / 设备推荐 / 托管 / 每版本覆盖（SH-04~SH-11 策略侧）。
/// v0.3.2（SH-05）：规则库从 Bundle 的 `renderer_compat.json` 真实读取（6 条），
/// 选中渲染器时展示对应 note 与「推荐」标记；未知渲染器回退为「无规则，按默认策略」。
struct RendererSettingsView: View {
    @EnvironmentObject private var container: AppContainer

    private var options: LaunchOptions { container.configStore.configuration.launchOptions }
    private let ruleStore = RendererCompatRuleStore.shared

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
                compatRuleSection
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
                Text("渲染器实际执行依赖运行时（Batch E 之后）。兼容规则从 Bundle 的 renderer_compat.json 读取（共 \(ruleStore.rules.count) 条，来源：\(ruleStore.source == "bundle" ? "Bundle" : "内置兜底")）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("渲染器")
    }

    /// 当前选中渲染器的兼容规则提示（命中显示 note + 推荐标记；未命中显示回退文案）。
    private var compatRuleSection: some View {
        let match = ruleStore.match(rendererId: options.renderer.rawValue)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("兼容提示")
                    .font(.footnote.bold())
                if match.recommended {
                    Text("推荐")
                        .font(.caption2.bold())
                        .foregroundStyle(.green)
                }
                if let rule = match.rule, let minIOS = rule.minIOS, !minIOS.isEmpty {
                    Text("最低 iOS \(minIOS)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Text(match.note)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let rule = match.rule, let tags = rule.tags, !tags.isEmpty {
                Text("标签：\(tags.joined(separator: " / "))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if match.rule == nil {
                Text("规则库中无 \(options.renderer.rawValue) 的条目，按默认策略处理。")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }
}
