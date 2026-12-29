import Foundation
import CoreGraphics
import UIKit

/// 运行时状态机；v0.3.5 R2.1 内置 JRE 已进入 JNI/JLI 自检链路（未真机验证），status 仍停留 notIntegrated。
enum RuntimeStatus: String {
    case idle
    case starting
    case running
    case stopped
    case notIntegrated
}

/// 运行时不可用原因（Runtime 层错误模型，原创）。
/// 用于向 UI 表达"为何只能以仅启动器模式运行"，禁止静默成功。
enum RuntimeUnavailability: String {
    case notIntegrated
    case jitUnavailable
    case graphicsUnsupported
    case inputBridgePending
    case jvmNotIntegrated

    /// 面向用户的可读原因（M3 本体诚实边界）。
    var reason: String {
        switch self {
        case .notIntegrated:
            return "游戏运行时尚未集成：内置 JRE 已进入 JNI/JLI 自检链路（R2.1），R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（未真机验证），但表面/GL 上下文与游戏输入注入未接通，本版仍不能进游戏"
        case .jitUnavailable:
            return "JIT 不可用，需 TrollStore 或外接电脑 JIT"
        case .graphicsUnsupported:
            return "图形栈尚未接通：GL4ES/MetalANGLE/MoltenVK/OSMesa·Zink/virgl 与 LWJGL 已随包内置（R1），R2.2 图形桥已接入 7 库 dlopen/符号探测与 MetalANGLE EGL 初始化探测（未真机验证），但未创建游戏表面/GL 上下文、未绑定 UIView/CAMetalLayer，转译桥仍未接通，本版仍不能进游戏"
        case .inputBridgePending:
            return "输入桥接尚未接通：事件分发管线可用，R2.2 已接入 JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用，未真机验证），未注入游戏，本版仍不能进游戏"
        case .jvmNotIntegrated:
            return "内置 JRE 已进入 JNI/JLI 自检链路（R2.1），R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（未真机验证），但表面/GL 上下文与游戏输入注入未接通，本版仍不能进游戏"
        }
    }
}

/// 运行时桥接协议：Runtime 层向上暴露的稳定接口。
/// Features / Core 只依赖该协议，不触碰 Vendor。
protocol RuntimeBridging: AnyObject {
    func start(command: [String], environment: [String: String]) async -> Result<Void, FclError>
    func stop() async
    func status() -> RuntimeStatus
    func capability() -> RuntimeCapability
}

/// M3 桥接实现：能力位来自真实探测与 JNI 自检证据，但启动许可恒为失败（禁止静默成功）。
final class RuntimeBridge: RuntimeBridging {
    /// 进程内共享实例，确保真机 JNI 自检证据跨 UI 实例一致可见。
    static let shared = RuntimeBridge()

    private(set) var currentStatus: RuntimeStatus = .notIntegrated
    /// 仅在真机真实执行过一次 Java 字节码且全部无异常返回时才缓存。
    private(set) var lastVerifiedJniResult: JniLaunchResult?
    /// 最近一次 JNI 自检失败原因（用于区分「未验证」与「真机链路失败」）。
    private(set) var lastJniFailure: JniLaunchError?

    private let jniStateLock = NSLock()

    func start(command: [String], environment: [String: String]) async -> Result<Void, FclError> {
        let result = startFromCommand(command: command, environment: environment)
        if case .failure(let error) = result {
            Logging.structured("R3 启动链路前置校验失败（如实返回，不伪造成功）", fields: [
                "reason": String(error.reason.prefix(500)),
                "commandSegments": "\(command.count)",
                "capability": buildSnapshot().summary(),
                "state": "未真机验证，本版仍不能进游戏"
            ])
        }
        // 能力位诚实：不因进入启动链路而升为 .verifiedOnDevice，
        // status() 仍 .notIntegrated，isGameRuntimeReady() 仍 false。
        currentStatus = .notIntegrated
        return result
    }

    func stop() async {
        currentStatus = .notIntegrated
    }

    func status() -> RuntimeStatus {
        return currentStatus
    }

    func capability() -> RuntimeCapability {
        return buildSnapshot()
    }

    // MARK: - JNI 链路探测与自检

    /// 构造最小自检请求（v0.3.5 R2.1）：部署根来自 `BundledJavaRuntimeCatalog.deploymentPlan(for:)`（IPA 内置
    /// `Runtime/java_runtimes/java-<major>-openjdk`），JVM 参数复用 `LaunchService.assembleJvmArguments` 后
    /// 追加 `-Djava.home=<内置 JRE 根>`。`accessToken` 传空串；绝不写入令牌明文。
    func defaultJniSelfCheckRequest(
        javaMajor: BundledJavaMajor = .default,
        verifyArchiveSHA256: Bool = false
    ) -> JniLaunchRequest {
        let plan = BundledJavaRuntimeCatalog.deploymentPlan(for: javaMajor)
        let arguments = BundledJavaRuntimeCatalog.jvmArguments(
            baseline: Self.minimalSelfCheckArguments(),
            javaHome: plan.extractedRoot.path,
            classpath: nil,
            mainClass: nil
        )
        return JniLaunchRequest(
            deploymentPlan: plan,
            jvmArguments: arguments,
            mode: .bootstrapVersionAndHello,
            helloMessage: "FCL-CE JNI bootstrap OK",
            verifyArchiveSHA256: verifyArchiveSHA256
        )
    }

    /// 静态链路探测：只检查 ABI 布局、内置 JRE 关键 dylib 路径与参数数量；不 dlopen、不创建 JVM。
    /// 返回值 `outcome` 恒为 `.failed(.deviceVerificationRequired / .jreNotDeployed / .invalidAbiLayout)`，
    /// 绝不会更新 `lastVerifiedJniResult`。
    func probeJniChain(javaMajor: BundledJavaMajor = .default) -> JniLaunchResult {
        let plan = BundledJavaRuntimeCatalog.deploymentPlan(for: javaMajor)
        let arguments = BundledJavaRuntimeCatalog.jvmArguments(
            baseline: Self.minimalSelfCheckArguments(),
            javaHome: plan.extractedRoot.path,
            classpath: nil,
            mainClass: nil
        )
        return JvmLauncher.shared.probeChain(plan: plan, arguments: arguments)
    }

    /// 同步执行真实 JNI 自检（供设计契约兼容）；仅当 `.succeeded` 时缓存真机证据。
    func runJniSelfCheck(request: JniLaunchRequest) -> JniLaunchResult {
        let result = JvmLauncher.shared.runSelfCheck(request: request)
        cacheJniResult(result)
        Logging.structured("JNI 自检完成", fields: result.logFields())
        return result
    }

    /// 异步执行真实 JNI 自检（UI 首选，不阻塞主线程），结果在主队列回传。
    func runJniSelfCheck(
        request: JniLaunchRequest,
        completion: @escaping (JniLaunchResult) -> Void
    ) {
        JvmLauncher.shared.runSelfCheck(request: request) { [weak self] result in
            guard let self = self else { return }
            self.cacheJniResult(result)
            Logging.structured("JNI 自检完成", fields: result.logFields())
            completion(result)
        }
    }

    /// JLI 最小主类自检（v0.3.5 R2.1）：转发到 `JliLauncher.shared` 的 `JLI_Launch` 链路，
    /// 仅写结构化日志（字段含 javaMajor / outcome / returnCode），**不**更新 `lastVerifiedJniResult`，
    /// 也不改变 `start()` / `status()` / `isGameRuntimeReady()` 语义；未真机验证。
    func runJliBootstrapSelfCheck(
        javaMajor: BundledJavaMajor = .default,
        completion: @escaping (JliSelfCheckResult) -> Void
    ) {
        JliLauncher.shared.runBootstrapSelfCheck(major: javaMajor) { result in
            var fields = result.logFields()
            fields["javaMajor"] = "\(javaMajor.rawValue)"
            fields["returnCode"] = result.returnCode.map { "\($0)" } ?? "nil"
            Logging.structured("JLI 最小主类自检完成", fields: fields)
            completion(result)
        }
    }

    /// 图形桥自检（v0.3.6 R2.2）：转发到 `JliLauncher.shared.runGraphicsBridgeSelfCheck`（同一套
    /// `JLI_Launch` + 共享单 JVM 门闩），主类为 `fclce.bridge.GraphicsBridgeProbe`。
    /// 仅写结构化日志；**不**更新 `lastVerifiedJniResult`，也不改变 `start()` / `status()` /
    /// `isGameRuntimeReady()` 语义；JVM 内 native→Java 输入回环自检由探针的 `nativeInputSelfTest` 完成，
    /// Swift 侧推送接口保留未启用（JLI 同步返回前 JVM 已销毁）；未真机验证，本版仍不能进游戏。
    func runGraphicsBridgeSelfCheck(
        javaMajor: BundledJavaMajor = .default,
        completion: @escaping (JliSelfCheckResult) -> Void
    ) {
        JliLauncher.shared.runGraphicsBridgeSelfCheck(major: javaMajor) { result in
            var fields = result.logFields()
            fields["javaMajor"] = "\(javaMajor.rawValue)"
            fields["mode"] = result.mode.rawValue
            fields["returnCode"] = result.returnCode.map { "\($0)" } ?? "nil"
            Logging.structured("图形桥自检（JNI 探测 / EGL 初始化 / JVM 内输入回环自检）完成", fields: fields)
            completion(result)
        }
    }

    /// 图形桥静态探测（v0.3.6 R2.2）：对 IPA 内置的 7 个渲染库做 `dlopen → dlsym → dlclose`，
    /// 并读取 LWJGL natives 的 Mach-O 平台标记（iOS / macOS / 未知）。
    /// **注意：会 dlopen 第三方库**，调用方必须在后台队列调用；本方法自身不切队列，
    /// 不创建任何表面/GL 上下文、不调用 EGL/GL 函数、不注入游戏；未真机验证。
    func probeGraphicsBridge() -> GraphicsBridgeReport {
        return GraphicsBridgeProbe.probe(runtimeRoot: BundledJavaRuntimeCatalog.runtimeBaseURL())
    }

    /// R2.3 真实 EGL 上下文自检（后台队列）：调用 `libfclceamethyst.dylib` 的
    /// `fclce_amethyst_egl_selftest()`，真实执行
    /// `eglGetDisplay → eglInitialize → eglChooseConfig → eglCreateWindowSurface(CAMetalLayer)
    /// → eglCreateContext → eglMakeCurrent → glGetString → eglDestroy* → eglTerminate`。
    /// 返回 `FCLCE_EGL_SELFTEST_OK ...` 或 `FCLCE_EGL_SELFTEST_FAIL stage=... error=...` 单行结果；
    /// **不创建 JVM / 不占用 JvmProcessGate / 不启动游戏 / 未真机验证 / 本版仍不能进游戏**；
    /// 不改变 `start()` / `status()` / `isGameRuntimeReady()` / `lastVerifiedJniResult` 语义。
    func runR23EglSelfCheck(completion: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = NativeSurfaceRegistry.shared.eglSelfCheck()
            Logging.structured("R2.3 真实 EGL 上下文自检完成", fields: [
                "result": String(raw.prefix(600)),
                "state": "未真机验证，本版仍不能进游戏"
            ])
            DispatchQueue.main.async {
                completion(raw)
            }
        }
    }

    // MARK: - R3 真实启动链路（JLI 常驻 JVM → PojavLauncher.main）

    /// 真实进入 `JliGameLauncher` 常驻 JVM 启动链路（v0.3.7 R3 / T05）。
    /// 前置校验（JIT / 原生桥 dylib / CAMetalLayer 表面 / mmap 虚存探针）全部通过后才调用
    /// `JLI_Launch`；令牌只存在于 0600 账户文件与 `NativeLaunchArguments` 中，日志一律脱敏。
    /// - Returns: `.success(())` 仅表示「启动链路已真实进入」，**不代表游戏已跑通**；
    ///   前置失败则返回 `.failure(FclError)`；JVM 后续退出通过 `onExit` 主线程回调如实上报。
    /// 诚实边界：**未真机验证，本版仍不能进游戏**；`status()` 与 `isGameRuntimeReady()` 不变。
    @discardableResult
    func startGame(
        javaHome: String,
        arguments: NativeLaunchArguments,
        surfaceWidth: Int,
        surfaceHeight: Int,
        onExit: @escaping (Result<Int32, JliGameLaunchError>) -> Void = { _ in }
    ) -> Result<Void, FclError> {
        guard !javaHome.isEmpty, FileManager.default.fileExists(atPath: javaHome) else {
            return .failure(FclError.make(
                "R3_JAVA_HOME_MISSING",
                "未找到内置 JRE：\(javaHome)；未真机验证，本版仍不能进游戏"
            ))
        }
        guard arguments.appArguments.count >= 2 else {
            return .failure(FclError.make(
                "R3_APP_ARGS_INVALID",
                "PojavLauncher.main 需要 args[0]=username、args[1]=versionId；未真机验证，本版仍不能进游戏"
            ))
        }
        let jit = JitManager.shared.probeDetailed()
        guard jit.capability.isUsable else {
            return .failure(FclError.make(
                "R3_JIT_UNAVAILABLE",
                "\(jit.conclusion)；未真机验证，本版仍不能进游戏",
                suggestion: "请通过 TrollStore 或 AltStore+StikDebug 开启 JIT 后重试"
            ))
        }
        let bridgeStatus = NativeSurfaceRegistry.shared.load()
        guard case .loaded = bridgeStatus else {
            return .failure(FclError.make(
                "R3_BRIDGE_UNAVAILABLE",
                "\(bridgeStatus.displayText)"
            ))
        }
        guard NativeSurfaceRegistry.shared.hasCurrentSurface else {
            return .failure(FclError.make(
                "R3_SURFACE_UNREGISTERED",
                "CAMetalLayer 尚未注册到 NativeSurfaceRegistry，无法 eglCreateWindowSurface；未真机验证，本版仍不能进游戏"
            ))
        }
        let allocmemMB = Self.parseAllocMemMB(from: arguments.jvmArguments)
        guard NativeSurfaceRegistry.shared.validateVirtualMemorySpace(sizeMB: allocmemMB) else {
            return .failure(FclError.make(
                "R3_MEMORY_PROBE_FAILED",
                "连续虚存探针（\(allocmemMB)MB）未通过，拒绝静默降堆；未真机验证，本版仍不能进游戏"
            ))
        }

        var config = GameJvmConfig()
        config.javaHome = javaHome
        config.ameHome = arguments.environment["AME_HOME"] ?? Paths.applicationSupportRoot.path
        config.gameDir = arguments.environment["GAME_DIR"] ?? MinecraftDirectoryLayout.defaultLayout.minecraftRoot.path
        config.renderer = arguments.environment["FCLCE_RENDERER"] ?? "libgl4es_114.dylib"
        config.allocmemMB = allocmemMB
        config.surfaceWidth = surfaceWidth
        config.surfaceHeight = surfaceHeight
        config.classpath = arguments.classpath
        config.mainClass = "net.kdt.pojavlaunch.PojavLauncher"
        config.appArguments = arguments.appArguments
        // GameJvmConfig.assembleArguments() 已生成基础 JVM 参数，仅追加不重复的启动器参数
        // （AWT / Caciocavallo / javaagent / 诊断属性等）。
        // 对 -D<key>= 按 key 覆盖：例如 NativeLaunchArguments 显式提供的
        // -Djava.library.path=<bridgeRoot>:<nativesIOS> 必须抑制 baseline 默认项，
        // 避免 argv 中出现两条 -Djava.library.path（P2-3）。
        config.jvmArguments = {
            var baseline = config
            baseline.jvmArguments = []
            let overrideKeys = Set(arguments.jvmArguments.compactMap { arg -> String? in
                guard arg.hasPrefix("-D") else { return nil }
                return String(arg.split(separator: "=", maxSplits: 1).first ?? "")
            })
            let existing = Set(baseline.assembleArguments().filter { arg in
                guard arg.hasPrefix("-D") else { return true }
                let key = String(arg.split(separator: "=", maxSplits: 1).first ?? "")
                return !overrideKeys.contains(key)
            })
            return arguments.jvmArguments.filter { !existing.contains($0) }
        }()

        Logging.structured("R3 进入 JLI_Launch → PojavLauncher.main 启动链路", fields: [
            "javaHome": javaHome,
            "mainClass": config.mainClass,
            "appArgCount": "\(config.appArguments.count)",
            "jvmArgCount": "\(config.assembleArguments().count)",
            "surface": "\(surfaceWidth)x\(surfaceHeight)",
            "allocmemMB": "\(allocmemMB)",
            "state": "未真机验证，本版仍不能进游戏"
        ])
        JliGameLauncher.shared.launchGame(config: config) { result in
            let outcome: String
            switch result {
            case .success(let code):
                outcome = "returnCode=\(code)"
            case .failure(let error):
                outcome = "失败：\(error.reason)"
            }
            Logging.structured("R3 常驻 JVM 已返回（未调用 nativeShutdown）", fields: [
                "outcome": outcome,
                "state": "未真机验证，本版仍不能进游戏"
            ])
            onExit(result)
        }
        return .success(())
    }

    /// 协议 `start(command:environment:)` 的真实启动适配：把完整 JVM argv 解析为
    /// `NativeLaunchArguments` 后走 `startGame`，失败如实返回错误与日志。
    private func startFromCommand(
        command: [String],
        environment: [String: String]
    ) -> Result<Void, FclError> {
        var argv = command
        if let first = argv.first {
            let isWrapper = first == "java" || first == "fclce-jli-game" || first.hasSuffix("/java")
            if isWrapper { argv.removeFirst() }
        }
        let javaHome = argv.compactMap { $0.hasPrefix("-Djava.home=") ? String($0.dropFirst("-Djava.home=".count)) : nil }
            .first ?? environment["FCLCE_JAVA_HOME"]
            ?? BundledJavaRuntimeCatalog.deploymentPlan(for: .default).extractedRoot.path
        guard let mainIndex = argv.firstIndex(of: "net.kdt.pojavlaunch.PojavLauncher") else {
            return .failure(FclError.make(
                "R3_MAIN_CLASS_MISSING",
                "command 缺少主类 net.kdt.pojavlaunch.PojavLauncher；未真机验证，本版仍不能进游戏"
            ))
        }
        let jvmArgs = Array(argv[..<mainIndex])
        let appArgs = Array(argv[(mainIndex + 1)...])
        let cpIndex = jvmArgs.lastIndex(of: "-cp")
        let classpath = cpIndex.flatMap { $0 + 1 < jvmArgs.count ? jvmArgs[$0 + 1] : "" } ?? ""
        let screen = UIScreen.main.bounds.size
        let scale = UIScreen.main.scale
        let width = max(2, Int(round(screen.width * scale)))
        let height = max(2, Int(round(screen.height * scale)))
        let nativeArgs = NativeLaunchArguments(
            jvmArguments: jvmArgs,
            appArguments: appArgs,
            environment: environment,
            classpath: classpath,
            warnings: ["由 RuntimeBridge.start(command:environment:) 适配进入；未真机验证，本版仍不能进游戏"]
        )
        return startGame(
            javaHome: javaHome,
            arguments: nativeArgs,
            surfaceWidth: width - (width % 2),
            surfaceHeight: height - (height % 2)
        )
    }

    /// 从 JVM 参数中提取 -Xmx 堆上限（MB）；缺省 1024。
    private static func parseAllocMemMB(from args: [String]) -> Int {
        for arg in args {
            guard arg.hasPrefix("-Xmx"), arg.count > 4 else { continue }
            let value = arg.dropFirst(4)
            let digits = value.dropLast() // 去掉末尾 m/M
            if let mb = Int(digits), mb >= 256 { return mb }
        }
        return 1024
    }

    // MARK: - M4 / M5 代码链路静态探测

    /// M4 显示桥静态契约探测：只声明契约与所需 native 符号名，不 dlopen / dlsym / 注入。
    /// 返回的 `state` 恒为 `.contractDeclared`，`integrationStatus` 恒为 `.notIntegrated`。
    func probeM4Chain() -> DisplayBridgeProposal {
        let contract = DisplayBindingContract(
            surfaceHandle: DisplaySurfaceHandle(token: 0, layerClassName: "CAMetalLayer", isCAMetalLayer: true),
            drawableSize: CGSize(width: 0, height: 0),
            contentsScale: 1.0,
            pixelFormat: "bgra8Unorm",
            sizeSyncRequired: true,
            foregroundBackgroundLifecycleRequired: true,
            requiredNativeSymbolNames: [
                "fcl_display_attach_surface",
                "fcl_display_sync_size",
                "fcl_display_on_foreground",
                "fcl_display_on_background",
                "fcl_display_present"
            ],
            integrationStatus: .notIntegrated
        )
        let inputContract = DisplayInputForwardingContract(
            requiredNativeInputSymbols: [
                "fcl_input_inject_key",
                "fcl_input_inject_pointer",
                "fcl_input_inject_gamepad",
                "fcl_input_inject_gyroscope"
            ],
            injectionEnabled: false,
            injectionStatus: "仅契约映射，未注入游戏"
        )
        return DisplayBridgeProposal(
            state: .contractDeclared,
            contract: contract,
            inputContract: inputContract
        )
    }

    /// M5 `.minecraft` 沙盒目录布局探测：纯路径规划，不读真实 `.minecraft`。
    func probeM5Chain() -> MinecraftDirectoryLayout {
        return MinecraftDirectoryLayout.defaultLayout
    }

    // MARK: - 私有实现

    /// 最小自检 JVM 参数：复用 LaunchService 的纯函数拼装，令牌传空串。
    private static func minimalSelfCheckArguments() -> [String] {
        let profile = LauncherProfile.sample(title: "JNI自检")
        let options = LaunchOptions.standard
        return LaunchService.assembleJvmArguments(
            profile: profile,
            options: options,
            accessToken: "",
            userHome: Paths.applicationSupportRoot,
            gameDirectory: profile.runDirectory,
            nativesDirectory: Paths.applicationSupportRoot.appendingPathComponent("natives", isDirectory: true)
        )
    }

    private func cacheJniResult(_ result: JniLaunchResult) {
        jniStateLock.lock()
        if result.outcome == .succeeded {
            lastVerifiedJniResult = result
            lastJniFailure = nil
        } else {
            // 新的自检失败不得沿用旧的成功证据，避免误导为「真机已验证」。
            lastVerifiedJniResult = nil
            lastJniFailure = result.error
        }
        jniStateLock.unlock()
    }

    private func jniEvidence() -> (JniChainStatus, String?) {
        jniStateLock.lock()
        let verified = lastVerifiedJniResult
        let failure = lastJniFailure
        jniStateLock.unlock()

        if let verified = verified, verified.outcome == .succeeded {
            return (.verifiedOnDevice, verified.summary())
        }
        if let failure = failure {
            switch failure {
            case .jreNotDeployed(_), .deviceVerificationRequired(_), .customClassRequiresDevice(_), .multipleVMNotSupported:
                return (.codeReadyUnverified, failure.reason)
            default:
                return (.failedOnDevice(failure.reason), failure.reason)
            }
        }
        return (.codeReadyUnverified, "内置 JRE 已进入 JNI/JLI 自检链路（R2.1），R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（未真机验证），但表面/GL 上下文与游戏输入注入未接通，本版仍不能进游戏")
    }

    /// 聚合三路真实探测与 JNI 证据，生成能力快照。
    /// 注意：`gameplaySubsystemsReady` 恒为 false，故 `isGameRuntimeReady()` 恒为 false。
    private func buildSnapshot() -> RuntimeCapability {
        let graphicsProbe = MetalSurface.probeGraphicsCapability()
        let jitReport = JitManager.shared.probeDetailed()
        let inputSnapshot = InputBridge.shared.snapshot()
        let (jniStatus, jniDetail) = jniEvidence()
        let verified = (jniStatus == .verifiedOnDevice)
        let m4Proposal = probeM4Chain()
        let m5Layout = probeM5Chain()
        let m4Chain = RendererPolicy.shared.chain(for: .auto)
        return RuntimeCapability(
            jit: jitReport.capability.isUsable,
            graphics: graphicsProbe.pipelineAvailable,
            input: true,
            relay: false,
            jvmIntegrated: verified,
            gameplaySubsystemsReady: false,
            jniChainStatus: jniStatus,
            displayChainStatus: .codeReadyUnverified,
            minecraftChainStatus: .codeReadyUnverified,
            jitDetail: jitReport.conclusion,
            graphicsDetail: graphicsProbe.summary(),
            inputDetail: "\(inputSnapshot.summary())（仅事件分发管线与 R2.2 JVM 内 native→Java 输入回环自检，未注入游戏；Swift 侧推送本轮未启用）",
            jniDetail: jniDetail,
            displayDetail: "\(m4Proposal.summary())；转译链=\(m4Chain.summary())；渲染库已随包内置（R1），R2.2 图形桥仅做 dlopen/符号探测与 MetalANGLE EGL 初始化探测（未真机验证），未创建表面/GL 上下文、未注入游戏；内置 JRE 已进入 JNI/JLI 自检链路（R2.1，未真机验证）；M4 几何自检，非游戏画面 / 非 MC 方块；本版仍不能进游戏",
            minecraftDetail: "\(m5Layout.layoutLines().first ?? ".minecraft")；内置 JRE 已进入 JNI/JLI 自检链路（R2.1），R2.2 图形桥接入 JNI 探测/EGL 自检/JVM 内输入回环自检（未真机验证），表面/GL 上下文与输入注入未接通；代码链路已实现、未真机验证；样例数据，非真实 .minecraft；本版仍不能进游戏",
            probedAt: Date()
        )
    }
}
