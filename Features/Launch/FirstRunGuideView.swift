import SwiftUI

/// 三步首启引导（L-02）：选版本 → 渲染器 → 首启。
struct FirstRunGuideView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.presentationMode) private var presentationMode
    @State private var step = 0
    @State private var selectedProfileId: String = ""
    @State private var renderer: LaunchOptions.RendererChoice = .automatic

    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                stepIndicator
                Spacer()
                stepContent
                Spacer()
                HStack {
                    if step > 0 {
                        Button("上一步") { step -= 1 }
                    }
                    Spacer()
                    Button(step == 2 ? "完成" : "下一步") { advance() }
                }
                .padding()
            }
            .navigationTitle("首次启动引导")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("跳过") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
    }

    private var stepIndicator: some View {
        HStack(spacing: 8) {
            ForEach(0..<3) { index in
                Circle()
                    .fill(index <= step ? Color.blue : Color.gray.opacity(0.3))
                    .frame(width: 10, height: 10)
            }
        }
        .padding(.top)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case 0:
            VStack(spacing: 12) {
                Image(systemName: "square.stack.3d.up").font(.largeTitle)
                Text("选择版本").font(.title3.bold())
                if container.profileStore.all.isEmpty {
                    Text("尚无实例，请先到「版本」页安装。").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Picker("实例", selection: $selectedProfileId) {
                        ForEach(container.profileStore.all) { p in
                            Text(p.title).tag(p.identifier)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
        case 1:
            VStack(spacing: 12) {
                Image(systemName: "sparkles").font(.largeTitle)
                Text("选择渲染器").font(.title3.bold())
                Picker("渲染器", selection: $renderer) {
                    ForEach(LaunchOptions.RendererChoice.allCases, id: \.self) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .pickerStyle(.menu)
                Text("不确定时保持 automatic（自动）。").font(.footnote).foregroundStyle(.secondary)
            }
        default:
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle").font(.largeTitle).foregroundStyle(.green)
                Text("准备就绪").font(.title3.bold())
                Text("引导已完成。当前仍为仅启动器模式，游戏执行需运行时（后续批次）。")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func advance() {
        if step < 2 {
            step += 1
            return
        }
        var config = container.configStore.configuration
        config.activeProfileIdentifier = selectedProfileId
        config.launchOptions.renderer = renderer
        try? container.configStore.save(config)
        presentationMode.wrappedValue.dismiss()
    }
}
