import SwiftUI

/// 仅启动器模式提示页：明确告知游戏运行时未集成，不假装已实现 JVM。
struct RuntimePlaceholderView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "wrench")
                .font(.largeTitle)
                .foregroundStyle(.orange)
            Text("仅启动器模式")
                .font(.headline)
            Text("当前版本为最小可运行骨架：界面与数据层可用，Java 运行时、Metal 渲染与 JIT 桥接尚未集成（T03）。")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
