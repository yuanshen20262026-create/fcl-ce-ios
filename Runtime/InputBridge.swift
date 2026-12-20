import Foundation

/// 输入事件模型（原创设计）：归一化坐标 + 逻辑键符 + 手柄 / 陀螺仪。
enum InputEvent {
    case keyDown(symbol: String)
    case keyUp(symbol: String)
    case pointerDown(x: Float, y: Float)
    case pointerMove(x: Float, y: Float)
    case pointerUp(x: Float, y: Float)
    case gamepadButton(index: Int, pressed: Bool)
    case gamepadAxis(index: Int, x: Float, y: Float)
    case gyroscope(x: Float, y: Float, z: Float)
}

/// 输入桥接骨架：真机 spike 将事件注入运行时。
final class InputBridge {
    static let shared = InputBridge()
    private init() {}

    /// 占位：仅记录，不向游戏进程注入。
    func send(_ event: InputEvent) {
        Logging.note("输入事件（未注入）：\(event)")
        // TODO(runtime spike): 用 KeycodeMap 转换后注入运行时输入接口。
    }

    /// 把逻辑键符转换为 GLFW 键码（仅映射，不注入）。
    func glfwCode(for symbol: String) -> Int? {
        return KeycodeMap.shared.glfwCode(for: symbol)
    }
}
