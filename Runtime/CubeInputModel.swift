import Foundation

/// 输入驱动的立方体旋转状态（仅用于 M4 几何自检，不注入游戏）。
struct CubeRotationState: Equatable {
    /// 绕 Y 轴旋转角（弧度）。
    var yaw: Float = 0
    /// 绕 X 轴旋转角（弧度）。
    var pitch: Float = 0
    /// true = 自动双轴缓慢自转（M4 既有行为）；false = 由输入驱动。
    var isAutomatic: Bool = true

    /// 自动双轴自转（保持 M4 现状）。
    static let automatic = CubeRotationState(yaw: 0, pitch: 0, isAutomatic: true)
    /// 手工输入起点（零角度、非自动）。
    static let identity = CubeRotationState(yaw: 0, pitch: 0, isAutomatic: false)
}

/// 输入事件 → 立方体旋转角 的纯函数状态机（无 I/O、无 UI 依赖，可单测）。
/// `handle(_:)` 返回是否消费该事件；任何有效输入都会把 `isAutomatic` 置为 false。
struct CubeInputState: Equatable {
    /// 当前旋转状态。
    var rotation: CubeRotationState = .automatic
    /// 指针拖拽锚点（归一化坐标 0...1）；无拖拽时为 nil。
    var lastPointerX: Float? = nil
    var lastPointerY: Float? = nil

    private static let yawStep: Float = 0.18
    private static let pitchStep: Float = 0.14
    private static let dragSensitivity: Float = 2.2
    private static let maxPitch: Float = 1.2
    private static let gamepadThreshold: Float = 0.15

    /// 处理单个输入事件；返回是否消费该事件（未识别事件返回 false 且不改变状态）。
    @discardableResult
    mutating func handle(_ event: InputEvent) -> Bool {
        switch event {
        case .keyDown(let symbol):
            switch symbol.lowercased() {
            case "arrowleft":
                applyManual(yaw: -Self.yawStep, pitch: 0)
                return true
            case "arrowright":
                applyManual(yaw: Self.yawStep, pitch: 0)
                return true
            case "arrowup":
                applyManual(yaw: 0, pitch: Self.pitchStep)
                return true
            case "arrowdown":
                applyManual(yaw: 0, pitch: -Self.pitchStep)
                return true
            default:
                return false
            }
        case .keyUp:
            return false
        case .pointerDown(let x, let y):
            rotation.isAutomatic = false
            lastPointerX = x
            lastPointerY = y
            return true
        case .pointerMove(let x, let y):
            let previousX = lastPointerX ?? x
            let previousY = lastPointerY ?? y
            let deltaX = x - previousX
            let deltaY = y - previousY
            lastPointerX = x
            lastPointerY = y
            applyManual(
                yaw: deltaX * Self.dragSensitivity,
                pitch: deltaY * Self.dragSensitivity
            )
            return true
        case .pointerUp:
            lastPointerX = nil
            lastPointerY = nil
            return true
        case .gamepadButton:
            return false
        case .gamepadAxis(let index, let x, let y):
            guard index == 0 else { return false }
            let clampedX = abs(x) < Self.gamepadThreshold ? 0 : x
            let clampedY = abs(y) < Self.gamepadThreshold ? 0 : y
            guard clampedX != 0 || clampedY != 0 else { return false }
            applyManual(
                yaw: clampedX * Self.yawStep,
                pitch: clampedY * Self.pitchStep
            )
            return true
        case .gyroscope:
            // 本轮保守不消费陀螺仪事件。
            return false
        }
    }

    /// 回到自动双轴自转（清空拖拽锚点）。
    mutating func resetToAutomatic() {
        rotation = .automatic
        lastPointerX = nil
        lastPointerY = nil
    }

    // MARK: - 私有实现

    private mutating func applyManual(yaw: Float, pitch: Float) {
        rotation.isAutomatic = false
        rotation.yaw += yaw
        rotation.pitch = max(-Self.maxPitch, min(Self.maxPitch, rotation.pitch + pitch))
    }
}
