import SwiftUI

/// 主题色 / 透明度 / 动画 / 背景 / 壁纸占位 / 缩放（S-05~S-09）。
struct ThemeSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var draft: ThemeSettings

    init() {
        _draft = State(initialValue: .standard)
    }

    var body: some View {
        Form {
            Section("主题色") {
                TextField("主色（#RRGGBB）", text: $draft.primaryHex)
                    .textFieldStyle(.roundedBorder)
                    .autocapitalization(.none)
                Button("由主色生成辅色") {
                    draft.accentHex = ThemeStore.deriveAccent(from: draft.primaryHex)
                }
                Text("辅色：\(draft.accentHex)").font(.caption).foregroundStyle(.secondary)
            }
            Section("外观") {
                Slider(value: $draft.opacity, in: 0.3...1.0) {
                    Text("透明度")
                }
                Slider(value: $draft.animationSpeed, in: 0.0...2.0) {
                    Text("动画速度")
                }
                Picker("壁纸", selection: $draft.wallpaperKind) {
                    ForEach(WallpaperKind.allCases, id: \.self) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
            }
            Section("UI 缩放") {
                Stepper("档位：\(draft.uiScale)", value: $draft.uiScale, in: 1...6)
            }
            Section {
                Button("保存主题") {
                    try? container.themeStore.apply(draft)
                }
                Text("动态壁纸当前用静态渐变占位，不含视频资源（D1 决策）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("主题设置")
        .onAppear { draft = container.configStore.configuration.theme }
    }
}
