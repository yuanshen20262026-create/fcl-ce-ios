import SwiftUI
import UIKit

/// v0.3.7 R3 / T05：SwiftUI 游戏页（承载 GameSurfaceHostingView(.nativeBridgeGame) +
/// 触控输入层 + 虚拟摇杆 + 快捷键 + 退出按钮）。
///
/// 输入链：`GameSurfaceInputController` → `InputBridge.attachGameInputSink` →
/// `NativeSurfaceRegistry.fclce_amethyst_input_*` → `CallbackBridge_nativeSend*` →
/// `GLFW_invoke_*` → Minecraft 输入队列。
/// **未真机验证、本版仍不能进游戏**：只有用户按 `docs/NATIVE_BRIDGE_PORT_PLAN.md` §6.3
/// 清单在侧载 + JIT 真机跑通后，才允许升级能力位与文案。
struct GameSurfaceView: View {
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

    private let joystickRadius: CGFloat = 48

    var body: some View {
        VStack(spacing: 8) {
            banner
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
        .onDisappear { inputController.detach() }
    }

    // MARK: - 子视图

    private var banner: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("R3 游戏表面（未真机验证，本版仍不能进游戏）")
                    .font(.subheadline.weight(.semibold))
                Text(bridgeStatus)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                Task { await RuntimeBridge.shared.stop() }
                JliGameLauncher.shared.terminate()
                onExit?()
            } label: {
                Label("退出", systemImage: "xmark.circle")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
        }
    }

    private var surfaceStack: some View {
        GeometryReader { geometry in
            GameSurfaceHostingView(
                rendererName: rendererName,
                renderMode: .nativeBridgeGame,
                telemetry: telemetry
            )
            .frame(width: geometry.size.width, height: geometry.size.height)
            .cornerRadius(10)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        // Amethyst CallbackBridge_nativeSendCursorPos 使用物理/逻辑像素坐标与相对增量。
                        inputController.handle(.pointerMove(
                            x: Float(value.location.x),
                            y: Float(value.location.y)
                        ))
                    }
                    .onEnded { value in
                        // 位移极小的手势视为轻点（破坏/放置），与拖动视角共用同一坐标。
                        if abs(value.translation.width) < 5 && abs(value.translation.height) < 5 {
                            inputController.handle(.pointerDown(
                                x: Float(value.location.x),
                                y: Float(value.location.y)
                            ))
                        }
                        inputController.handle(.pointerUp(
                            x: Float(value.location.x),
                            y: Float(value.location.y)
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
        let screen = UIScreen.main.bounds.size
        let scale = UIScreen.main.scale
        let rawW = max(2, Int(round(screen.width * scale)))
        let rawH = max(2, Int(round(screen.height * scale)))
        _ = NativeSurfaceRegistry.shared.pushSize(
            width: rawW - (rawW % 2),
            height: rawH - (rawH % 2)
        )
    }

    private func clampedOffset(_ translation: CGSize) -> CGSize {
        let distanceSquared = translation.width * translation.width + translation.height * translation.height
        let radiusSquared = joystickRadius * joystickRadius
        guard distanceSquared > radiusSquared, distanceSquared > 0 else { return translation }
        let scale = joystickRadius / sqrt(distanceSquared)
        return CGSize(width: translation.width * scale, height: translation.height * scale)
    }
}
