import Foundation
import Darwin
import QuartzCore

/// 第一方 Amethyst 原生桥（`Runtime/bridge/libfclceamethyst.dylib`）的 dlsym 封装（v0.3.7 R2.3 / T03）。
/// 不引入 Xcode bridging header：dlopen + dlsym 解析 C ABI，再由 Swift 侧注册 CAMetalLayer、
/// 同步尺寸、推送输入与触发真实 EGL 上下文自检。
/// 诚实边界：代码就绪、未真机验证，本版仍不能进游戏。
final class NativeSurfaceRegistry {
    static let shared = NativeSurfaceRegistry()

    /// dylib 加载状态（严格区分缺失、就绪、失败，绝不把失败包装成成功）。
    enum LoadStatus: Equatable {
        case idle
        case loaded(apiVersion: Int32)
        case failed(String)

        /// 面向 UI / 日志的诚实文案（恒含「未真机验证」「不能进游戏」）。
        var displayText: String {
            switch self {
            case .idle:
                return "Amethyst 原生桥尚未加载：未真机验证，本版仍不能进游戏"
            case .loaded(let apiVersion):
                return "Amethyst 原生桥已加载（apiVersion=\(apiVersion)）；仅 C 符号解析，未真机验证，本版仍不能进游戏"
            case .failed(let detail):
                return "Amethyst 原生桥加载失败：\(detail)；未真机验证，本版仍不能进游戏"
            }
        }
    }

    private typealias RegisterSurfaceFn = @convention(c) (UnsafeMutableRawPointer?, Int32, Int32) -> Int32
    private typealias CurrentSurfaceFn = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias UnregisterSurfaceFn = @convention(c) () -> Int32
    private typealias SetSurfaceSizeFn = @convention(c) (Int32, Int32) -> Int32
    private typealias InputKeyFn = @convention(c) (Int32, Int32, Int32, Int32) -> Int32
    private typealias InputMouseFn = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias InputScrollFn = @convention(c) (Double, Double) -> Int32
    private typealias InputSizeFn = @convention(c) (Int32, Int32) -> Int32
    private typealias InputCursorFn = @convention(c) (Int32, Double, Double) -> Int32
    private typealias EglSelfCheckFn = @convention(c) () -> UnsafePointer<CChar>?
    private typealias ApiVersionFn = @convention(c) () -> Int32
    private typealias PrepareJvmEnvFn = @convention(c) (
        UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<CChar>?,
        UnsafePointer<CChar>?, Int32, Int32
    ) -> Int32
    private typealias ValidateMemoryFn = @convention(c) (Int32) -> Int32
    private typealias SetErrorHandlerFn = @convention(c) (
        (@convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void)?
    ) -> Void

    private let lock = NSLock()
    private var handle: UnsafeMutableRawPointer? = nil
    private var registerSurface: RegisterSurfaceFn? = nil
    private var currentSurface: CurrentSurfaceFn? = nil
    private var unregisterSurface: UnregisterSurfaceFn? = nil
    private var setSurfaceSize: SetSurfaceSizeFn? = nil
    private var inputKey: InputKeyFn? = nil
    private var inputMouse: InputMouseFn? = nil
    private var inputScroll: InputScrollFn? = nil
    private var inputSize: InputSizeFn? = nil
    private var inputCursor: InputCursorFn? = nil
    private var eglSelfCheckFn: EglSelfCheckFn? = nil
    private var apiVersion: ApiVersionFn? = nil
    private var prepareJvmEnv: PrepareJvmEnvFn? = nil
    private var validateMemory: ValidateMemoryFn? = nil
    private var setErrorHandler: SetErrorHandlerFn? = nil

    /// 最近一次加载状态（只读快照）。
    private(set) var loadStatus: LoadStatus = .idle

    /// 最近一次成功注册/同步的表面物理像素尺寸（偶数化；0/0 表示当前无表面）。
    /// P1（v0.3.8 R4）：由 `GameSurfaceHostingView` 写入，`LaunchService` 与游戏页读取，
    /// 保证 EGL surface / GLFW window / `cacio.managed.screensize` / 手势像素同一坐标系。
    private var lastSurfaceWidth: Int = 0
    private var lastSurfaceHeight: Int = 0

    private init() {}

    deinit {
        // 不主动 dlclose：JVM 线程与回调可能仍持有该 dylib 的代码段。
    }

    /// 解析 libfclceamethyst.dylib 与全部必需 C 入口；重复调用安全。
    /// - Returns: 加载状态（失败如实返回，绝不伪造成功）。
    @discardableResult
    func load() -> LoadStatus {
        lock.lock()
        defer { lock.unlock() }
        if case .loaded = loadStatus {
            return loadStatus
        }
        let candidates = [
            // 主二进制 LC_RPATH 为 @executable_path/Runtime/renderers，不含 bridge/；
            // 优先用明确相对路径，再回退 @rpath 与绝对路径。
            "@executable_path/Runtime/bridge/libfclceamethyst.dylib",
            "@rpath/libfclceamethyst.dylib",
            Bundle.main.bundlePath + "/Runtime/bridge/libfclceamethyst.dylib",
            Bundle.main.bundlePath + "/Frameworks/libfclceamethyst.dylib"
        ]
        var opened: UnsafeMutableRawPointer? = nil
        var usedPath = ""
        for path in candidates {
            if let candidate = path.withCString({ dlopen($0, RTLD_NOW | RTLD_GLOBAL) }) {
                opened = candidate
                usedPath = path
                break
            }
        }
        guard let handle = opened else {
            let detail = dlerror().map { String(cString: $0) } ?? "dlerror 未返回可读信息"
            let status = LoadStatus.failed("dlopen 失败（\(detail)）")
            loadStatus = status
            return status
        }

        func resolve<T>(_ name: String, as type: T.Type) -> T? {
            guard let symbol = name.withCString({ dlsym(handle, $0) }) else { return nil }
            return unsafeBitCast(symbol, to: type)
        }

        guard let apiVersionFn = resolve("fclce_amethyst_bridge_api_version", as: ApiVersionFn.self),
              let registerFn = resolve("fclce_register_surface", as: RegisterSurfaceFn.self),
              let currentFn = resolve("fclce_current_surface", as: CurrentSurfaceFn.self),
              let unregisterFn = resolve("fclce_unregister_surface", as: UnregisterSurfaceFn.self),
              let setSizeFn = resolve("fclce_set_surface_size", as: SetSurfaceSizeFn.self),
              let keyFn = resolve("fclce_amethyst_input_key", as: InputKeyFn.self),
              let mouseFn = resolve("fclce_amethyst_input_mouse", as: InputMouseFn.self),
              let scrollFn = resolve("fclce_amethyst_input_scroll", as: InputScrollFn.self),
              let sizeFn = resolve("fclce_amethyst_input_size", as: InputSizeFn.self),
              let cursorFn = resolve("fclce_amethyst_input_cursor", as: InputCursorFn.self),
              let selftestFn = resolve("fclce_amethyst_egl_selftest", as: EglSelfCheckFn.self) else {
            let status = LoadStatus.failed("\(usedPath) 缺少必需 C 导出符号")
            loadStatus = status
            return status
        }

        self.handle = handle
        self.apiVersion = apiVersionFn
        self.registerSurface = registerFn
        self.currentSurface = currentFn
        self.unregisterSurface = unregisterFn
        self.setSurfaceSize = setSizeFn
        self.inputKey = keyFn
        self.inputMouse = mouseFn
        self.inputScroll = scrollFn
        self.inputSize = sizeFn
        self.inputCursor = cursorFn
        self.eglSelfCheckFn = selftestFn
        self.prepareJvmEnv = resolve("fclce_amethyst_prepare_jvm_env", as: PrepareJvmEnvFn.self)
        self.validateMemory = resolve("fclce_validate_virtual_memory_space", as: ValidateMemoryFn.self)
        self.setErrorHandler = resolve("fclce_set_error_handler", as: SetErrorHandlerFn.self)

        let status = LoadStatus.loaded(apiVersion: apiVersionFn())
        loadStatus = status
        Logging.structured("Amethyst 原生桥 dlsym 就绪", fields: [
            "path": usedPath,
            "apiVersion": "\(apiVersionFn())"
        ])
        return status
    }

    /// 最近一次成功注册的表面尺寸（`nil` 表示尚未注册或已注销）。已在 `lock` 内读取。
    var registeredSurfaceSize: (width: Int, height: Int)? {
        lock.lock()
        defer { lock.unlock() }
        guard lastSurfaceWidth > 0, lastSurfaceHeight > 0 else { return nil }
        return (lastSurfaceWidth, lastSurfaceHeight)
    }

    /// 记录表面尺寸（偶数化；非正值忽略，保持上一次有效尺寸）。
    private func recordSurfaceSize(width: Int, height: Int) {
        let evenWidth = width - (width % 2)
        let evenHeight = height - (height % 2)
        guard evenWidth > 0, evenHeight > 0 else { return }
        lock.lock()
        lastSurfaceWidth = evenWidth
        lastSurfaceHeight = evenHeight
        lock.unlock()
    }

    /// 清空表面尺寸记录（注销后调用）。
    private func clearSurfaceSize() {
        lock.lock()
        lastSurfaceWidth = 0
        lastSurfaceHeight = 0
        lock.unlock()
    }

    /// 注册 CAMetalLayer 与偶数物理像素尺寸（供 eglCreateWindowSurface 使用）。
    @discardableResult
    func register(layer: CALayer, width: Int, height: Int) -> Bool {
        guard load().isLoaded, let registerSurface = registerSurface else { return false }
        let opaque = Unmanaged.passUnretained(layer).toOpaque()
        let registered = registerSurface(opaque, Int32(width), Int32(height)) == 1
        if registered {
            recordSurfaceSize(width: width, height: height)
        }
        return registered
    }

    /// 表面当前是否已在 C 侧注册。
    var hasCurrentSurface: Bool {
        guard load().isLoaded, let currentSurface = currentSurface else { return false }
        return currentSurface() != nil
    }

    /// 给定 layer 是否就是 C 侧当前注册的表面（按指针身份比较，锁内由 C 侧原子读取）。
    /// v0.3.8 R4 P2：多个 `GameSurfaceHostingView`（游戏页 + 自检卡）并存时，只有当前 layer
    /// 允许更新表面尺寸，避免小尺寸自检卡改写已注册的 surface 尺寸。
    func isCurrent(layer: CALayer) -> Bool {
        guard load().isLoaded, let currentSurface = currentSurface else { return false }
        let expected = Unmanaged.passUnretained(layer).toOpaque()
        return currentSurface() == expected
    }

    /// 同步物理像素尺寸。
    @discardableResult
    func setSurfaceSize(width: Int, height: Int) -> Bool {
        guard load().isLoaded, let setSurfaceSize = setSurfaceSize else { return false }
        let updated = setSurfaceSize(Int32(width), Int32(height)) == 1
        if updated {
            recordSurfaceSize(width: width, height: height)
        }
        return updated
    }

    /// 注销表面引用（不销毁 EGL 上下文，后者由 pojavTerminate 释放）。
    @discardableResult
    func unregister() -> Bool {
        guard load().isLoaded, let unregisterSurface = unregisterSurface else { return false }
        let unregistered = unregisterSurface() == 1
        if unregistered {
            clearSurfaceSize()
        }
        return unregistered
    }

    /// 仅当 C 侧当前注册的表面就是给定 layer 时才注销，避免多视图并存误清他人表面。
    @discardableResult
    func unregister(layer: CALayer) -> Bool {
        guard load().isLoaded, let currentSurface = currentSurface, let unregisterSurface = unregisterSurface else {
            return false
        }
        let expected = Unmanaged.passUnretained(layer).toOpaque()
        guard currentSurface() == expected else { return false }
        let unregistered = unregisterSurface() == 1
        if unregistered {
            clearSurfaceSize()
        }
        return unregistered
    }

    /// 真实 EGL 上下文自检：返回 C 侧结构化单行结果，失败如实带出 stage/error。
    /// 不创建 JVM、不启动游戏；调用方须在后台队列调用。
    func eglSelfCheck() -> String {
        guard load().isLoaded, let selftest = eglSelfCheckFn else {
            return "FCLCE_EGL_SELFTEST_FAIL stage=dylib_load error=not_loaded"
        }
        guard let cString = selftest() else {
            return "FCLCE_EGL_SELFTEST_FAIL stage=dylib_load error=null_result"
        }
        let text = String(cString: cString)
        return text.components(separatedBy: .newlines).first ?? text
    }

    // MARK: - 输入派发（R2.3 契约，R3 由 GameSurfaceInputController 驱动）

    @discardableResult
    func pushKey(key: Int, scancode: Int, action: Int, mods: Int) -> Bool {
        guard load().isLoaded, let inputKey = inputKey else { return false }
        return inputKey(Int32(key), Int32(scancode), Int32(action), Int32(mods)) == 1
    }

    @discardableResult
    func pushMouse(button: Int, action: Int, mods: Int) -> Bool {
        guard load().isLoaded, let inputMouse = inputMouse else { return false }
        return inputMouse(Int32(button), Int32(action), Int32(mods)) == 1
    }

    @discardableResult
    func pushScroll(x: Double, y: Double) -> Bool {
        guard load().isLoaded, let inputScroll = inputScroll else { return false }
        return inputScroll(x, y) == 1
    }

    @discardableResult
    func pushSize(width: Int, height: Int) -> Bool {
        guard load().isLoaded, let inputSize = inputSize else { return false }
        return inputSize(Int32(width), Int32(height)) == 1
    }

    @discardableResult
    func pushCursor(action: Int, x: Double, y: Double) -> Bool {
        guard load().isLoaded, let inputCursor = inputCursor else { return false }
        return inputCursor(Int32(action), x, y) == 1
    }

    // MARK: - 常驻 JVM 环境准备与内存探针

    @discardableResult
    func prepareJvmEnvironment(
        javaHome: String,
        ameHome: String,
        gameDir: String,
        renderer: String,
        width: Int,
        height: Int
    ) -> Bool {
        guard load().isLoaded, let prepareJvmEnv = prepareJvmEnv else { return false }
        return javaHome.withCString { javaPtr in
            ameHome.withCString { amePtr in
                gameDir.withCString { gamePtr in
                    renderer.withCString { rendererPtr in
                        prepareJvmEnv(javaPtr, amePtr, gamePtr, rendererPtr, Int32(width), Int32(height)) == 1
                    }
                }
            }
        }
    }

    /// mmap 连续虚存探针；符号缺失时保守返回 false（不静默通过）。
    func validateVirtualMemorySpace(sizeMB: Int) -> Bool {
        guard load().isLoaded, let validateMemory = validateMemory else { return false }
        return validateMemory(Int32(sizeMB)) == 1
    }

    /// 注册 Java UIKit.showError 的 Swift 回调（脱敏后展示）。
    func installErrorHandler(_ handler: (@convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void)?) {
        guard load().isLoaded, let setErrorHandler = setErrorHandler else { return }
        setErrorHandler(handler)
    }
}

private extension NativeSurfaceRegistry.LoadStatus {
    var isLoaded: Bool {
        if case .loaded = self { return true }
        return false
    }
}
