import Foundation

/// v0.3.7 R3 / T05：SwiftUI 手势 / 键盘 / 触控板 / 手柄事件 → `NativeSurfaceRegistry` C 入口
/// → `CallbackBridge_nativeSend*` → `GLFW_invoke_*` → Minecraft 输入队列。
///
/// 契约（与 `Tools/native-bridge/include/fclce_native_entry.h`、`include/amethyst/utils.h` 严格对齐）：
/// - GLFW 键动作：`GLFW_RELEASE=0`、`GLFW_PRESS=1`、`GLFW_REPEAT=2`；
/// - GLFW 修饰键：`SHIFT=0x0001`、`CONTROL=0x0002`、`ALT=0x0004`、`SUPER=0x0008`；
/// - Amethyst 光标动作：`ACTION_DOWN=0`、`ACTION_UP=1`、`ACTION_MOVE=2`、`ACTION_MOVE_MOTION=3`；
/// - 鼠标左键 `GLFW_MOUSE_BUTTON_LEFT=0`、右键 `=1`。
///
/// 本控制器只在游戏页可见时 attach；`InputBridge` 的既有 `injectionEnabled=false` 契约方法保持不变。
/// 诚实边界：代码链路已实现、**未真机验证、本版仍不能进游戏**。
final class GameSurfaceInputController {
    /// 事件流目标（可被单测替换）。
    private let registry: NativeSurfaceRegistry
    private let inputBridge: InputBridge
    private let keycodeMap: KeycodeMap
    private let lock = NSLock()
    private var listenerID: ListenerID? = nil
    private var modifierMask: Int = 0
    private var attached: Bool = false

    init(
        registry: NativeSurfaceRegistry = .shared,
        inputBridge: InputBridge = .shared,
        keycodeMap: KeycodeMap = .shared
    ) {
        self.registry = registry
        self.inputBridge = inputBridge
        self.keycodeMap = keycodeMap
    }

    /// 当前是否已挂接到 InputBridge 事件管线。
    var isAttached: Bool {
        lock.lock()
        defer { lock.unlock() }
        return attached
    }

    /// 挂接到游戏输入汇（由 `InputBridge.attachGameInputSink` 注册，主线程回调）。
    @discardableResult
    func attach() -> ListenerID? {
        lock.lock()
        if let existing = listenerID {
            lock.unlock()
            return existing
        }
        let id = inputBridge.attachGameInputSink(controller: self)
        listenerID = id
        attached = true
        lock.unlock()
        Logging.structured("R3 游戏输入汇已挂接", fields: [
            "listenerId": "\(id.rawValue)",
            "state": "未真机验证，本版仍不能进游戏"
        ])
        return id
    }

    /// 注销游戏输入汇；重复调用安全。
    func detach() {
        lock.lock()
        let id = listenerID
        listenerID = nil
        attached = false
        modifierMask = 0
        lock.unlock()
        if let id = id {
            inputBridge.removeListener(id)
        }
    }

    /// 处理 InputBridge 事件；非主线程调用自动切回主线程，满足 SwiftUI/C 回调主线程契约。
    func handle(_ event: InputEvent) {
        if Thread.isMainThread {
            apply(event)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.apply(event)
            }
        }
    }

    /// 硬件键盘 / 虚拟按键的直接入口（按下与抬起成对调用）。
    /// - Parameters:
    ///   - symbol: KeycodeMap 中的归一化键符（如 "e" / "escape" / "shiftLeft"）。
    ///   - isDown: true 为 GLFW_PRESS，false 为 GLFW_RELEASE。
    @discardableResult
    func sendKey(symbol: String, isDown: Bool) -> Bool {
        guard let code = keycodeMap.glfwCode(for: symbol) else { return false }
        let mask = keycodeMap.glfwModifierMask(for: symbol)
        lock.lock()
        if isDown {
            modifierMask |= mask
        } else {
            modifierMask &= ~mask
        }
        let mods = modifierMask
        lock.unlock()
        return registry.pushKey(
            key: code,
            scancode: 0,
            action: isDown ? 1 : 0,
            mods: mods
        )
    }

    /// 直接派发 GLFW 鼠标按键（0=左键破坏、1=右键放置、2=中键）。
    @discardableResult
    func sendMouseButton(button: Int, isDown: Bool) -> Bool {
        return registry.pushMouse(button: button, action: isDown ? 1 : 0, mods: currentModifiers())
    }

    /// 虚拟摇杆方向键状态同步（按方向组合计算 W/A/S/D 按下与抬起）。
    func setMovementVector(x: Float, y: Float) {
        let directions: [(String, Float)] = [
            ("d", x), ("a", -x), ("w", -y), ("s", y)
        ]
        for (symbol, component) in directions {
            sendKey(symbol: symbol, isDown: component > 0.35)
        }
    }

    // MARK: - 主线程事件映射

    private func apply(_ event: InputEvent) {
        switch event {
        case .keyDown(let symbol):
            _ = sendKey(symbol: symbol, isDown: true)
        case .keyUp(let symbol):
            _ = sendKey(symbol: symbol, isDown: false)
        case .pointerDown(let x, let y):
            _ = registry.pushCursor(action: 0, x: Double(x), y: Double(y))
            _ = registry.pushMouse(button: 0, action: 1, mods: currentModifiers())
        case .pointerMove(let x, let y):
            _ = registry.pushCursor(action: 2, x: Double(x), y: Double(y))
        case .pointerUp(let x, let y):
            _ = registry.pushCursor(action: 1, x: Double(x), y: Double(y))
            _ = registry.pushMouse(button: 0, action: 0, mods: currentModifiers())
        case .gamepadButton(let index, let pressed):
            applyGamepadButton(index: index, pressed: pressed)
        case .gamepadAxis(let index, let x, let y):
            applyGamepadAxis(index: index, x: x, y: y)
        case .gyroscope(let x, let y, let z):
            // 陀螺仪微小倾斜映射为相对光标位移（ACTION_MOVE_MOTION=3）。
            _ = z
            _ = registry.pushCursor(action: 3, x: Double(x) * 12.0, y: Double(y) * 12.0)
        }
    }

    private func applyGamepadButton(index: Int, pressed: Bool) {
        let symbol: String
        switch index {
        case 0: symbol = "space"      // A → 跳跃
        case 1: symbol = "e"          // B → 背包
        case 2: symbol = "escape"     // X → 暂停
        case 3: symbol = "shiftLeft"  // Y → 潜行
        case 4: symbol = "q"          // LB → 丢弃
        case 5: symbol = "f"          // RB → 切换视角
        default: return
        }
        _ = sendKey(symbol: symbol, isDown: pressed)
    }

    private func applyGamepadAxis(index: Int, x: Float, y: Float) {
        switch index {
        case 0:
            // 左摇杆 → 移动键组合。
            let horizontal = x
            let vertical = y
            setMovementVector(x: horizontal, y: vertical)
        case 1:
            // 右摇杆 → 视角（相对光标位移，ACTION_MOVE_MOTION=3）。
            _ = registry.pushCursor(action: 3, x: Double(x) * 18.0, y: Double(y) * 18.0)
        default:
            // 扳机轴 → 滚动（左键/右键语义由上层手势直接派发）。
            _ = registry.pushScroll(x: Double(x) * 0.5, y: Double(y) * 0.5)
        }
    }

    private func currentModifiers() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return modifierMask
    }
}
