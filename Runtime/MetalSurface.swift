import UIKit
import QuartzCore
import Metal

/// Metal 表面渲染模式（M4 新增可选模式，R2.3 增 `.nativeBridgeGame`）。
/// - `.colorFrame`：M2 基线全屏三角形纯色帧。
/// - `.cubeSelfCheck`：M4 最小立方体几何自检（非游戏画面 / 非 MC 方块）。
/// - `.nativeBridgeGame`：R2.3 原生桥表面，仅配置 CAMetalLayer，由 MetalANGLE/EGL 独占呈现
///   （停掉自有 CADisplayLink 与 shader pipeline；未真机验证，本版仍不能进游戏）。
enum MetalRenderMode: String, Equatable, Hashable {
    case colorFrame
    case cubeSelfCheck
    case nativeBridgeGame
}

/// Metal 表面运行状态。
enum MetalSurfaceState: String {
    case idle
    case rendering
    case paused
    case deviceUnavailable
    case pipelineFailed
    case stopped
    case nativeBridgeOwned
}

/// Metal 表面遥测快照（值语义，供 UI 展示与诊断）。
struct MetalSurfaceSnapshot {
    var state: MetalSurfaceState = .idle
    var deviceName: String? = nil
    var rendererName: String = ""
    var frameCount: UInt64 = 0
    var lastFrameAt: Date? = nil
    var pauseReason: String? = nil
    var errorMessage: String? = nil

    /// 人类可读的成帧状态摘要。
    func summary() -> String {
        var parts: [String] = [
            "state=\(state.rawValue)",
            "renderer=\(rendererName.isEmpty ? "未绑定" : rendererName)",
            "device=\(deviceName ?? "无")",
            "frame=\(frameCount)"
        ]
        if let pauseReason = pauseReason, !pauseReason.isEmpty {
            parts.append("pauseReason=\(pauseReason)")
        }
        if let errorMessage = errorMessage, !errorMessage.isEmpty {
            parts.append("error=\(errorMessage)")
        }
        return parts.joined(separator: "；")
    }
}

/// Metal 表面遥测（ObservableObject + @Published，iOS 13+/14+ 公开特性）。
/// 只在主线程更新，驱动 SwiftUI 自检视图实时刷新帧计数与状态。
final class MetalSurfaceTelemetry: ObservableObject {
    @Published private(set) var snapshot: MetalSurfaceSnapshot

    init(snapshot: MetalSurfaceSnapshot = MetalSurfaceSnapshot()) {
        self.snapshot = snapshot
    }

    func update(_ snapshot: MetalSurfaceSnapshot) {
        self.snapshot = snapshot
    }
}

/// 静态图形能力探测结果（无 UIView 场景下供 RuntimeBridge.capability() 调用）。
struct MetalGraphicsProbe {
    var deviceAvailable: Bool = false
    var pipelineAvailable: Bool = false
    var deviceName: String? = nil
    var failureReason: String? = nil

    /// 人类可读的图形探测摘要。
    func summary() -> String {
        var text = "deviceAvailable=\(deviceAvailable) pipelineAvailable=\(pipelineAvailable) device=\(deviceName ?? "无")"
        if let failureReason = failureReason, !failureReason.isEmpty {
            text += " failureReason=\(failureReason)"
        }
        return text
    }
}

/// 内联 Metal shader 编译失败原因（只用于本地错误处理与日志）。
private enum MetalSurfaceError: LocalizedError {
    case shaderFunctionMissing(String)

    var errorDescription: String? {
        switch self {
        case .shaderFunctionMissing(let name):
            return "内联 shader 缺少函数：\(name)"
        }
    }
}

/// Metal 画面承载视图（M2：真实 MTLDevice / CAMetalLayer / 渲染管线 / 固定色帧）。
/// 以 `CADisplayLink(target:selector:)` 按显示刷新率提交纯色全屏三角形帧，
/// 处理设备不可用、bounds 变化、前后台切换与内存警告；绝不宣称游戏画面已渲染。
final class MetalSurface: UIView {
    /// 内联 Metal shader（全屏三角形 + 固定色；避免新增 .metal 编译阶段）。
    /// 颜色与 `clearColor` 一致，清屏与绘制双重保证不会出现黑屏。
    private static let shaderSource = """
    #include <metal_stdlib>
    using namespace metal;

    struct FclVertexOut {
        float4 position [[position]];
    };

    vertex FclVertexOut fcl_vertex(uint vid [[vertex_id]]) {
        FclVertexOut out;
        // 覆盖整个 NDC 的单个大三角形：(-1,-1)、(3,-1)、(-1,3)。
        float x = (vid == 1) ? 3.0 : -1.0;
        float y = (vid == 2) ? 3.0 : -1.0;
        out.position = float4(x, y, 0.0, 1.0);
        return out;
    }

    fragment float4 fcl_fragment() {
        return float4(0.12, 0.35, 0.68, 1.0);
    }
    """

    /// 固定清屏色（与内联 shader 输出一致，M2 验收用非黑屏色）。
    private static let clearColor = MTLClearColor(red: 0.12, green: 0.35, blue: 0.68, alpha: 1.0)

    /// 遥测节流间隔（帧）：首帧必报，此后每 30 帧回报一次。
    private static let telemetryThrottleFrames: UInt64 = 30

    /// 用 CAMetalLayer 作为 backing layer（QuartzCore，iOS 15 可用）。
    override class var layerClass: AnyClass {
        return CAMetalLayer.self
    }

    /// 安全转换：layerClass 已声明为 CAMetalLayer，必然成功。
    /// internal 可见性供 GameSurfaceHostingView 在 R2.3 注册到 NativeSurfaceRegistry。
    var metalLayer: CAMetalLayer {
        return layer as! CAMetalLayer
    }

    /// 渲染后端名称（仅用于日志/遥测标识，不初始化 GL4ES/MoltenVK）。
    private(set) var rendererName: String = ""
    /// 渲染模式（默认保持 M2 纯色帧；切到 `.cubeSelfCheck` 时重建管线）。
    var renderMode: MetalRenderMode = .colorFrame {
        didSet {
            guard oldValue != renderMode else { return }
            cubeRenderer = nil
            if renderMode == .nativeBridgeGame {
                // R2.3：停掉自有 CADisplayLink 与 shader pipeline，仅保留 CAMetalLayer。
                displayLink?.invalidate()
                displayLink = nil
                commandQueue = nil
                pipelineState = nil
                state = .nativeBridgeOwned
            } else if oldValue == .nativeBridgeGame {
                // 从原生桥模式切回自有渲染模式：重建 Metal 资源与 CADisplayLink（不残留 .nativeBridgeOwned）。
                displayLink?.invalidate()
                displayLink = nil
                start()
            } else if displayLink != nil {
                if !buildPipeline() {
                    displayLink?.invalidate()
                    displayLink = nil
                    publishSnapshot()
                }
            }
            updateAccessibilityLabel()
            publishSnapshot()
        }
    }
    /// 遥测接收者（弱持有，避免循环引用）。
    weak var telemetry: MetalSurfaceTelemetry?

    /// 布局变化回调（主线程；仅在 bounds 非零时触发）。
    /// P1（v0.3.8 R4）：供 `GameSurfaceHostingView` 在子视图实际尺寸变化时同步表面像素尺寸。
    var onLayoutChange: ((CGRect, CGFloat) -> Void)? = nil
    /// 输入驱动的立方体旋转状态（仅作用于 M4 几何自检，未注入游戏）。
    var inputRotation: CubeRotationState = .automatic {
        didSet {
            guard oldValue != inputRotation else { return }
            cubeRenderer?.setRotation(inputRotation)
        }
    }

    private(set) var device: MTLDevice?
    private(set) var commandQueue: MTLCommandQueue?
    private(set) var pipelineState: MTLRenderPipelineState?
    private(set) var displayLink: CADisplayLink?
    private var cubeRenderer: CubeRenderer? = nil

    private var state: MetalSurfaceState = .idle
    private var frameCount: UInt64 = 0
    private var lastFrameAt: Date? = nil
    private var pauseReason: String? = nil
    private var errorMessage: String? = nil

    override init(frame: CGRect) {
        super.init(frame: frame)
        commonInit()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        displayLink?.invalidate()
        displayLink = nil
    }

    // MARK: - 公共生命周期

    /// 启动 Metal 资源与 CADisplayLink（`.nativeBridgeGame` 仅配置 CAMetalLayer，不建 displayLink / 管线）。
    /// 重复调用安全。
    func start() {
        if renderMode == .nativeBridgeGame {
            guard setupMetal() else {
                publishSnapshot()
                return
            }
            state = .nativeBridgeOwned
            pauseReason = nil
            errorMessage = nil
            publishSnapshot()
            Logging.structured("MetalSurface 已切至 R2.3 原生桥持有模式（停掉自有 CADisplayLink 与 shader pipeline；未真机验证，本版仍不能进游戏）",
                               fields: ["snapshot": snapshot().summary()])
            return
        }
        guard displayLink == nil else {
            return
        }
        guard setupMetal() else {
            publishSnapshot()
            return
        }
        let link = CADisplayLink(target: self, selector: #selector(renderFrame(_:)))
        link.preferredFramesPerSecond = 60
        link.add(to: .main, forMode: .common)
        displayLink = link
        state = .rendering
        pauseReason = nil
        errorMessage = nil
        publishSnapshot()
        Logging.structured("MetalSurface 已启动", fields: ["snapshot": snapshot().summary()])
    }

    /// 停止帧提交并释放 displayLink；资源保留以便再次 start()。
    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        state = .stopped
        pauseReason = nil
        publishSnapshot()
        Logging.note("MetalSurface 已停止：\(snapshot().summary())")
    }

    /// 绑定渲染后端名称（仅记录并回传遥测，不创建第三方渲染后端）。
    func attachRenderer(named name: String) {
        rendererName = name
        updateAccessibilityLabel()
        publishSnapshot()
    }

    /// 当前成帧状态快照。
    func snapshot() -> MetalSurfaceSnapshot {
        return MetalSurfaceSnapshot(
            state: state,
            deviceName: device?.name,
            rendererName: rendererName,
            frameCount: frameCount,
            lastFrameAt: lastFrameAt,
            pauseReason: pauseReason,
            errorMessage: errorMessage
        )
    }

    // MARK: - 静态图形能力探测

    /// 无 UIView 场景下探测 MTLDevice 与内联 shader 渲染管线是否可用。
    /// 任何失败均保守降级并记录错误日志，绝不伪造「可用」。
    static func probeGraphicsCapability() -> MetalGraphicsProbe {
        guard let device = MTLCreateSystemDefaultDevice() else {
            let probe = MetalGraphicsProbe(
                deviceAvailable: false,
                pipelineAvailable: false,
                deviceName: nil,
                failureReason: "MTLCreateSystemDefaultDevice() 返回 nil"
            )
            Logging.error("图形能力探测失败：\(probe.summary())")
            return probe
        }
        do {
            _ = try compilePipeline(device: device)
            let probe = MetalGraphicsProbe(
                deviceAvailable: true,
                pipelineAvailable: true,
                deviceName: device.name,
                failureReason: nil
            )
            Logging.structured("图形能力探测成功", fields: ["device": device.name, "pipeline": "inline-shader"])
            return probe
        } catch {
            let probe = MetalGraphicsProbe(
                deviceAvailable: true,
                pipelineAvailable: false,
                deviceName: device.name,
                failureReason: "\(error)"
            )
            Logging.error("图形管线探测失败：\(probe.summary())")
            return probe
        }
    }

    // MARK: - 初始化与布局

    private func commonInit() {
        backgroundColor = UIColor(red: 0.12, green: 0.35, blue: 0.68, alpha: 1.0)
        isUserInteractionEnabled = false
        updateAccessibilityLabel()
        metalLayer.contentsScale = UIScreen.main.scale
        metalLayer.isOpaque = true
        metalLayer.framebufferOnly = true
        metalLayer.pixelFormat = .bgra8Unorm

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(didReceiveMemoryWarningNotification),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateDrawableSize()
        // P1（v0.3.8 R4）：把子视图真实尺寸变化通知外部（避免只依赖 SwiftUI updateUIView 时机）。
        if bounds.width > 0.5, bounds.height > 0.5 {
            onLayoutChange?(bounds, metalLayer.contentsScale)
        }
    }

    // MARK: - Metal 资源装配

    /// 创建 MTLDevice / CAMetalLayer.device；非原生桥模式继续创建 commandQueue / pipelineState。
    /// - Returns: 资源是否全部就绪；失败时已设置 state 与 errorMessage。
    private func setupMetal() -> Bool {
        guard let device = MTLCreateSystemDefaultDevice() else {
            state = .deviceUnavailable
            errorMessage = "MTLCreateSystemDefaultDevice() 返回 nil"
            Logging.error("MTLDevice 不可用：\(errorMessage ?? "")")
            return false
        }
        self.device = device
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.contentsScale = UIScreen.main.scale
        metalLayer.isOpaque = true
        metalLayer.framebufferOnly = true

        if renderMode == .nativeBridgeGame {
            // R2.3：只配置 CAMetalLayer，不建 commandQueue / shader pipeline / displayLink。
            commandQueue = nil
            pipelineState = nil
            cubeRenderer = nil
            updateDrawableSize()
            return true
        }

        guard let queue = device.makeCommandQueue() else {
            state = .pipelineFailed
            errorMessage = "MTLDevice.makeCommandQueue() 返回 nil"
            Logging.error("Metal 命令队列创建失败：\(errorMessage ?? "")")
            return false
        }
        commandQueue = queue

        guard buildPipeline() else {
            return false
        }
        updateDrawableSize()
        return true
    }

    /// 按 `renderMode` 编译内联 shader 并创建渲染管线状态（M4 几何自检委托 CubeRenderer）。
    private func buildPipeline() -> Bool {
        guard let device = device else {
            state = .deviceUnavailable
            errorMessage = "MTLDevice 尚未就绪"
            return false
        }
        do {
            switch renderMode {
            case .colorFrame:
                cubeRenderer = nil
                pipelineState = try Self.compilePipeline(device: device)
            case .cubeSelfCheck:
                pipelineState = nil
                let renderer = try CubeRenderer(device: device)
                cubeRenderer = renderer
                renderer.rebuildDepthTexture(metalLayer.drawableSize)
                renderer.setRotation(inputRotation)
            case .nativeBridgeGame:
                // R2.3：不编译任何 shader，不建立自有渲染管线。
                pipelineState = nil
                cubeRenderer = nil
            }
            return true
        } catch {
            state = .pipelineFailed
            errorMessage = "渲染管线创建失败：\(error)"
            Logging.error("Metal 渲染管线创建失败（\(renderMode.rawValue)）：\(errorMessage ?? "")")
            return false
        }
    }

    /// 内联 shader 编译与渲染管线创建的唯一实现（实例成帧与静态探测共用）。
    private static func compilePipeline(device: MTLDevice) throws -> MTLRenderPipelineState {
        let library = try device.makeLibrary(source: shaderSource, options: nil)
        guard let vertexFunction = library.makeFunction(name: "fcl_vertex") else {
            throw MetalSurfaceError.shaderFunctionMissing("fcl_vertex")
        }
        guard let fragmentFunction = library.makeFunction(name: "fcl_fragment") else {
            throw MetalSurfaceError.shaderFunctionMissing("fcl_fragment")
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    /// 同步 drawableSize；宽高任一 <= 0 时不提交（避免 layout 中途零尺寸）。
    private func updateDrawableSize() {
        let scale = metalLayer.contentsScale > 0 ? metalLayer.contentsScale : UIScreen.main.scale
        let width = bounds.width * scale
        let height = bounds.height * scale
        guard width > 0, height > 0 else {
            return
        }
        metalLayer.drawableSize = CGSize(width: width, height: height)
        cubeRenderer?.rebuildDepthTexture(metalLayer.drawableSize)
    }

    // MARK: - 每帧渲染

    /// CADisplayLink 回调（主线程）：按 `renderMode` 提交纯色帧或 M4 几何自检帧。
    @objc private func renderFrame(_ link: CADisplayLink) {
        _ = link
        guard state == .rendering,
              renderMode != .nativeBridgeGame,
              let commandQueue = commandQueue,
              let drawable = metalLayer.nextDrawable() else {
            return
        }

        let passDescriptor = MTLRenderPassDescriptor()
        passDescriptor.colorAttachments[0].texture = drawable.texture
        passDescriptor.colorAttachments[0].loadAction = .clear
        passDescriptor.colorAttachments[0].storeAction = .store
        passDescriptor.colorAttachments[0].clearColor = Self.clearColor

        // depthAttachment 必须在 makeRenderCommandEncoder 之前配置，否则编码器不会读取深度附件。
        var activeCubeRenderer: CubeRenderer? = nil
        switch renderMode {
        case .colorFrame:
            break
        case .cubeSelfCheck:
            guard let cubeRenderer = cubeRenderer,
                  let depthAttachment = passDescriptor.depthAttachment,
                  let depthTexture = cubeRenderer.currentDepthTexture(for: metalLayer.drawableSize) else {
                handlePipelineFailure("M4 几何自检管线或深度纹理不可用，保守降级")
                return
            }
            depthAttachment.texture = depthTexture
            depthAttachment.loadAction = .clear
            depthAttachment.storeAction = .dontCare
            depthAttachment.clearDepth = 1.0
            activeCubeRenderer = cubeRenderer
        case .nativeBridgeGame:
            // 由 MetalANGLE + eglSwapBuffers 独占呈现，自有 displayLink 已停用。
            return
        }

        guard let commandBuffer = commandQueue.makeCommandBuffer(),
              let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor) else {
            Logging.error("Metal 命令缓冲或编码器创建失败，本帧跳过")
            return
        }

        switch renderMode {
        case .colorFrame:
            guard let pipelineState = pipelineState else {
                encoder.endEncoding()
                handlePipelineFailure("M2 纯色帧管线缺失，保守降级")
                return
            }
            encoder.setRenderPipelineState(pipelineState)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        case .cubeSelfCheck:
            guard let cubeRenderer = activeCubeRenderer,
                  cubeRenderer.encode(encoder: encoder, drawableSize: metalLayer.drawableSize) else {
                encoder.endEncoding()
                handlePipelineFailure("M4 几何自检编码失败，保守降级")
                return
            }
        case .nativeBridgeGame:
            encoder.endEncoding()
            return
        }

        encoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()

        frameCount += 1
        lastFrameAt = Date()

        // 首帧必记日志，之后按 30 帧节流，避免刷盘；几何自检模式显式标注非游戏画面。
        if frameCount == 1 || frameCount % Self.telemetryThrottleFrames == 0 {
            let message = renderMode == .cubeSelfCheck
                ? "M4 几何自检帧提交（非游戏画面 / 非 MC 方块）"
                : "Metal 帧提交成功"
            Logging.structured(message, fields: [
                "frame": "\(frameCount)",
                "mode": renderMode.rawValue,
                "device": device?.name ?? "无",
                "renderer": rendererName.isEmpty ? "未绑定" : rendererName
            ])
            publishSnapshot()
        }
    }

    /// 管线或深度资源失败一律保守降级为 `.pipelineFailed` + error 日志，绝不静默成功。
    private func handlePipelineFailure(_ reason: String) {
        state = .pipelineFailed
        errorMessage = reason
        displayLink?.invalidate()
        displayLink = nil
        Logging.error("Metal 渲染保守降级：\(reason)")
        publishSnapshot()
    }

    /// 按当前渲染模式更新无障碍标签（如实标注 M4 几何自检，非游戏画面）。
    private func updateAccessibilityLabel() {
        let base: String
        switch renderMode {
        case .cubeSelfCheck:
            base = "M4 几何自检表面（非游戏画面 / 非 MC 方块）"
        case .nativeBridgeGame:
            base = "R2.3 原生桥表面（CAMetalLayer 由 MetalANGLE/EGL 呈现；未真机验证，本版仍不能进游戏）"
        case .colorFrame:
            base = "渲染表面（M2 纯色帧）"
        }
        accessibilityLabel = rendererName.isEmpty ? base : "\(base)：\(rendererName)"
    }

    // MARK: - 生命周期与内存警告

    @objc private func appDidEnterBackground() {
        pauseForBackground()
    }

    @objc private func appWillEnterForeground() {
        resumeForForeground()
    }

    @objc private func didReceiveMemoryWarningNotification() {
        handleMemoryWarning()
    }

    /// 进入后台时暂停 displayLink（保留资源，不 invalidate）。
    private func pauseForBackground() {
        guard displayLink != nil, state == .rendering else {
            return
        }
        displayLink?.isPaused = true
        state = .paused
        pauseReason = "应用进入后台"
        publishSnapshot()
        Logging.note("MetalSurface 已暂停：\(pauseReason ?? "")")
    }

    /// 回到前台时恢复 displayLink；已 stop() 的表面不自动复活。
    private func resumeForForeground() {
        guard let link = displayLink, state == .paused, pauseReason == "应用进入后台" else {
            return
        }
        link.isPaused = false
        state = .rendering
        pauseReason = nil
        publishSnapshot()
        Logging.note("MetalSurface 已恢复前台成帧")
    }

    /// 收到内存警告时暂停并标记 .paused；`.nativeBridgeGame` 仅记录上报，不静默重建 EGL 上下文。
    private func handleMemoryWarning() {
        if renderMode == .nativeBridgeGame {
            Logging.structured("MetalSurface 原生桥模式收到内存警告（不销毁 layer、不静默重建 EGL 上下文；未真机验证，本版仍不能进游戏）",
                               fields: ["snapshot": snapshot().summary()])
            return
        }
        guard displayLink != nil else {
            return
        }
        displayLink?.isPaused = true
        state = .paused
        pauseReason = "收到系统内存警告"
        publishSnapshot()
        Logging.structured("MetalSurface 因内存警告暂停", fields: ["snapshot": snapshot().summary()])
    }

    /// 主线程回传遥测快照。
    private func publishSnapshot() {
        let current = snapshot()
        if Thread.isMainThread {
            telemetry?.update(current)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.telemetry?.update(current)
            }
        }
    }
}
