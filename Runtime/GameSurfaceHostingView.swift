import SwiftUI

/// 把 MetalSurface 桥接到 SwiftUI 的承载视图（M2 生命周期精确驱动成帧启停，M4 增 `renderMode` 透传）。
/// makeUIView 装配后端名、渲染模式与遥测并 start()；updateUIView 同步外部变更；
/// dismantleUIView 在视图销毁时 stop()，避免离屏空转或 displayLink 泄漏。
struct GameSurfaceHostingView: UIViewRepresentable {
    /// 期望绑定的渲染后端名称（仅用于标识与遥测，不初始化第三方后端）。
    var rendererName: String = ""
    /// 渲染模式（`.colorFrame` 保持 M2 纯色帧，`.cubeSelfCheck` 为 M4 几何自检，非游戏画面）。
    var renderMode: MetalRenderMode = .colorFrame
    /// 输入驱动的立方体旋转状态（仅作用于 M4 几何自检，未注入游戏）。
    var inputRotation: CubeRotationState = .automatic
    /// 可选的实时遥测对象，用于向 SwiftUI 回传帧计数与状态。
    var telemetry: MetalSurfaceTelemetry? = nil

    func makeUIView(context: Context) -> MetalSurface {
        let surface = MetalSurface()
        surface.telemetry = telemetry
        surface.renderMode = renderMode
        surface.inputRotation = inputRotation
        surface.attachRenderer(named: rendererName)
        surface.start()
        return surface
    }

    func updateUIView(_ uiView: MetalSurface, context: Context) {
        uiView.telemetry = telemetry
        uiView.renderMode = renderMode
        uiView.inputRotation = inputRotation
        uiView.attachRenderer(named: rendererName)
    }

    static func dismantleUIView(_ uiView: MetalSurface, coordinator: Coordinator) {
        uiView.stop()
    }
}
