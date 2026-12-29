import Foundation
import Combine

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

/// 事件监听器标识（由 `InputBridge.addListener` 分配，用于注销）。
struct ListenerID: Hashable {
    let rawValue: UInt64
}

/// 输入事件管线快照（值语义，供能力探测与自检 UI 展示）。
struct InputBridgeSnapshot {
    var listenerCount: UInt64 = 0
    var dispatchedCount: UInt64 = 0
    var lastEvent: String? = nil
    var lastDispatchAt: Date? = nil

    /// 人类可读的管线摘要（明确未注入游戏）。
    func summary() -> String {
        let last = lastEvent ?? "无"
        return "监听器=\(listenerCount) 已分发=\(dispatchedCount) 最近事件=\(last)（未注入游戏）"
    }
}

/// 输入事件分发管线（M2：真实分发给消费者，仍不向游戏进程注入）。
/// 以单个 `PassthroughSubject` 同时支撑「闭包监听」与「Combine 订阅」两种消费方式；
/// `send()` 在主线程串行分发，保证闭包回调与 SwiftUI 状态更新满足主线程契约。
final class InputBridge {
    static let shared = InputBridge()
    private init() {}

    /// 单一分发源。
    private let subject = PassthroughSubject<InputEvent, Never>()
    /// 保护监听表与统计字段。
    private let lock = NSLock()
    private var listeners: [UInt64: AnyCancellable] = [:]
    private var nextRawID: UInt64 = 1
    private var dispatchedCount: UInt64 = 0
    private var lastEvent: String? = nil
    private var lastDispatchAt: Date? = nil

    /// 供 Combine 消费者订阅（不经过闭包监听表）。
    var eventPublisher: AnyPublisher<InputEvent, Never> {
        return subject.eraseToAnyPublisher()
    }

    /// 注册闭包监听器，返回可用于注销的 ListenerID。
    @discardableResult
    func addListener(_ listener: @escaping (InputEvent) -> Void) -> ListenerID {
        let cancellable = subject.sink(receiveValue: listener)
        lock.lock()
        let raw = nextRawID
        nextRawID += 1
        listeners[raw] = cancellable
        let count = listeners.count
        lock.unlock()
        Logging.structured("输入监听器已注册", fields: ["id": "\(raw)", "listenerCount": "\(count)"])
        return ListenerID(rawValue: raw)
    }

    /// 注销指定监听器；重复注销安全。
    func removeListener(_ id: ListenerID) {
        lock.lock()
        let removed = listeners.removeValue(forKey: id.rawValue)
        let count = listeners.count
        lock.unlock()
        removed?.cancel()
        Logging.structured("输入监听器已注销", fields: ["id": "\(id.rawValue)", "listenerCount": "\(count)"])
    }

    /// 注销全部监听器。
    func removeAllListeners() {
        if Thread.isMainThread {
            removeAllOnMain()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.removeAllOnMain()
            }
        }
    }

    /// 分发事件给全部监听者；非主线程调用自动切回主线程串行执行。
    /// 注意：M2 仅做事件分发与统计，绝不注入游戏。
    func send(_ event: InputEvent) {
        if Thread.isMainThread {
            dispatchOnMain(event)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.dispatchOnMain(event)
            }
        }
    }

    /// 把逻辑键符转换为 GLFW 键码（仅映射，不注入）。
    func glfwCode(for symbol: String) -> Int? {
        return KeycodeMap.shared.glfwCode(for: symbol)
    }

    /// R3/T05：把游戏输入控制器挂接到事件分发管线（仅游戏态显式调用）。
    /// 既有 `forwardingContract()` / `map(_:)` 的 `injectionEnabled=false` 契约保持不变；
    /// 返回 `ListenerID` 供 `removeListener` 注销，闭包弱引用控制器避免循环持有。
    /// 未真机验证，本版仍不能进游戏。
    @discardableResult
    func attachGameInputSink(controller: GameSurfaceInputController) -> ListenerID {
        return addListener { [weak controller] event in
            controller?.handle(event)
        }
    }

    /// M4 输入转发契约（纯映射，未注入游戏）：`injectionEnabled` 恒 false。
    func forwardingContract() -> DisplayInputForwardingContract {
        return DisplayInputForwardingContract(
            requiredNativeInputSymbols: [
                "fcl_input_inject_key",
                "fcl_input_inject_pointer",
                "fcl_input_inject_gamepad",
                "fcl_input_inject_gyroscope"
            ],
            injectionEnabled: false,
            injectionStatus: "仅契约映射，未注入游戏"
        )
    }

    /// 契约映射便捷入口：`InputEvent` → `DisplayInputCommand?`，不调用任何 native 注入接口。
    func map(_ event: InputEvent) -> DisplayInputCommand? {
        return forwardingContract().map(event)
    }

    /// 当前事件管线统计快照。
    func snapshot() -> InputBridgeSnapshot {
        lock.lock()
        defer { lock.unlock() }
        return InputBridgeSnapshot(
            listenerCount: UInt64(listeners.count),
            dispatchedCount: dispatchedCount,
            lastEvent: lastEvent,
            lastDispatchAt: lastDispatchAt
        )
    }

    // MARK: - 主线程内部实现

    private func dispatchOnMain(_ event: InputEvent) {
        let description = Self.describe(event)
        lock.lock()
        dispatchedCount += 1
        let total = dispatchedCount
        let count = listeners.count
        lastEvent = description
        lastDispatchAt = Date()
        lock.unlock()
        Logging.note("输入事件分发（未注入游戏）：\(description) 监听器=\(count) 累计=\(total)")
        subject.send(event)
    }

    private func removeAllOnMain() {
        lock.lock()
        let removed = listeners
        listeners.removeAll()
        lock.unlock()
        removed.values.forEach { $0.cancel() }
        Logging.note("已注销全部输入监听器")
    }

    /// 事件的可读描述（用于统计与日志）。
    private static func describe(_ event: InputEvent) -> String {
        switch event {
        case .keyDown(let symbol):
            return "keyDown(\(symbol))"
        case .keyUp(let symbol):
            return "keyUp(\(symbol))"
        case .pointerDown(let x, let y):
            return String(format: "pointerDown(%.2f,%.2f)", x, y)
        case .pointerMove(let x, let y):
            return String(format: "pointerMove(%.2f,%.2f)", x, y)
        case .pointerUp(let x, let y):
            return String(format: "pointerUp(%.2f,%.2f)", x, y)
        case .gamepadButton(let index, let pressed):
            return "gamepadButton(\(index),pressed=\(pressed))"
        case .gamepadAxis(let index, let x, let y):
            return String(format: "gamepadAxis(%d,%.2f,%.2f)", index, x, y)
        case .gyroscope(let x, let y, let z):
            return String(format: "gyroscope(%.2f,%.2f,%.2f)", x, y, z)
        }
    }
}
