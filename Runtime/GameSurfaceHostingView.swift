import SwiftUI
import UIKit
import QuartzCore

/// 把 MetalSurface 桥接到 SwiftUI 的承载视图（M2 生命周期精确驱动成帧启停，M4 增 `renderMode` 透传，
/// R2.3 增 `.nativeBridgeGame` 的 CAMetalLayer 注册/尺寸同步/注销）。
/// makeUIView 装配后端名、渲染模式与遥测并 start()；updateUIView 同步外部变更；
/// dismantleUIView 在视图销毁时注销表面并 stop()，避免离屏空转或 displayLink 泄漏。
/// R2.3 诚实边界：仅承载表面与 EGL 自检所需 layer，未真机验证，本版仍不能进游戏。
///
/// v0.3.8 R4 P1（表面尺寸一致性）：本视图是 `surfaceStack` 中间的子视图（上方状态条、下方触控条），
/// 其像素尺寸远小于整屏。注册/同步/推送的尺寸一律取 `MetalSurface.bounds * contentsScale`（偶数化），
/// 并通过 `onSurfacePixelSizeChange` 回传 SwiftUI，供 `LaunchService`（`-Dcacio.managed.screensize`、
/// `RuntimeBridge.startGame` surface 尺寸）与手势像素换算复用，保证 EGL surface 与 GLFW window 同尺寸。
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
    /// 子视图实际像素尺寸（偶数化）回调；主线程异步回传，避免在布局过程中修改 SwiftUI 状态。
    var onSurfacePixelSizeChange: ((Int, Int) -> Void)? = nil

    /// 协调器：保存最近一次回传尺寸（去重）与最新回调，避免布局回调触发 SwiftUI 状态循环刷新。
    final class Coordinator {
        /// SwiftUI 侧最新尺寸回调（每次 `updateUIView` 刷新，避免闭包过期）。
        var onPixelSizeChange: ((Int, Int) -> Void)? = nil
        /// 最近一次已回传尺寸（用于去重，避免无变化时反复 setState）。
        fileprivate var lastNotifiedSize: (width: Int, height: Int)? = nil
        /// 当前 `MetalSurface` 是否已成功注册到原生桥（注销时复位）。
        fileprivate var hasRegisteredCurrentLayer: Bool = false

        /// 仅在尺寸变化时把像素尺寸异步回传主线程（由 `syncSurfaceSize` 调用）。
        func notifyIfChanged(width: Int, height: Int) {
            guard width > 0, height > 0 else { return }
            if let last = lastNotifiedSize, last.width == width, last.height == height { return }
            lastNotifiedSize = (width, height)
            let callback = onPixelSizeChange
            DispatchQueue.main.async {
                callback?(width, height)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        return Coordinator()
    }

    func makeUIView(context: Context) -> MetalSurface {
        let surface = MetalSurface()
        surface.telemetry = telemetry
        surface.renderMode = renderMode
        surface.inputRotation = inputRotation
        surface.attachRenderer(named: rendererName)
        surface.start()
        context.coordinator.onPixelSizeChange = onSurfacePixelSizeChange
        if renderMode == .nativeBridgeGame {
            // 布局变化（首次布局 / 旋转 / 安全区变化）时同步子视图真实像素尺寸。
            surface.onLayoutChange = { [weak surface, weak coordinator = context.coordinator] _, _ in
                guard let surface = surface, let coordinator = coordinator else { return }
                Self.syncSurfaceSize(for: surface, coordinator: coordinator)
            }
            surface.layoutIfNeeded()
            Self.syncSurfaceSize(for: surface, coordinator: context.coordinator)
        }
        return surface
    }

    func updateUIView(_ uiView: MetalSurface, context: Context) {
        uiView.telemetry = telemetry
        let modeChanged = uiView.renderMode != renderMode
        uiView.renderMode = renderMode
        uiView.inputRotation = inputRotation
        uiView.attachRenderer(named: rendererName)
        context.coordinator.onPixelSizeChange = onSurfacePixelSizeChange
        if renderMode == .nativeBridgeGame {
            if uiView.onLayoutChange == nil {
                uiView.onLayoutChange = { [weak uiView, weak coordinator = context.coordinator] _, _ in
                    guard let uiView = uiView, let coordinator = coordinator else { return }
                    Self.syncSurfaceSize(for: uiView, coordinator: coordinator)
                }
            }
            if modeChanged {
                // 模式切换后需要重新注册（旧注册可能指向别的 layer / 已被注销）。
                context.coordinator.hasRegisteredCurrentLayer = false
            }
            uiView.layoutIfNeeded()
            Self.syncSurfaceSize(for: uiView, coordinator: context.coordinator)
        }
    }

    static func dismantleUIView(_ uiView: MetalSurface, coordinator: Coordinator) {
        if uiView.renderMode == .nativeBridgeGame {
            NativeSurfaceRegistry.shared.unregister(layer: uiView.metalLayer)
            coordinator.hasRegisteredCurrentLayer = false
            coordinator.lastNotifiedSize = nil
        }
        uiView.onLayoutChange = nil
        uiView.stop()
    }

    /// 把承载 CAMetalLayer 的子视图真实像素尺寸同步到原生桥（必要时注册，否则仅更新尺寸），
    /// 并把同一尺寸回传给 SwiftUI（供 `cacio.managed.screensize`、`startGame` 与手势像素共用）。
    /// 尺寸取自 `MetalSurface.bounds * contentsScale`（偶数化），与 `metalLayer.drawableSize` 对齐。
    private static func syncSurfaceSize(for surface: MetalSurface, coordinator: Coordinator) {
        guard surface.bounds.width > 0.5, surface.bounds.height > 0.5 else { return }
        let registry = NativeSurfaceRegistry.shared
        // v0.3.8 R4 P2：若已有其它 layer 注册为当前表面（例如游戏页与自检卡同时挂载），
        // 本视图不得改写当前 surface 尺寸 / pushSize / registeredSurfaceSize，直接放弃本次同步。
        if registry.hasCurrentSurface, !registry.isCurrent(layer: surface.metalLayer) {
            return
        }
        let (w, h) = evenDrawableSize(for: surface)
        if !coordinator.hasRegisteredCurrentLayer || !registry.hasCurrentSurface {
            let registered = registry.register(layer: surface.metalLayer, width: w, height: h)
            if registered {
                coordinator.hasRegisteredCurrentLayer = true
                Logging.structured("R2.3 CAMetalLayer 注册到 NativeSurfaceRegistry", fields: [
                    "registered": "\(registered)",
                    "width": "\(w)",
                    "height": "\(h)",
                    "scope": "surfaceSubviewPixels",
                    "state": "未真机验证，本版仍不能进游戏"
                ])
            }
        } else {
            _ = registry.setSurfaceSize(width: w, height: h)
        }
        _ = registry.pushSize(width: w, height: h)
        coordinator.notifyIfChanged(width: w, height: h)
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
