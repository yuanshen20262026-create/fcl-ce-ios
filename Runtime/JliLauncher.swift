import Foundation
import Darwin

/// JLI 最小启动链路错误模型（v0.3.5 R2.1，纯原创）。
/// 每条错误都诚实说明失败阶段与「未真机验证 / 本版仍不能进游戏」边界。
enum JliLaunchError: LocalizedError, Equatable {
    /// 内置 libjli.dylib 不存在或内置 JRE 目录不完整。
    case libjliNotFound(String)
    /// dlopen(libjli) 失败（含 dlerror 详情）。
    case dlopenFailed(String, String)
    /// dlsym("JLI_Launch") 失败。
    case symbolNotFound(String)
    /// 进程内已尝试过创建 JVM（单进程仅支持一个 JVM；JLI 与 JNI 链路共享门闩）。
    case alreadyLaunched
    /// 参数 / 自检 class 文件缺失等前置校验失败。
    case invalidArguments(String)
    /// JLI_Launch 已返回但退出码非 0，或返回 0 但输出未匹配预期自检标记
    ///（bootstrap=`FCLCE_BOOTSTRAP_OK` / 图形桥=`FCLCE_GRAPHICS_BRIDGE_OK`）。
    case launchReturned(Int)
    /// 超过等待时限仍未返回（JLI_Launch 同步阻塞，无法强行取消）。
    case timeout

    /// 面向 UI / 日志的中文诚实说明。
    var reason: String {
        switch self {
        case .libjliNotFound(let path):
            return "内置 libjli.dylib 未找到：\(path)（内置 JRE 资产不完整，或未随 IPA 内置于 Runtime/java_runtimes/）；未真机验证，本版仍不能进游戏"
        case .dlopenFailed(let path, let detail):
            return "dlopen(libjli) 失败：\(path)（\(detail)）；受 iOS 沙盒 W^X 与签名约束，真机需侧载并开启 JIT/TX（如 TrollStore/StikDebug）才可能成功；未真机验证，本版仍不能进游戏"
        case .symbolNotFound(let symbol):
            return "未解析到 JLI 符号 \(symbol)（dlsym 返回空）；内置 libjli 不可用或 ABI 不符；未真机验证，本版仍不能进游戏"
        case .alreadyLaunched:
            return "单进程仅支持一个 JVM：本进程已尝试过创建 JVM（JLI_Launch 或 JNI_CreateJavaVM，共享进程级门闩），拒绝再次启动；未真机验证、本版仍不能进游戏"
        case .invalidArguments(let detail):
            return "JLI 自检参数或自检主类校验失败：\(detail)；未真机验证，本版仍不能进游戏"
        case .launchReturned(let code):
            return "JLI_Launch 已返回但自检未通过（退出码 \(code) 或输出未匹配预期自检标记（bootstrap=FCLCE_BOOTSTRAP_OK / 图形桥=FCLCE_GRAPHICS_BRIDGE_OK））；模拟器 / 无 JIT 环境会失败，真机需侧载并开启 JIT/TX；未真机验证，本版仍不能进游戏"
        case .timeout:
            return "等待 JLI_Launch 返回超时（同步调用无法强行取消）；可能卡在沙盒加载或 JIT 初始化；未真机验证，本版仍不能进游戏"
        }
    }

    var errorDescription: String? { return reason }
}

/// JLI_Launch C 函数指针类型（标准 OpenJDK JLI 公开签名，**14 个参数**，非 16 参数 Amethyst 变体）：
/// `(argc, argv, jargc, jargv, appclassc, appclassv, fullversion, dotversion,
/// pname, lname, javaargs, cpwildcard, javaw, ergo)`。
/// 约定：`x0=argc`、`x1=argv`、`x2=jargc`、`x3=jargv`、`x4=appclassc`、`x5=appclassv`、
/// `x6=fullversion`、`x7=dotversion`（前 8 个走寄存器），栈上依次 `pname`/`lname`/`javaargs`/
/// `cpwildcard`（4 个字符串指针）+ `javaw`/`ergo` 等（UInt8）与最后 1 个 `Int32` 参数。
/// jargv 为 `const char **` 输出/输入数组（可空指针），故用 `UnsafeMutablePointer<UnsafePointer<CChar>?>?`。
typealias JliLaunchFunction = @convention(c) (
    Int32,
    UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
    Int32,
    UnsafeMutablePointer<UnsafePointer<CChar>?>?,
    Int32,
    UnsafeMutablePointer<UnsafePointer<CChar>?>?,
    UnsafePointer<CChar>?,
    UnsafePointer<CChar>?,
    UnsafePointer<CChar>?,
    UnsafePointer<CChar>?,
    UInt8,
    UInt8,
    UInt8,
    Int32
) -> Int32

/// 持有 `dlopen(libjli, RTLD_NOW | RTLD_GLOBAL)` 句柄与 `JLI_Launch` 符号地址。
/// 说明：`RTLD_GLOBAL` 让 libjvm 可解析 libjli 及其依赖；`deinit` 不主动 `dlclose`，
/// 因为 JLI_Launch 可能已创建 JVM 线程，卸载运行中的动态库不安全。
final class JliSymbolTable {
    private(set) var handle: UnsafeMutableRawPointer?
    private let launchSymbol: UnsafeMutableRawPointer?
    let libjliPath: String

    private init(handle: UnsafeMutableRawPointer, launchSymbol: UnsafeMutableRawPointer, libjliPath: String) {
        self.handle = handle
        self.launchSymbol = launchSymbol
        self.libjliPath = libjliPath
    }

    deinit {
        // 不主动 dlclose：JLI_Launch 可能已创建 JVM 线程，保持库驻留到进程结束。
    }

    /// 打开 libjli 并解析 `JLI_Launch`。
    static func open(libjliPath: String) -> Result<JliSymbolTable, JliLaunchError> {
        guard FileManager.default.fileExists(atPath: libjliPath) else {
            return .failure(.libjliNotFound(libjliPath))
        }
        guard let handle = libjliPath.withCString({ dlopen($0, RTLD_NOW | RTLD_GLOBAL) }) else {
            let detail = Self.lastDlError() ?? "dlerror 未返回可读信息"
            return .failure(.dlopenFailed(libjliPath, detail))
        }
        guard let symbol = dlsym(handle, "JLI_Launch") else {
            let detail = Self.lastDlError() ?? "dlsym 未返回可读信息"
            _ = dlclose(handle)
            return .failure(.symbolNotFound("JLI_Launch（\(detail)）"))
        }
        return .success(JliSymbolTable(handle: handle, launchSymbol: symbol, libjliPath: libjliPath))
    }

    /// 取可调用的 JLI_Launch 函数指针（符号地址为空时返回 nil，不强制解包）。
    func launchFunction() -> JliLaunchFunction? {
        guard let launchSymbol = launchSymbol else { return nil }
        return unsafeBitCast(launchSymbol, to: JliLaunchFunction.self)
    }

    private static func lastDlError() -> String? {
        guard let cString = dlerror() else { return nil }
        let message = String(cString: cString)
        return message.isEmpty ? nil : message
    }
}

/// JLI 最小主类自检结论。
enum JliSelfCheckOutcome: String, Equatable {
    case succeeded
    case failed
}

/// JLI 自检模式（v0.3.6 R2.2）：同一套 14 参数 `JLI_Launch` 链路，只换主类、标记与附加参数。
enum JliLaunchMode: String, Equatable {
    /// 内置 JRE 最小主类自检（`fclce.Bootstrap` → 标记 `FCLCE_BOOTSTRAP_OK`）。
    case bootstrap
    /// 图形桥自检（`fclce.bridge.GraphicsBridgeProbe` → 标记 `FCLCE_GRAPHICS_BRIDGE_OK`）。
    case graphicsBridge
}

/// 一次 JLI 最小主类自检结果（值语义）。
struct JliSelfCheckResult: Equatable {
    var outcome: JliSelfCheckOutcome
    var javaMajor: BundledJavaMajor
    var javaVersion: String?
    var realJavaHome: String?
    var vmName: String?
    /// 原始输出（stdout/stderr 合并，截断至 2000 字）。
    var rawOutput: String
    var returnCode: Int?
    var error: JliLaunchError?
    var timestamp: Date
    /// 自检模式（放最后且带默认值，保持既有 memberwise 调用兼容）。
    var mode: JliLaunchMode = .bootstrap

    /// 失败构造快捷方法。
    static func failure(
        javaMajor: BundledJavaMajor,
        error: JliLaunchError,
        returnCode: Int? = nil,
        rawOutput: String = "",
        mode: JliLaunchMode = .bootstrap
    ) -> JliSelfCheckResult {
        return JliSelfCheckResult(
            outcome: .failed,
            javaMajor: javaMajor,
            javaVersion: nil,
            realJavaHome: nil,
            vmName: nil,
            rawOutput: String(rawOutput.prefix(2000)),
            returnCode: returnCode,
            error: error,
            timestamp: Date(),
            mode: mode
        )
    }

    /// 人类可读摘要（供 UI 展示，绝不把失败显示为成功）。
    func summary() -> String {
        var parts: [String] = [
            "结论=\(outcome.rawValue)",
            "模式=\(mode.rawValue)",
            "Java=\(javaMajor.rawValue)"
        ]
        if let javaVersion = javaVersion, !javaVersion.isEmpty {
            parts.append("java.version=\(javaVersion)")
        }
        if let realJavaHome = realJavaHome, !realJavaHome.isEmpty {
            parts.append("java.home=\(realJavaHome)")
        }
        if let vmName = vmName, !vmName.isEmpty {
            parts.append("vm=\(vmName)")
        }
        if let returnCode = returnCode {
            parts.append("返回码=\(returnCode)")
        }
        if let error = error {
            parts.append("错误=\(error.reason)")
        }
        parts.append("时间=\(ISO8601DateFormatter().string(from: timestamp))")
        return parts.joined(separator: "；")
    }

    /// 结构化日志字段（供 `Logging.structured` 使用）。
    func logFields() -> [String: String] {
        var fields: [String: String] = [
            "outcome": outcome.rawValue,
            "mode": mode.rawValue,
            "javaMajor": "\(javaMajor.rawValue)",
            "timestamp": ISO8601DateFormatter().string(from: timestamp)
        ]
        if let javaVersion = javaVersion { fields["javaVersion"] = javaVersion }
        if let realJavaHome = realJavaHome { fields["realJavaHome"] = realJavaHome }
        if let vmName = vmName { fields["vmName"] = vmName }
        if let returnCode = returnCode { fields["returnCode"] = "\(returnCode)" }
        if let error = error { fields["errorReason"] = error.reason }
        return fields
    }
}

/// JLI 最小启动链路启动器（v0.3.5 R2.1 起步，v0.3.6 R2.2 增加图形桥模式；纯 Swift + Darwin 系统 API）。
/// 仅在用户在自检页显式触发时执行：dlopen 内置 libjli → 组装 argv → 重定向输出 →
/// 恢复 SIG_DFL → `JLI_Launch` 启动最小主类 → 判定输出标记。
/// 两种模式共用同一执行体（`JliLaunchMode`）：
/// - `.bootstrap`：主类 `fclce.Bootstrap`、标记 `FCLCE_BOOTSTRAP_OK`；
/// - `.graphicsBridge`（R2.2）：主类 `fclce.bridge.GraphicsBridgeProbe`、标记 `FCLCE_GRAPHICS_BRIDGE_OK`，
///   并追加 `--runtime-root=<Runtime 目录>` 供 Java 侧做 7 库 dlopen/符号探测、MetalANGLE EGL 初始化探测
///   与 JVM 内 native→Java 输入回环自检（**不创建表面/GL 上下文、不注入游戏、未真机验证**）。
///   `JLI_Launch` 同步返回前 JVM 已 `DestroyJavaVM`（探针在 `main` 返回前调 `NativeBridge.nativeShutdown()`
///   清空 C 侧状态），故 Swift 侧不提供输入推送（C 接口 `fclce_bridge_input_push`/`input_snapshot`
///   保留为 R2.3 常驻 JVM 的契约）。
/// 单进程仅允许真正调用一次 `JLI_Launch`（走进程级共享门闩 `JvmProcessGate`，与 JNI 链路互斥；失败后也不重置）；
/// 不改变 `RuntimeBridge.start()` / `isGameRuntimeReady()` 语义；本版仍不能进游戏。
final class JliLauncher {
    static let shared = JliLauncher()

    private let workQueue: DispatchQueue
    private let timeoutQueue: DispatchQueue

    private init() {
        self.workQueue = DispatchQueue(label: "com.fclce.ios.jli-launcher", qos: .userInitiated)
        self.timeoutQueue = DispatchQueue(label: "com.fclce.ios.jli-launcher.timeout", qos: .utility)
    }

    /// 异步执行 JLI 最小主类自检（`fclce.Bootstrap`）；完成回调恒在主队列触发。
    /// - Parameters:
    ///   - major: 选择内置 JRE 主版本（默认 21）。
    ///   - timeoutSeconds: 等待 JLI_Launch 返回的时限（<=0 关闭超时）。超时只回传失败，不强行终止同步调用。
    ///   - completion: 主队列回调，结果如实反映失败原因，不兜底成成功。
    func runBootstrapSelfCheck(
        major: BundledJavaMajor = .default,
        timeoutSeconds: Double = 25,
        completion: @escaping (JliSelfCheckResult) -> Void
    ) {
        workQueue.async { [weak self] in
            guard let self = self else { return }
            self.execute(
                mainClass: "fclce.Bootstrap",
                marker: "FCLCE_BOOTSTRAP_OK",
                mode: .bootstrap,
                major: major,
                timeoutSeconds: timeoutSeconds,
                extraArguments: [],
                completion: completion
            )
        }
    }

    /// 异步执行**图形桥自检**（v0.3.6 R2.2）：同一套 `JLI_Launch` 链路，主类换成
    /// `fclce.bridge.GraphicsBridgeProbe`、标记换成 `FCLCE_GRAPHICS_BRIDGE_OK`，并通过
    /// `--runtime-root=<Runtime 目录>` 把 IPA 内 `Runtime/` 交给 Java 侧做 7 库 dlopen/符号探测、
    /// MetalANGLE EGL 初始化探测与 JVM 内 native→Java 输入回环自检（`nativeInputSelfTest`）。
    /// Swift 侧推送接口保留未启用：本调用同步阻塞至 `JLI_Launch` 返回，返回前 JavaVM 已销毁。
    /// 与 JNI/JLI 自检共享单 JVM 门闩 `JvmProcessGate`（单进程一次性、失败不重置）；未真机验证。
    /// - Parameters:
    ///   - major: 选择内置 JRE 主版本（默认 21）。
    ///   - timeoutSeconds: 等待 JLI_Launch 返回的时限（<=0 关闭超时）。
    ///   - completion: 主队列回调，结果如实反映失败原因，不兜底成成功。
    func runGraphicsBridgeSelfCheck(
        major: BundledJavaMajor = .default,
        timeoutSeconds: Double = 30,
        completion: @escaping (JliSelfCheckResult) -> Void
    ) {
        workQueue.async { [weak self] in
            guard let self = self else { return }
            // `extractedRoot` = <bundle>/Runtime/java_runtimes/java-<major>-openjdk；
            // 上跳两级得到 <bundle>/Runtime，即内置资产清单的根目录。
            let plan = BundledJavaRuntimeCatalog.deploymentPlan(for: major)
            let runtimeRoot = plan.extractedRoot
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .path
            let extra = BundledJavaRuntimeCatalog.graphicsBridgeProgramArguments(runtimeRoot: runtimeRoot)
            self.execute(
                mainClass: "fclce.bridge.GraphicsBridgeProbe",
                marker: "FCLCE_GRAPHICS_BRIDGE_OK",
                mode: .graphicsBridge,
                major: major,
                timeoutSeconds: timeoutSeconds,
                extraArguments: extra,
                completion: completion
            )
        }
    }

    // MARK: - 私有实现

    /// 两种模式共用的 JLI 执行体：前置校验 → 参数拼装 → dlopen(libjli) → `JLI_Launch` →
    /// 输出捕获 → 判定 `returnCode == 0 && rawText.contains(marker)`。
    private func execute(
        mainClass: String,
        marker: String,
        mode: JliLaunchMode,
        major: BundledJavaMajor,
        timeoutSeconds: Double,
        extraArguments: [String],
        completion: @escaping (JliSelfCheckResult) -> Void
    ) {
        let gate = JliCompletionGate(completion: completion)
        var timer: DispatchSourceTimer? = nil
        if timeoutSeconds > 0 {
            let timeoutTimer = DispatchSource.makeTimerSource(queue: timeoutQueue)
            timeoutTimer.schedule(deadline: .now() + timeoutSeconds)
            timeoutTimer.setEventHandler {
                gate.finish(JliSelfCheckResult.failure(javaMajor: major, error: .timeout, mode: mode))
            }
            timeoutTimer.resume()
            timer = timeoutTimer
        }
        defer { timer?.cancel() }

        // 进程级共享门闩预检（JNI 与 JLI 共用）：单进程仅支持一个 JVM。
        if JvmProcessGate.shared.isReserved {
            gate.finish(JliSelfCheckResult.failure(javaMajor: major, error: .alreadyLaunched, mode: mode))
            return
        }

        let fileManager = FileManager.default
        let plan = BundledJavaRuntimeCatalog.deploymentPlan(for: major)
        let runtime = BundledJavaRuntimeCatalog.runtime(for: major)
        let libjvmPath = plan.extractedRoot.appendingPathComponent(runtime.libjvmRelativePath).path
        let libjliPath = plan.extractedRoot.appendingPathComponent(runtime.libjliRelativePath).path

        guard fileManager.fileExists(atPath: libjliPath) else {
            gate.finish(JliSelfCheckResult.failure(javaMajor: major, error: .libjliNotFound(libjliPath), mode: mode))
            return
        }
        guard fileManager.fileExists(atPath: libjvmPath) else {
            gate.finish(JliSelfCheckResult.failure(
                javaMajor: major,
                error: .invalidArguments("内置 JRE 缺少 libjvm.dylib：\(libjvmPath)"), mode: mode
            ))
            return
        }

        let selfCheckDirectory = BundledJavaRuntimeCatalog.selfCheckDirectory()
        // 主类 → class 文件路径：`fclce.Bootstrap` → `fclce/Bootstrap.class`；
        // `fclce.bridge.GraphicsBridgeProbe` → `fclce/bridge/GraphicsBridgeProbe.class`。
        let mainClassRelativePath = mainClass.replacingOccurrences(of: ".", with: "/") + ".class"
        let mainClassURL = selfCheckDirectory.appendingPathComponent(mainClassRelativePath)
        guard fileManager.fileExists(atPath: mainClassURL.path) else {
            gate.finish(JliSelfCheckResult.failure(
                javaMajor: major,
                error: .invalidArguments("缺少自检主类 \(mainClassURL.path)（应随 IPA 复制到 .app/JliSelfCheck/）"), mode: mode
            ))
            return
        }

        let arguments = BundledJavaRuntimeCatalog.jliLaunchArguments(
            classpathDirectory: selfCheckDirectory.path,
            mainClass: mainClass,
            javaHome: plan.extractedRoot.path,
            extra: extraArguments
        )
        guard !arguments.isEmpty else {
            gate.finish(JliSelfCheckResult.failure(
                javaMajor: major,
                error: .invalidArguments("JLI 参数列表为空"), mode: mode
            ))
            return
        }
        let argvStrings = ["fclce-jli"] + arguments
        guard argvStrings.count >= 2 else {
            gate.finish(JliSelfCheckResult.failure(
                javaMajor: major,
                error: .invalidArguments("JLI argv 构造失败"), mode: mode
            ))
            return
        }

        let opened = JliSymbolTable.open(libjliPath: libjliPath)
        let table: JliSymbolTable
        switch opened {
        case .failure(let error):
            gate.finish(JliSelfCheckResult.failure(javaMajor: major, error: error, mode: mode))
            return
        case .success(let symbolTable):
            table = symbolTable
        }
        guard let launchFunction = table.launchFunction() else {
            gate.finish(JliSelfCheckResult.failure(
                javaMajor: major,
                error: .symbolNotFound("JLI_Launch（函数指针为空）"), mode: mode
            ))
            return
        }

        // argv -> C 字符指针数组（含 argv[terminator] = nil）。
        var cArguments: [UnsafeMutablePointer<CChar>?] = []
        cArguments.reserveCapacity(argvStrings.count)
        defer {
            for pointer in cArguments {
                if let pointer = pointer {
                    free(UnsafeMutableRawPointer(pointer))
                }
            }
        }
        for argument in argvStrings {
            guard let duplicated = argument.withCString({ strdup($0) }) else {
                gate.finish(JliSelfCheckResult.failure(
                    javaMajor: major,
                    error: .invalidArguments("argv 字符串分配失败：\(argument)"), mode: mode
                ))
                return
            }
            cArguments.append(duplicated)
        }
        let argvBuffer = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: cArguments.count + 1)
        defer { argvBuffer.deallocate() }
        for (index, pointer) in cArguments.enumerated() {
            argvBuffer[index] = pointer
        }
        argvBuffer[cArguments.count] = nil

        // 固定版本描述字符串（JLI 要求非空）。
        let fullVersionOptional = dupCString("1.8.0-internal")
        let dotVersionOptional = dupCString("1.8")
        let programNameOptional = dupCString("java")
        let launcherNameOptional = dupCString("openjdk")
        guard let fullVersion = fullVersionOptional,
              let dotVersion = dotVersionOptional,
              let programName = programNameOptional,
              let launcherName = launcherNameOptional else {
            freeIfNeeded(fullVersionOptional)
            freeIfNeeded(dotVersionOptional)
            freeIfNeeded(programNameOptional)
            freeIfNeeded(launcherNameOptional)
            gate.finish(JliSelfCheckResult.failure(
                javaMajor: major,
                error: .invalidArguments("JLI 版本文本分配失败"), mode: mode
            ))
            return
        }
        defer {
            free(UnsafeMutableRawPointer(fullVersion))
            free(UnsafeMutableRawPointer(dotVersion))
            free(UnsafeMutableRawPointer(programName))
            free(UnsafeMutableRawPointer(launcherName))
        }

        // HotSpot 需要默认信号处理器（SIGSEGV/SIGBUS/SIGPIPE/SIGILL/SIGFPE）。
        _ = signal(SIGSEGV, SIG_DFL)
        _ = signal(SIGBUS, SIG_DFL)
        _ = signal(SIGPIPE, SIG_DFL)
        _ = signal(SIGILL, SIG_DFL)
        _ = signal(SIGFPE, SIG_DFL)

        guard let capture = StdioCapture() else {
            gate.finish(JliSelfCheckResult.failure(
                javaMajor: major,
                error: .invalidArguments("无法创建临时输出文件用于捕获 JLI stdout/stderr"), mode: mode
            ))
            return
        }
        defer { capture.restore() }

        // 真正调用 JLI_Launch 前的原子占位：进程级门闩与 JNI 链路共享，单进程仅支持一个 JVM，
        // 失败后也不重置（与 JNI_CreateJavaVM 侧行为一致）。
        guard JvmProcessGate.shared.tryReserveVM() else {
            gate.finish(JliSelfCheckResult.failure(javaMajor: major, error: .alreadyLaunched, mode: mode))
            return
        }

        // 标准 OpenJDK 14 参数 ABI：jargc/jargv/appclassc/appclassv 传空，
        // 4 个字符串（fullversion/dotversion/pname/lname）与末尾 3 个 UInt8 + 1 个 Int32 位置严格对齐。
        let returnCode = launchFunction(
            Int32(cArguments.count),
            argvBuffer,
            0,
            nil,
            0,
            nil,
            UnsafePointer(fullVersion),
            UnsafePointer(dotVersion),
            UnsafePointer(programName),
            UnsafePointer(launcherName),
            0,
            0,
            0,
            0
        )

        // 刷新 C stdio 缓冲并恢复原始 fd，再读取临时输出文件（限 8KB）。
        fflush(nil)
        capture.restore()
        let outputData = capture.readOutput(limit: 8192)
        let rawText = String(data: outputData, encoding: .utf8)
            ?? String(decoding: outputData, as: UTF8.self)
        let parsed = Self.parseBootstrapFields(from: rawText)
        // 成功判定：退出码 0 且输出含本次模式的标记（bootstrap=FCLCE_BOOTSTRAP_OK / 图形桥=FCLCE_GRAPHICS_BRIDGE_OK）。
        let matched = rawText.contains(marker)
        let succeeded = (returnCode == 0) && matched
        let truncatedOutput = String(rawText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000))
        let result = JliSelfCheckResult(
            outcome: succeeded ? .succeeded : .failed,
            javaMajor: major,
            javaVersion: parsed.javaVersion,
            realJavaHome: parsed.javaHome,
            vmName: parsed.vmName,
            rawOutput: truncatedOutput,
            returnCode: Int(returnCode),
            error: succeeded ? nil : .launchReturned(Int(returnCode)),
            timestamp: Date(),
            mode: mode
        )
        gate.finish(result)
    }

    /// 纯函数：从 `FCLCE_BOOTSTRAP_OK java.version=<...> java.home=<...> vm=<...>` 行解析字段。
    static func parseBootstrapFields(
        from output: String
    ) -> (javaVersion: String?, javaHome: String?, vmName: String?) {
        let marker = "FCLCE_BOOTSTRAP_OK"
        guard let markerRange = output.range(of: marker) else {
            return (nil, nil, nil)
        }
        let remainder = output[markerRange.upperBound...]
        let line: String
        if let lineEnd = remainder.firstIndex(where: { $0 == "\n" || $0 == "\r" }) {
            line = String(remainder[..<lineEnd])
        } else {
            line = String(remainder)
        }
        func value(after key: String, until nextKey: String?) -> String? {
            guard let keyRange = line.range(of: key) else { return nil }
            let start = keyRange.upperBound
            let end: String.Index
            if let nextKey = nextKey,
               let nextRange = line.range(of: nextKey, range: start..<line.endIndex) {
                end = nextRange.lowerBound
            } else {
                end = line.endIndex
            }
            let raw = String(line[start..<end]).trimmingCharacters(in: .whitespaces)
            return raw.isEmpty ? nil : raw
        }
        let version = value(after: "java.version=", until: " java.home=")
        let home = value(after: "java.home=", until: " vm=")
        let vm = value(after: "vm=", until: nil)
        return (version, home, vm)
    }

    private func dupCString(_ text: String) -> UnsafeMutablePointer<CChar>? {
        return text.withCString { strdup($0) }
    }

    private func freeIfNeeded(_ pointer: UnsafeMutablePointer<CChar>?) {
        if let pointer = pointer {
            free(UnsafeMutableRawPointer(pointer))
        }
    }
}

// MARK: - 输出捕获与单次完成门闩

/// stdout/stderr 临时文件重定向（POSIX dup/dup2）；deinit 保证恢复原文 fd 并删除临时文件。
private final class StdioCapture {
    private var savedStdout: Int32 = -1
    private var savedStderr: Int32 = -1
    private let fileURL: URL
    private(set) var isRedirected: Bool = false

    init?() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("fclce-jli-selfcheck-\(UUID().uuidString).log")
        self.fileURL = url
        let fd = url.path.withCString { open($0, O_WRONLY | O_CREAT | O_TRUNC, mode_t(0o600)) }
        guard fd >= 0 else {
            return nil
        }
        savedStdout = dup(STDOUT_FILENO)
        savedStderr = dup(STDERR_FILENO)
        guard savedStdout >= 0, savedStderr >= 0 else {
            close(fd)
            if savedStdout >= 0 { close(savedStdout) }
            if savedStderr >= 0 { close(savedStderr) }
            return nil
        }
        _ = dup2(fd, STDOUT_FILENO)
        _ = dup2(fd, STDERR_FILENO)
        close(fd)
        isRedirected = true
    }

    deinit {
        restore()
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// 恢复原始 stdout/stderr；可重复调用。
    func restore() {
        if savedStdout >= 0 {
            _ = dup2(savedStdout, STDOUT_FILENO)
            close(savedStdout)
            savedStdout = -1
        }
        if savedStderr >= 0 {
            _ = dup2(savedStderr, STDERR_FILENO)
            close(savedStderr)
            savedStderr = -1
        }
        isRedirected = false
    }

    /// 读取捕获文件前 `limit` 字节（默认限 8KB）。
    func readOutput(limit: Int = 8192) -> Data {
        guard let data = try? Data(contentsOf: fileURL) else {
            return Data()
        }
        return Data(data.prefix(max(limit, 0)))
    }
}

/// 单次完成门闩：保证超时计时器与真实结果只有一个能触发 completion，且恒在主队列回调。
private final class JliCompletionGate {
    private let lock = NSLock()
    private var finished: Bool = false
    private let completion: (JliSelfCheckResult) -> Void

    init(completion: @escaping (JliSelfCheckResult) -> Void) {
        self.completion = completion
    }

    func finish(_ result: JliSelfCheckResult) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()
        DispatchQueue.main.async { [completion] in
            completion(result)
        }
    }
}
