import SwiftUI

/// 设置页：基础偏好开关 + 「关于」入口。
struct SettingsView: View {
    @StateObject private var configStore = ConfigStore()

    private var hideNoticeBinding: Binding<Bool> {
        Binding(
            get: { configStore.configuration.hideUnintegratedNotice },
            set: { newValue in
                var next = configStore.configuration
                next.hideUnintegratedNotice = newValue
                try? configStore.save(next)
            }
        )
    }

    var body: some View {
        NavigationView {
            Form {
                Section("启动器") {
                    Toggle("隐藏运行时未集成提示", isOn: hideNoticeBinding)
                }
                Section("关于") {
                    NavigationLink("关于 FCL-CE") {
                        AboutView()
                    }
                }
            }
            .navigationTitle("设置")
        }
    }
}

/// 关于页：非官方声明 + FCL-Team 署名 + 官方地址 + GPL-3.0。
struct AboutView: View {
    private let officialURL = "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("FCL-CE（iOS 社区非官方版）")
                    .font(.title2.bold())

                Text("社区开发非官方版，与 FCL-Team 官方无关。本项目为独立洁净室实现的启动器骨架，遵循 GPL-3.0 开源。")

                Text("原项目署名：FCL-Team")
                    .font(.headline)

                if let url = URL(string: officialURL) {
                    Link("官方发布地址", destination: url)
                }

                Text("当前版本：仅启动器模式，游戏运行时未集成（T03 待实现）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("关于")
    }
}
