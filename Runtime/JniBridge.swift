import Foundation
import Darwin

/// 第一方 JNI 桥（`Runtime/bridge/libfclcebridge.dylib`）的加载状态（v0.3.6 R2.2）。
/// 严格区分「文件缺失」「已加载（含输入回环是否就绪）」「加载失败」，绝不把失败包装成成功。
enum JniBridgeLoadStatus: Equatable {
    /// 桥 dylib 不存在（未随包内置或路径不符）。
    case missing
    /// 已 dlopen 且 apiVersion == 1；`inputReady` 为 `fclce_bridge_input_ready()` 的返回值。
    /// **仅 JVM 存活期间**为真：本轮 JLI 自检的 Java 探针在 `main` 返回前会调用
    /// `NativeBridge.nativeShutdown()` 清空 C 侧状态，随后 OpenJDK launcher 立即 `DestroyJavaVM`，
    /// 因此 `JLI_Launch` 返回后这里恒为 false（不会误报「就绪」）。
    case loaded(apiVersion: Int32, inputReady: Bool)
    /// 加载或符号解析失败（已单行化的细节）。
    case failed(String)

    /// 面向 UI / 日志的诚实文案（恒含「未真机验证」「不能进游戏」）。
    var displayText: String {
        switch self {
        case .missing:
            return "JNI 桥未找到：Runtime/bridge/libfclcebridge.dylib 不存在（未真机验证，本版不能进游戏）"
        case .loaded(let apiVersion, let inputReady):
            return "JNI 桥已加载：apiVersion=\(apiVersion) · 输入回环就绪=\(inputReady ? "是" : "否")"
                + "；输入回环仅 JVM 存活期间有效，本轮 JLI 自检返回前 JVM 已销毁（DestroyJavaVM），"
                + "Swift 侧不可推送（C 接口保留供 R2.3 常驻 JVM）；仅库加载/符号解析，"
                + "未创建表面/GL 上下文、未注入游戏；未真机验证，本版不能进游戏"
        case .failed(let detail):
            return "JNI 桥加载失败：\(detail)（未真机验证，本版不能进游戏）"
        }
    }

    /// 是否已成功加载。
    var isLoaded: Bool {
        if case .loaded = self {
            return true
        }
        return false
    }

    /// 输入回环是否就绪（仅 loaded 且 inputReady=true 时为真，即 JVM 存活期间）。
    var isInputReady: Bool {
        if case .loaded(_, let ready) = self {
            return ready
        }
        return false
    }
}

/// 跨语言传输的输入事件（C 侧 `fclce_bridge_input_push(kind, code, x, y)` 的载荷）。
/// kind 编码固定：0=keyDown、1=keyUp、2=pointerDown、3=pointerMove、4=pointerUp、
/// 5=gamepadButton、6=gamepadAxis、7=gyroscope。
/// 本类型与下方 `JniInputEventCodec` 保留为 R2.3 常驻 JVM 的契约（本轮 Swift 侧不调用 C 推送接口）。
struct JniInputEvent: Equatable {
    let kind: Int32
    let code: Int32
    let x: Float
    let y: Float
}

/// 纯函数：把 Swift 侧 `InputEvent` 编码成 C 桥能接受的 `(kind, code, x, y)`。
/// 键符用 `KeycodeMap` 的 GLFW 键码；未知键符回退 -1（不猜测、不静默丢弃）。
enum JniInputEventCodec {
    static func encode(_ event: InputEvent) -> JniInputEvent {
        switch event {
        case .keyDown(symbol: let symbol):
            let code = KeycodeMap.shared.glfwCode(for: symbol) ?? -1
            return JniInputEvent(kind: 0, code: Int32(code), x: 0, y: 0)
        case .keyUp(symbol: let symbol):
            let code = KeycodeMap.shared.glfwCode(for: symbol) ?? -1
            return JniInputEvent(kind: 1, code: Int32(code), x: 0, y: 0)
        case .pointerDown(x: let x, y: let y):
            return JniInputEvent(kind: 2, code: 0, x: x, y: y)
        case .pointerMove(x: let x, y: let y):
            return JniInputEvent(kind: 3, code: 0, x: x, y: y)
        case .pointerUp(x: let x, y: let y):
            return JniInputEvent(kind: 4, code: 0, x: x, y: y)
        case .gamepadButton(index: let index, pressed: let pressed):
            return JniInputEvent(kind: 5, code: Int32(index), x: pressed ? 1 : 0, y: 0)
        case .gamepadAxis(index: let index, x: let x, y: let y):
            return JniInputEvent(kind: 6, code: Int32(index), x: x, y: y)
        case .gyroscope(x: let x, y: let y, z: let z):
            // 陀螺仪事件在 C 侧只带 2 个浮点：传 (x, z)，忽略 y（与 Java 侧描述一致）。
            _ = y
            return JniInputEvent(kind: 7, code: 0, x: x, y: z)
        }
    }
}

/// C 侧 `fclce_bridge_input_push` 返回码的 Swift 映射（**R2.3 常驻 JVM 的契约**，本轮不调用）。
enum JniInputPushOutcome: Equatable {
    /// C 桥返回 0：已调用 Java 侧 `InputSink.onEvent`（JVM 内回环，未注入游戏）。
    case pushed
    /// C 桥返回 -1：无 JavaVM（尚未加载或已 `nativeShutdown` / VM 已销毁）或 InputSink 尚未缓存。
    case notReady
    /// 其它返回码（-2 JNI 异常 / -3 类或方法缺失 / 符号缺失）——如实带出细节。
    case failed(String)

    /// 面向 UI / 日志的诚实文案（恒含「未真机验证」「不能进游戏」）。
    var displayText: String {
        switch self {
        case .pushed:
            return "已回环到 JVM 侧 InputSink（仅 JVM 内 native→Java，未注入游戏；未真机验证，本版不能进游戏）"
        case .notReady:
            return "JNI 桥未就绪（无 JavaVM 或 InputSink 尚未缓存），未推送（未真机验证，本版不能进游戏）"
        case .failed(let detail):
            return "推送失败：\(detail)（未真机验证，本版不能进游戏）"
        }
    }
}

/// 第一方 JNI 桥的 Swift 侧封装（v0.3.6 R2.2）。
///
/// 职责：dlopen `Runtime/bridge/libfclcebridge.dylib` → dlsym 解析 C 符号 →
/// 读取 `fclce_bridge_api_version()` 与 `fclce_bridge_input_ready()`（只读探测）。
/// 不提供 Swift 侧推送：`JLI_Launch` 是同步调用、返回前 JVM 已 `DestroyJavaVM`（Java 探针在
/// `main` 返回前调用 `NativeBridge.nativeShutdown()` 清空 C 侧状态），因此
/// `fclce_bridge_input_push` / `fclce_bridge_input_snapshot` 在这条链路里不可达——两个 C 接口与
/// `JniInputEventCodec` / `JniInputPushOutcome` 保留为 R2.3 常驻 JVM 的契约。
/// 诚实边界：只做库加载/符号解析，**不注入游戏、不创建表面/GL 上下文**；
/// 未真机验证，本版仍不能进游戏。`deinit` 不 dlclose（库句柄随进程驻留）。
final class JniBridge {
    static let shared = JniBridge()
    private init() {}

    /// 保护 `handle` 与 `cachedStatus`。
    private let lock = NSLock()
    /// dlopen 得到的句柄；`nil` 表示尚未探测或加载失败。
    private var handle: UnsafeMutableRawPointer? = nil
    /// 最近一次 probe 的结论。
    private var cachedStatus: JniBridgeLoadStatus = .missing

    deinit {
        // 不 dlclose：库句柄随进程驻留，避免卸载后残留函数指针。
    }

    /// 探测并缓存桥句柄：`<runtimeRoot>/bridge/libfclcebridge.dylib`。
    /// - 文件不存在（仅首次探测时检查）→ `.missing`；
    /// - dlopen 失败 / 缺符号 / apiVersion != 1 → `.failed(...)`；
    /// - apiVersion == 1 → `.loaded(apiVersion:inputReady:)`，`inputReady` 取自 `fclce_bridge_input_ready()`。
    /// 说明：文件存在性只在 `handle == nil`（首次）分支检查；已缓存句柄时直接复用，不因文件消失误报 missing。
    func probe(runtimeRoot: URL) -> JniBridgeLoadStatus {
        let path = runtimeRoot
            .appendingPathComponent("bridge", isDirectory: true)
            .appendingPathComponent("libfclcebridge.dylib").path

        lock.lock()
        defer { lock.unlock() }

        if handle == nil {
            guard FileManager.default.fileExists(atPath: path) else {
                cachedStatus = .missing
                return .missing
            }
            let opened = path.withCString { dlopen($0, RTLD_NOW | RTLD_LOCAL) }
            guard let openedHandle = opened else {
                let detail = JniBridge.singleLine(JniBridge.lastDlError() ?? "dlerror 未返回可读信息", limit: 120)
                let status = JniBridgeLoadStatus.failed(detail)
                cachedStatus = status
                return status
            }
            handle = openedHandle
        }
        guard let activeHandle = handle else {
            let status = JniBridgeLoadStatus.failed("dlopen 句柄为空")
            cachedStatus = status
            return status
        }

        // 先判 nil 再 unsafeBitCast（绝不把空指针当函数调用）。
        guard let versionSymbol = dlsym(activeHandle, "fclce_bridge_api_version") else {
            let status = JniBridgeLoadStatus.failed("缺少 C 符号 fclce_bridge_api_version")
            cachedStatus = status
            return status
        }
        guard let readySymbol = dlsym(activeHandle, "fclce_bridge_input_ready") else {
            let status = JniBridgeLoadStatus.failed("缺少 C 符号 fclce_bridge_input_ready")
            cachedStatus = status
            return status
        }

        typealias ApiVersionFunction = @convention(c) () -> Int32
        typealias InputReadyFunction = @convention(c) () -> Int32
        let apiVersionFunction = unsafeBitCast(versionSymbol, to: ApiVersionFunction.self)
        let inputReadyFunction = unsafeBitCast(readySymbol, to: InputReadyFunction.self)
        let apiVersion = apiVersionFunction()
        let inputReady = inputReadyFunction() != 0

        let status: JniBridgeLoadStatus
        if apiVersion == 1 {
            status = .loaded(apiVersion: apiVersion, inputReady: inputReady)
        } else {
            status = .failed("apiVersion=\(apiVersion) 不受支持（期望 1）")
        }
        cachedStatus = status
        return status
    }

    // MARK: - 私有工具

    /// 取最近的 dlerror 文本（无错误返回 nil）。
    private static func lastDlError() -> String? {
        guard let pointer = dlerror() else { return nil }
        let message = String(cString: pointer)
        return message.isEmpty ? nil : message
    }

    /// 单行 ASCII 截断（与 `GraphicsBridgeCatalog.singleLine` 口径一致，避免跨文件耦合）。
    private static func singleLine(_ text: String, limit: Int) -> String {
        var ascii: [UInt8] = []
        for byte in Array(text.utf8) {
            if byte < 0x20 || byte == 0x7f {
                ascii.append(0x20)
            } else if byte < 0x80 {
                ascii.append(byte)
            } else {
                ascii.append(0x3F)
            }
        }
        if ascii.count > limit {
            ascii = Array(ascii.prefix(max(limit, 0)))
        }
        return String(decoding: ascii, as: UTF8.self)
    }
}
