import SwiftUI

/// 关于页（S-16/T-13/D5）：合规面板 + 构建信息 + 官方地址 + 本阶段不支持项。
struct AboutView: View {
    private let officialURL = "https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5"
    private let unsupportedItems = [
        "游戏运行时（JVM / Metal / JIT / 输入注入）——需真机 spike，当前仅启动器模式",
        "红石联机中继隧道（alliance / EasyTier）——连通性待 spike，当前仅局域网配置",
        "应用内下载 APK 自更新——iOS 不可自装，改为版本提示 + 侧载文档",
        "插件管理页——Android 插件 APK 体系无 iOS 对应",
        "系统手势排除区开关——Android API 29 专属，iOS 无对应 API",
        "录音权限入口——iOS 权限模型不同",
        "游戏内菜单 / 放大镜 / TTS——依赖运行时承载"
    ]

    /// 从包内 `Info.plist` 读取版本号与构建号（v0.3.0 修复：不再硬编码过期版本号）。
    /// 读取失败时显示「未知」，不伪造版本。
    private var buildInfoText: String {
        let info = Bundle.main.infoDictionary
        let shortVersion = info?["CFBundleShortVersionString"] as? String ?? "未知"
        let buildNumber = info?["CFBundleVersion"] as? String ?? "未知"
        return "版本：\(shortVersion)（构建 \(buildNumber)）· 最低系统：iOS 15.0"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("FCL-CE（iOS 社区非官方版）")
                    .font(.title2.bold())

                Text("社区开发非官方版，与 FCL-Team 官方无关。本项目为独立洁净室实现的启动器，遵循 GPL-3.0 开源。")

                Text("原项目署名：FCL-Team")
                    .font(.headline)

                if let url = URL(string: officialURL) {
                    Link("官方发布地址", destination: url)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("构建信息").font(.headline)
                    Text(buildInfoText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("签名：ad-hoc（ldid 注入 get-task-allow）· 分发：TrollStore 侧载")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("本阶段不支持项").font(.headline)
                    ForEach(unsupportedItems, id: \.self) { item in
                        HStack(alignment: .top) {
                            Image(systemName: "minus.circle")
                                .foregroundStyle(.orange)
                            Text(item).font(.footnote)
                        }
                    }
                }

                Text("上列项目为明确不做或需运行时/真机验证，非遗漏。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("关于")
    }
}
