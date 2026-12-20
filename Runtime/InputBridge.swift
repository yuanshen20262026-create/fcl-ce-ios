import Foundation

/// 输入事件模型（原创设计）：归一化坐标 + 逻辑键符。
enum InputEvent {
    case keyDown(symbol: String)
    case keyUp(symbol: String)
    case pointerDown(x: Float, y: Float)
    case pointerMove(x: Float, y: Float)
    case pointerUp(x: Float, y: Float)
}

/// 输入桥接骨架：T03 将事件注入开源运行时。
final class InputBridge {
    static let shared = InputBridge()

    /// 占位：仅记录，不向游戏进程注入。
    func send(_ event: InputEvent) {
        Logging.note("输入事件（未注入）：\(event)")
    }
}
