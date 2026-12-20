import SwiftUI

/// 把 MetalSurface 桥接到 SwiftUI 的框架视图（不含真实渲染）。
/// 仅负责生命周期：创建承载视图、同步渲染后端名称；不提交任何帧。
struct GameSurfaceHostingView: UIViewRepresentable {
    /// 期望绑定的渲染后端名称（仅记录，不初始化后端）。
    var rendererName: String = ""

    func makeUIView(context: Context) -> MetalSurface {
        let surface = MetalSurface()
        surface.attachRenderer(named: rendererName)
        return surface
    }

    func updateUIView(_ uiView: MetalSurface, context: Context) {
        uiView.attachRenderer(named: rendererName)
    }
}
