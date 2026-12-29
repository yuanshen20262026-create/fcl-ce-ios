import SwiftUI

/// v0.3.7 R2.3 游戏表面骨架页（仅 SwiftUI 容器，承载 GameSurfaceHostingView(.nativeBridgeGame)）。
///
/// 本轮**仅**完成 CAMetalLayer 注册 / 注销与真实 EGL 上下文自检所需表面承载：
///  - 通过 `GameSurfaceHostingView` 创建 `MetalSurface` 并注册 CAMetalLayer 到
///    `NativeSurfaceRegistry`；停掉自有 CADisplayLink 与 shader pipeline；
///  - 不启动 JVM/游戏、不注入输入、不创建游戏窗口；
///  - **未真机验证、本版仍不能进游戏**，R3 才接入虚拟触控层与 LaunchService 启动链路。
struct GameSurfaceView: View {
    /// 期望绑定的渲染后端名（R2.3 固定 libgl4es_114.dylib）。
    var rendererName: String = "libgl4es_114.dylib"
    /// 可选遥测对象，用于外部读取表面尺寸与状态。
    var telemetry: MetalSurfaceTelemetry? = nil
    /// 表面注册/注销状态回调（主线程）。
    var onSurfaceStatus: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            GameSurfaceHostingView(
                rendererName: rendererName,
                renderMode: .nativeBridgeGame,
                telemetry: telemetry
            )
            .frame(maxWidth: .infinity, minHeight: 220)
            .cornerRadius(10)

            Text("R2.3 原生桥表面骨架：已按 .nativeBridgeGame 配置 CAMetalLayer 并交由 NativeSurfaceRegistry 注册；未启动 JVM/游戏、未注入输入；未真机验证，本版仍不能进游戏。")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
        .padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            let status = NativeSurfaceRegistry.shared.loadStatus
            onSurfaceStatus?(status.displayText)
        }
    }
}
