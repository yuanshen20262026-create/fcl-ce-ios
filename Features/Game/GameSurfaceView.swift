import SwiftUI
import UIKit

/// 启动页（LaunchView）传给游戏页（GameSurfaceView）的启动上下文。
/// 说明：`fullScreenCover` 的内容**不自动继承** `environmentObject`，因此这里显式传参
/// （`ProfileStore` / `AccountStore` 为引用类型，`LaunchOptions` 为值类型，均无需环境对象）。
struct GameLaunchContext: Identifiable {
    /// `fullScreenCover(item:)` 的身份标识（`let` + 默认值，不进入 memberwise init）。
    let id = UUID()
    /// 所选实例 ID（`LaunchView.selectedProfileId`）。
    var profileId: String
    /// 实例仓库（引用类型，供 `LaunchService.launch` 查找实例与 `markLaunched`）。
    var profiles: ProfileStore
    /// 账户仓库（可为 nil：无账户离线启动）。
    var accountStore: AccountStore?
    /// 启动参数（`container.configStore.configuration.launchOptions`）。
    var options: LaunchOptions
}

/// v0.3.7 R3 / T05：SwiftUI 游戏页（承载 GameSurfaceHostingView(.nativeBridgeGame) +
/// 触控输入层 + 虚拟摇杆 + 快捷键 + 退出按钮）。
///
/// 输入链：`GameSurfaceInputController` → `InputBridge.attachGameInputSink` →
/// `NativeSurfaceRegistry.fclce_amethyst_input_*` → `CallbackBridge_nativeSend*` →
/// `GLFW_invoke_*` → Minecraft 输入队列。
///
/// 启动链（P0-1 修复）：`onAppear` → 等待 `NativeSurfaceRegistry.shared.hasCurrentSurface`
/// （由 `GameSurfaceHostingView.makeUIView` 调用 `register(layer:width:height:)` 置位，主线程短轮询上限约 1.5 秒）
/// → 检查 `.minecraft/versions/<实例版本号>/` → `LaunchService.shared.launch(...)` →
/// `RuntimeBridge.startGame`（JLI_Launch → PojavLauncher.main），结果用 `@State` 文案如实显示。
///
/// **未真机验证、本版仍不能进游戏**：只有用户按 `docs/NATIVE_BRIDGE_PORT_PLAN.md` §6.3
/// 清单在侧载 + JIT 真机跑通后，才允许升级能力位与文案。
struct GameSurfaceView: View {
    /// 启动页传入的启动上下文；为 nil 时只展示表面与输入层，不自动启动。
    var launchContext: GameLaunchContext? = nil
    /// 期望绑定的渲染后端名（R3 固定 libgl4es_114.dylib）。
    var rendererName: String = "libgl4es_114.dylib"
    /// 可选遥测对象，用于外部读取表面尺寸与状态。
    var telemetry: MetalSurfaceTelemetry? = nil
    /// 表面注册/注销状态回调（主线程）。
    var onSurfaceStatus: ((String) -> Void)? = nil
    /// 用户点击退出时的回调（主线程）。
    var onExit: (() -> Void)? = nil

    @State private var inputController = GameSurfaceInputController()
    @State private var joystickOffset: CGSize = .zero
    @State private var bridgeStatus: String = "Amethyst 原生桥尚未加载；未真机验证，本版仍不能进游戏"
    @State private var showControlsHint: Bool = true

    // v0.3.7 P0-1：启动流程状态（全部只在主线程修改）。
    /// `onAppear` 可能多次触发，用该标志位保证只启动一次；页面关闭后不自动重启。
    @State private var launchStarted: Bool = false
    /// 页面已关闭/已点退出：轮询与后续启动立即放弃，避免退出后又拉起 JLI。
    @State private var launchCancelled: Bool = false
    /// 启动阶段（决定进度指示与文案颜色）。
    @State private var launchPhase: LaunchPhase = .idle
    /// 启动结果/失败文案（失败必显示 `error.reason`）。
    @State private var launchStatusText: String = ""

    // v0.3.8 R4 P1：承载 CAMetalLayer 的子视图实际像素尺寸（由 GameSurfaceHostingView 回传）。
    /// 手势点→像素换算、`pushSize` 与 `LaunchService` 的 surface/screensize 全部以它为唯一尺寸来源。
    @State private var surfacePixelWidth: Int = 0
    @State private var surfacePixelHeight: Int = 0

    private let joystickRadius: CGFloat = 48
    /// 等待 CAMetalLayer 注册的最长轮询次数（每次 0.1 秒，合计约 1.5 秒）。
    private let surfacePollAttempts: Int = 15
    private let surfacePollInterval: TimeInterval = 0.1

    /// 启动阶段。
    private enum LaunchPhase: Equatable {
        case idle
        case waitingSurface
        case launching
        case succeeded
        case failed
    }

    var body: some View {
        VStack(spacing: 8) {
            headerBar
            banner
            launchStatusBanner
            surfaceStack
            touchControls
            Text("R3 输入链代码就绪（手势 / 摇杆 / 快捷键 → fclce_amethyst_input_* → CallbackBridge_nativeSend* → GLFW_invoke_*）；未真机验证，本版仍不能进游戏。")
                .font(.footnote)
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("已知限制：退出按钮仅关闭游戏页并协作式请求停止，常驻 JVM 生命周期由 Java 侧退出决定（未真机验证，本版仍不能进游戏）。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(8)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .onAppear { performAppear() }
        .onDisappear {
            launchCancelled = true
            inputController.detach()
        }
    }

    // MARK: - 子视图

    /// 全屏页顶部标题条（全屏展示时没有导航栏，给出页面标题与关闭入口）。
    private var headerBar: some View {
        HStack {
            Text("R3 游戏表面（未真机验证，本版仍不能进游戏）")
                .font(.subheadline.weight(.semibold))
            Spacer()
            Button {
                exitGameSurface()
            } label: {
                Label("退出", systemImage: "xmark.circle")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
        }
    }

    private var banner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Amethyst 原生桥状态")
                    .font(.caption.weight(.medium))
                Text(bridgeStatus)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 启动阶段与结果文案（失败必须可见，显示 `error.reason`）。
    @ViewBuilder
    private var launchStatusBanner: some View {
        if !launchStatusText.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                if isLaunching {
                    ProgressView()
                }
                Text(launchStatusText)
                    .font(.footnote)
                    .foregroundStyle(launchStatusColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    /// v0.3.8 R4 P1（表面尺寸一致性）：手势坐标是「子视图局部坐标（点）」，
    /// 而 `pushCursor` / `EGL surface` / GLFW window 用「子视图像素」。
    /// 倍率取「原生桥注册的子视图像素宽 / 子视图点宽」，与 `pushSize` 同一尺寸来源；
    /// 未拿到尺寸时回退屏幕 scale（子视图 contentScaleFactor 与之一致）。
    private func gesturePixelScale(pointWidth: CGFloat) -> Float {
        if surfacePixelWidth > 0, pointWidth > 0.5 {
            let scale = CGFloat(surfacePixelWidth) / pointWidth
            if scale > 0 {
                return Float(scale)
            }
        }
        let fallback = UIScreen.main.scale
        return Float(fallback > 0 ? fallback : 1)
    }

    private var isLaunching: Bool {
        switch launchPhase {
        case .waitingSurface, .launching:
            return true
        case .idle, .succeeded, .failed:
            return false
        }
    }

    private var launchStatusColor: Color {
        switch launchPhase {
        case .failed:
            return .orange
        case .succeeded:
            return .primary
        case .idle, .waitingSurface, .launching:
            return .secondary
        }
    }

    private var surfaceStack: some View {
        GeometryReader { geometry in
            GameSurfaceHostingView(
                rendererName: rendererName,
                renderMode: .nativeBridgeGame,
                telemetry: telemetry,
                onSurfacePixelSizeChange: { width, height in
                    // 主线程异步回调（Coordinator 内已 dispatch 到 main），仅尺寸变化时触发。
                    surfacePixelWidth = width
                    surfacePixelHeight = height
                }
            )
            .frame(width: geometry.size.width, height: geometry.size.height)
            .cornerRadius(10)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        // 手势坐标是该子视图的局部坐标（点）→ 乘同一换算倍率得到表面像素。
                        let scale = gesturePixelScale(pointWidth: geometry.size.width)
                        inputController.handle(.pointerMove(
                            x: Float(value.location.x) * scale,
                            y: Float(value.location.y) * scale
                        ))
                    }
                    .onEnded { value in
                        let scale = gesturePixelScale(pointWidth: geometry.size.width)
                        // 位移极小的手势视为轻点（破坏/放置），与拖动视角共用同一坐标。
                        if abs(value.translation.width) < 5 && abs(value.translation.height) < 5 {
                            inputController.handle(.pointerDown(
                                x: Float(value.location.x) * scale,
                                y: Float(value.location.y) * scale
                            ))
                        }
                        inputController.handle(.pointerUp(
                            x: Float(value.location.x) * scale,
                            y: Float(value.location.y) * scale
                        ))
                    }
            )
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.35)
                    .onEnded { _ in
                        _ = inputController.sendMouseButton(button: 1, isDown: true)
                        _ = inputController.sendMouseButton(button: 1, isDown: false)
                    }
            )
            .overlay(alignment: .topLeading) {
                if showControlsHint {
                    Text("拖动视角 · 轻点破坏 · 长按放置（未真机验证，本版仍不能进游戏）")
                        .font(.caption2)
                        .padding(6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                        .onTapGesture { showControlsHint = false }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    private var touchControls: some View {
        HStack(alignment: .center, spacing: 12) {
            joystick
            Spacer(minLength: 8)
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    keyButton("背包 E", symbol: "e")
                    keyButton("跳跃", symbol: "space")
                    keyButton("潜行", symbol: "shiftLeft")
                }
                HStack(spacing: 6) {
                    keyButton("暂停 Esc", symbol: "escape")
                    keyButton("丢弃 Q", symbol: "q")
                    keyButton("视角 F", symbol: "f")
                }
            }
        }
    }

    private var joystick: some View {
        ZStack {
            Circle()
                .fill(Color.secondary.opacity(0.18))
                .frame(width: joystickRadius * 2, height: joystickRadius * 2)
            Circle()
                .fill(Color.accentColor.opacity(0.75))
                .frame(width: 34, height: 34)
                .offset(joystickOffset)
        }
        .gesture(
            DragGesture()
                .onChanged { value in
                    let clamped = clampedOffset(value.translation)
                    joystickOffset = clamped
                    inputController.setMovementVector(
                        x: Float(clamped.width / joystickRadius),
                        y: Float(clamped.height / joystickRadius)
                    )
                }
                .onEnded { _ in
                    joystickOffset = .zero
                    inputController.setMovementVector(x: 0, y: 0)
                }
        )
    }

    private func keyButton(_ title: String, symbol: String) -> some View {
        Button {
            _ = inputController.sendKey(symbol: symbol, isDown: true)
            _ = inputController.sendKey(symbol: symbol, isDown: false)
        } label: {
            Text(title)
                .font(.caption2.weight(.medium))
                .frame(minWidth: 58, minHeight: 30)
        }
        .buttonStyle(.bordered)
    }

    // MARK: - 生命周期与几何

    private func performAppear() {
        let status = NativeSurfaceRegistry.shared.loadStatus
        bridgeStatus = status.displayText
        onSurfaceStatus?(status.displayText)
        inputController.attach()
        // v0.3.8 R4 P1（表面尺寸一致性）：`pushSize` 必须与承载 CAMetalLayer 的子视图像素尺寸一致
        // （`GameSurfaceHostingView` 已按子视图 bounds × scale 注册/推送）；这里不再用整屏像素覆盖，
        // 拿不到注册尺寸时交给承载视图的布局回调同步。
        if let size = NativeSurfaceRegistry.shared.registeredSurfaceSize {
            _ = NativeSurfaceRegistry.shared.pushSize(width: size.width, height: size.height)
        } else if surfacePixelWidth > 0, surfacePixelHeight > 0 {
            _ = NativeSurfaceRegistry.shared.pushSize(width: surfacePixelWidth, height: surfacePixelHeight)
        }
        beginLaunchIfNeeded()
    }

    /// 点击退出：保持既有行为（协作式 stop + 结束常驻 JLI + 关闭全屏页），并阻止后续自动重启。
    private func exitGameSurface() {
        launchCancelled = true
        launchStarted = true
        Task { await RuntimeBridge.shared.stop() }
        JliGameLauncher.shared.terminate()
        onExit?()
    }

    /// 进入页面后只启动一次：等表面就绪再调 `LaunchService.launch`。
    private func beginLaunchIfNeeded() {
        guard !launchStarted, let context = launchContext else { return }
        launchStarted = true
        launchCancelled = false
        // 先触发 dylib 加载（重复调用安全），便于超时时能如实区分「未加载/加载失败」。
        _ = NativeSurfaceRegistry.shared.load()
        launchPhase = .waitingSurface
        launchStatusText = "正在启动…（等待游戏表面 CAMetalLayer 注册，最多约 1.5 秒）"
        pollSurfaceAndLaunch(context: context, attemptsLeft: surfacePollAttempts)
    }

    /// 主线程短轮询 `NativeSurfaceRegistry.shared.hasCurrentSurface`（上限约 1.5 秒）。
    /// 说明：`hasCurrentSurface` 内部会 `load()`，因此不依赖外部先调 `load()`；
    /// 表面本身由 `GameSurfaceHostingView.makeUIView` 调 `register(layer:width:height:)` 注册。
    private func pollSurfaceAndLaunch(context: GameLaunchContext, attemptsLeft: Int) {
        guard !launchCancelled else { return }
        if NativeSurfaceRegistry.shared.hasCurrentSurface {
            performLaunch(context: context)
            return
        }
        guard attemptsLeft > 0 else {
            launchPhase = .failed
            launchStatusText = "启动失败：等待游戏表面（CAMetalLayer）注册超时（约 1.5 秒；原生桥状态：\(NativeSurfaceRegistry.shared.loadStatus.displayText)），未调用 LaunchService.launch；未真机验证，本版仍不能进游戏"
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + surfacePollInterval) {
            self.pollSurfaceAndLaunch(context: context, attemptsLeft: attemptsLeft - 1)
        }
    }

    /// 表面就绪后执行启动：先做 `.minecraft/versions/<版本>/` 排障前置检查，再调 `LaunchService.launch`。
    private func performLaunch(context: GameLaunchContext) {
        guard !launchCancelled else { return }
        let layout = MinecraftDirectoryLayout.defaultLayout
        guard let profile = context.profiles.list().first(where: { $0.identifier == context.profileId }) else {
            launchPhase = .failed
            launchStatusText = "启动失败：找不到所选实例（id=\(context.profileId)），请回到「启动」页重新选择实例；未真机验证，本版仍不能进游戏"
            return
        }
        let versionDirectory = layout.versionDirectory(profile.minecraftVersion)
        guard FileManager.default.fileExists(atPath: versionDirectory.path) else {
            launchPhase = .failed
            launchStatusText = "启动失败：未找到 .minecraft/versions/\(profile.minecraftVersion)/，请先通过启动页导入 .minecraft（zip），并在「版本」页确认实例版本号与之一致（当前实例版本：\(profile.minecraftVersion)）；未真机验证，本版仍不能进游戏"
            return
        }
        let versionJSON = layout.versionJsonURL(profile.minecraftVersion)
        guard FileManager.default.fileExists(atPath: versionJSON.path) else {
            launchPhase = .failed
            launchStatusText = "启动失败：未找到版本描述 .minecraft/versions/\(profile.minecraftVersion)/\(versionJSON.lastPathComponent)，请重新导入 .minecraft（zip）或在「版本」页修正实例；未真机验证，本版仍不能进游戏"
            return
        }
        // P1-3（v0.3.8 R4）：缺版本 jar / libraries / assets 时直接 fail-fast，不进 startGame。
        let versionJar = layout.versionJarURL(profile.minecraftVersion)
        guard FileManager.default.fileExists(atPath: versionJar.path) else {
            launchPhase = .failed
            launchStatusText = "启动失败：未找到版本客户端 .minecraft/versions/\(profile.minecraftVersion)/\(versionJar.lastPathComponent)，请在「版本」页重新安装该版本，或重新导入包含该 jar 的 .minecraft（zip）；未真机验证，本版仍不能进游戏"
            return
        }
        guard FileManager.default.fileExists(atPath: layout.librariesDirectory.path) else {
            launchPhase = .failed
            launchStatusText = "启动失败：未找到 .minecraft/libraries/ 目录（依赖库缺失）；请重新导入含 libraries/ 的 .minecraft（zip）后再启动；未真机验证，本版仍不能进游戏"
            return
        }
        let assetsIndexes = layout.assetsDirectory.appendingPathComponent("indexes", isDirectory: true)
        let hasAssetsDirectory = FileManager.default.fileExists(atPath: layout.assetsDirectory.path)
        let hasAssetsIndexes = FileManager.default.fileExists(atPath: assetsIndexes.path)
        guard hasAssetsDirectory || hasAssetsIndexes else {
            launchPhase = .failed
            launchStatusText = "启动失败：未找到 .minecraft/assets/（或 assets/indexes/）资源目录；请重新导入含 assets/ 的 .minecraft（zip）后再启动；未真机验证，本版仍不能进游戏"
            return
        }
        launchPhase = .launching
        launchStatusText = "正在启动…（LaunchService.launch → RuntimeBridge.startGame → JLI_Launch）"
        Task {
            let result = await LaunchService.shared.launch(
                profileId: context.profileId,
                profiles: context.profiles,
                options: context.options,
                accountStore: context.accountStore,
                onExit: { exitResult in
                    // P1-3：常驻 JVM 退出如实回 UI（不再永远停在「正在启动」）。
                    DispatchQueue.main.async {
                        guard !self.launchCancelled else { return }
                        switch exitResult {
                        case .success(let code):
                            self.launchPhase = .succeeded
                            self.launchStatusText = "JVM 已退出（code=\(code)）；未真机验证，本版仍不能进游戏"
                        case .failure(let error):
                            self.launchPhase = .failed
                            self.launchStatusText = "JVM 启动失败或异常退出：\(error.reason)"
                        }
                    }
                }
            )
            let outcomeText: String
            let succeeded: Bool
            switch result {
            case .success(.nativeBridgeLaunchRequested(let text)):
                outcomeText = "启动链路结果：\(text)"
                succeeded = true
            case .success(.jitGuidanceRequired(let guidance)):
                outcomeText = "需要 JIT：\(guidance)；未真机验证，本版仍不能进游戏"
                succeeded = false
            case .success(.runtimeNotIntegrated):
                outcomeText = "仅启动器模式：命令已拼装，未执行游戏（运行时未集成）；未真机验证，本版仍不能进游戏"
                succeeded = false
            case .failure(let error):
                outcomeText = "启动失败：\(error.reason)"
                succeeded = false
            }
            await MainActor.run {
                self.launchPhase = succeeded ? .succeeded : .failed
                self.launchStatusText = outcomeText
                if succeeded {
                    try? context.profiles.markLaunched(identifier: context.profileId)
                }
            }
        }
    }

    private func clampedOffset(_ translation: CGSize) -> CGSize {
        let distanceSquared = translation.width * translation.width + translation.height * translation.height
        let radiusSquared = joystickRadius * joystickRadius
        guard distanceSquared > radiusSquared, distanceSquared > 0 else { return translation }
        let scale = joystickRadius / sqrt(distanceSquared)
        return CGSize(width: translation.width * scale, height: translation.height * scale)
    }
}
