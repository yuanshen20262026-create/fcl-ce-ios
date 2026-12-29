import SwiftUI
import UIKit
import QuartzCore

/// 把 MetalSurface 桥接到 SwiftUI 的承载视图（M2 生命周期精确驱动成帧启停，M4 增 `renderMode` 透传，
/// R2.3 增 `.nativeBridgeGame` 的 CAMetalLayer 注册/尺寸同步/注销）。
/// makeUIView 装配后端名、渲染模式与遥测并 start()；updateUIView 同步外部变更；
/// dismantleUIView 在视图销毁时注销表面并 stop()，避免离屏空转或 displayLink 泄漏。
/// R2.3 诚实边界：仅承载表面与 EGL 自检所需 layer，未真机验证，本版仍不能进游戏。
struct GameSurfaceHostingView: UIViewRepresentable {
    /// 期望绑定的渲染后端名称（仅用于标识与遥测，不初始化第三方后端）。
    var rendererName: String = ""
    /// 渲染模式（`.colorFrame` 保持 M2 纯色帧，`.cubeSelfCheck` 为 M4 几何自检，
    /// `.nativeBridgeGame` 为 R2.3 原生桥承载，停掉自有 CADisplayLink 与 shader pipeline）。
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
        if renderMode == .nativeBridgeGame {
            surface.layoutIfNeeded()
            let (w, h) = Self.evenDrawableSize(for: surface)
            let registered = NativeSurfaceRegistry.shared.register(
                layer: surface.metalLayer,
                width: w,
                height: h
            )
            Logging.structured("R2.3 CAMetalLayer 注册到 NativeSurfaceRegistry", fields: [
                "registered": "\(registered)",
                "width": "\(w)",
                "height": "\(h)",
                "state": "未真机验证，本版仍不能进游戏"
            ])
            if registered {
                NativeSurfaceRegistry.shared.pushSize(width: w, height: h)
            }
        }
        return surface
    }

    func updateUIView(_ uiView: MetalSurface, context: Context) {
        uiView.telemetry = telemetry
        let modeChanged = uiView.renderMode != renderMode
        uiView.renderMode = renderMode
        uiView.inputRotation = inputRotation
        uiView.attachRenderer(named: rendererName)
        if renderMode == .nativeBridgeGame {
            uiView.layoutIfNeeded()
            let (w, h) = Self.evenDrawableSize(for: uiView)
            if modeChanged {
                NativeSurfaceRegistry.shared.register(layer: uiView.metalLayer, width: w, height: h)
            } else {
                NativeSurfaceRegistry.shared.setSurfaceSize(width: w, height: h)
            }
            NativeSurfaceRegistry.shared.pushSize(width: w, height: h)
        }
    }

    static func dismantleUIView(_ uiView: MetalSurface, coordinator: Coordinator) {
        if uiView.renderMode == .nativeBridgeGame {
            NativeSurfaceRegistry.shared.unregister(layer: uiView.metalLayer)
        }
        uiView.stop()
    }

    /// 偶数物理像素对齐（与 Amethyst updateSavedResolution 一致）。
    private static func evenDrawableSize(for surface: MetalSurface) -> (Int, Int) {
        let scale = surface.metalLayer.contentsScale > 0 ? surface.metalLayer.contentsScale : UIScreen.main.scale
        let rawW = Int(round(surface.bounds.width * scale))
        let rawH = Int(round(surface.bounds.height * scale))
        let w = max(2, rawW - (rawW % 2))
        let h = max(2, rawH - (rawH % 2))
        return (w, h)
    }
}
