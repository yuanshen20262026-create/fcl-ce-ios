import SwiftUI

/// 把 MetalSurface 桥接到 SwiftUI 的承载视图（M2：生命周期精确驱动成帧启停）。
/// makeUIView 装配后端名与遥测并 start()；updateUIView 同步外部变更；
/// dismantleUIView 在视图销毁时 stop()，避免离屏空转或 displayLink 泄漏。
struct GameSurfaceHostingView: UIViewRepresentable {
    /// 期望绑定的渲染后端名称（仅用于标识与遥测，不初始化第三方后端）。
    var rendererName: String = ""
    /// 可选的实时遥测对象，用于向 SwiftUI 回传帧计数与状态。
    var telemetry: MetalSurfaceTelemetry? = nil

    func makeUIView(context: Context) -> MetalSurface {
        let surface = MetalSurface()
        surface.telemetry = telemetry
        surface.attachRenderer(named: rendererName)
        surface.start()
        return surface
    }

    func updateUIView(_ uiView: MetalSurface, context: Context) {
        uiView.telemetry = telemetry
        uiView.attachRenderer(named: rendererName)
    }

    static func dismantleUIView(_ uiView: MetalSurface, coordinator: Coordinator) {
        uiView.stop()
    }
}
