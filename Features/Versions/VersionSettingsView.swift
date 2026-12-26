import SwiftUI

/// 版本设置页（V-12/V-13/V-14）：Java 智能推荐 / Java 与内存 / 游戏目录 / 分辨率。
/// v0.3.1：接入 V-13 UI 入口——展示目标 MC 版本推荐 Java 主版本，并对已配置主版本做满足判定与警告。
struct VersionSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    let profile: LauncherProfile

    @State private var options: LaunchOptions = .standard

    init(profile: LauncherProfile) {
        self.profile = profile
    }

    private var javaRecommendation: JavaRecommendationService.Evaluation {
        JavaRecommendationService.shared.evaluate(
            targetVersion: profile.minecraftVersion,
            configuredMajor: options.javaMajorVersion
        )
    }

    private var javaMajorBinding: Binding<Int> {
        Binding(
            get: { options.javaMajorVersion ?? javaRecommendation.requiredMajor },
            set: { options.javaMajorVersion = $0 }
        )
    }

    var body: some View {
        Form {
            Section("Java 智能推荐（V-13）") {
                Text(javaRecommendation.summary)
                    .font(.footnote)
                Text("推荐 Java 主版本：\(javaRecommendation.requiredMajor)（依据目标 MC 版本 \(javaRecommendation.targetVersion) 的公开要求）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if javaRecommendation.hasWarning {
                    Label("警告：当前配置的 Java 主版本不满足要求", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Stepper(value: javaMajorBinding, in: 8...25, step: 1) {
                    Text("配置 Java 主版本：\(options.javaMajorVersion.map { "Java \($0)" } ?? "未指定")")
                }
                if options.javaMajorVersion != nil {
                    Button("清除 Java 主版本配置") { options.javaMajorVersion = nil }
                }
                Text("判定仅基于公开版本要求与上方配置项；本机 JRE 档案清单未接入（运行时待真机）。修改后请点「保存设置」。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section("Java 与内存") {
                Stepper("起始堆：\(options.heapMinimumMB) MB", value: $options.heapMinimumMB, in: 256...4096, step: 256)
                Stepper("最大堆：\(options.heapMaximumMB) MB", value: $options.heapMaximumMB, in: 512...16384, step: 512)
                Picker("调优预设", selection: $options.jvmTuningPreset) {
                    Text("均衡").tag("balanced")
                    Text("低内存").tag("lowMemory")
                    Text("高性能").tag("highPerformance")
                }
            }
            Section("渲染与显示") {
                Picker("渲染器", selection: $options.renderer) {
                    ForEach(LaunchOptions.RendererChoice.allCases, id: \.self) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                Stepper("分辨率：\(options.resolution == 0 ? "跟随系统" : "\(options.resolution)")",
                        value: $options.resolution, in: 0...4096, step: 100)
                Toggle("全屏", isOn: $options.fullscreen)
            }
            Section("游戏目录") {
                TextField("目录名", text: $options.gameDirectoryName)
                    .textFieldStyle(.roundedBorder)
            }
            Section {
                Button("保存设置") { save() }
            }
            Section {
                Text("Java 智能推荐按公开版本要求计算（V-13）；运行时执行仍为「仅启动器模式」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("版本设置")
        .onAppear {
            options = container.configStore.configuration.launchOptions
        }
    }

    private func save() {
        var config = container.configStore.configuration
        config.launchOptions = options
        try? container.configStore.save(config)
    }
}
