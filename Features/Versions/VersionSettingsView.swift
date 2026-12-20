import SwiftUI

/// 版本设置页（V-12/V-13/V-14）：Java/内存/游戏目录/分辨率。
struct VersionSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    let profile: LauncherProfile

    @State private var options: LaunchOptions = .standard

    init(profile: LauncherProfile) {
        self.profile = profile
    }

    var body: some View {
        Form {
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
                Text("Java 智能推荐将按公开版本要求计算（V-13）。运行时执行仍为「仅启动器模式」。")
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
