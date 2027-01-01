import Foundation
import Darwin

/// 常驻 JVM 启动配置（v0.3.7 R2.3 / T03；由 Swift 传入，不依赖 Amethyst PLProfiles）。
struct GameJvmConfig {
    var javaHome: String = ""
    var ameHome: String = Paths.applicationSupportRoot.path
    var gameDir: String = ""
    var renderer: String = "libgl4es_114.dylib"
    var allocmemMB: Int = 1024
    var surfaceWidth: Int = 0
    var surfaceHeight: Int = 0
    /// JVM 选项（不含令牌明文；令牌仅在真实启动参数注入时由调用方按 0600 传递）。
    var jvmArguments: [String] = []
    var classpath: String = ""
    var mainClass: String = "net.kdt.pojavlaunch.PojavLauncher"
    var appArguments: [String] = []

    /// 组装完整 argv（不含 argv[0]）。
    func assembleArguments() -> [String] {
        var args: [String] = []
        // 与 BundledJavaRuntime.jliLaunchArguments / JliLauncher 的 R2.1/R2.2 已验证路径对齐。
        args.append("-Djava.home=\(javaHome)")
        args.append("-XstartOnFirstThread")
        args.append("-Xms128M")
        args.append("-Xmx\(allocmemMB)M")
        args.append("-Djava.library.path=\(ameHome)/natives-ios")
        args.append("-Duser.home=\(ameHome)")
        if !gameDir.isEmpty {
            args.append("-Duser.dir=\(gameDir)")
        }
        args.append("-Dorg.lwjgl.glfw.checkThread0=false")
        args.append("-Dorg.lwjgl.system.allocator=system")
        args.append("-Dlog4j2.formatMsgNoLookups=true")
        args.append("-Dorg.lwjgl.opengl.libname=\(renderer)")
        args.append("-XX:+UnlockExperimentalVMOptions")
        args.append("-XX:+DisablePrimordialThreadGuardPages")
        args.append("-XX:-UseCompressedClassPointers")
        args.append("-Dfml.earlyprogresswindow=false")
        args.append(contentsOf: jvmArguments.filter { !$0.isEmpty })
        if !classpath.isEmpty {
            args.append("-cp")
            args.append(classpath)
        }
        if !mainClass.isEmpty {
            args.append(mainClass)
            args.append(contentsOf: appArguments)
        }
        // v0.3.8 R4 P2-2：同名 -Dkey 去重（保留最后一次出现，arguments 覆盖 baseline），
        // 避免 argv 出现两条 -Djava.library.path（JVM 靠 last-wins 生效，语义不清）。
        var deduped: [String] = []
        var propertyIndex: [String: Int] = [:]
        for arg in args {
            if arg.hasPrefix("-D"), let equalsIndex = arg.firstIndex(of: "=") {
                let key = String(arg[arg.startIndex..<equalsIndex])
                if let existingIndex = propertyIndex[key] {
                    deduped[existingIndex] = arg
                    continue
                }
                propertyIndex[key] = deduped.count
                deduped.append(arg)
            } else {
                deduped.append(arg)
            }
        }
        return deduped
    }
}

/// 常驻 JVM 启动错误（诚实说明阶段与「未真机验证 / 本版仍不能进游戏」）。
enum JliGameLaunchError: LocalizedError, Equatable {
    case gateReserved
    case invalidConfiguration(String)
    case environmentPreparationFailed
    case libjliFailed(JliLaunchError)
    case runtimeExited(Int32)

    var reason: String {
        switch self {
        case .gateReserved:
            return "单进程仅支持一个 JVM：JvmProcessGate 已被占用（JNI/JLI 自检或常驻 JVM 已在运行），拒绝重复启动；未真机验证，本版仍不能进游戏"
        case .invalidConfiguration(let detail):
            return "常驻 JVM 配置校验失败：\(detail)；未真机验证，本版仍不能进游戏"
        case .environmentPreparationFailed:
            return "Amethyst 原生桥环境准备失败（fclce_amethyst_prepare_jvm_env 返回 false）；未真机验证，本版仍不能进游戏"
        case .libjliFailed(let error):
            return "libjli 加载失败：\(error.reason)；未真机验证，本版仍不能进游戏"
        case .runtimeExited(let code):
            return "常驻 JVM 的 JLI_Launch 已返回，退出码 \(code)；未真机验证，本版仍不能进游戏"
        }
    }

    var errorDescription: String? { return reason }
}

/// 常驻 JVM 启动器（v0.3.7 R2.3 / T03）：
/// 复用 `JliSymbolTable`（14 参数 JLI_Launch）与 `JvmProcessGate`，
/// 在专用后台线程阻塞调用 JLI_Launch，使 JVM 在游戏期间存活；
/// **不调用 NativeBridge.nativeShutdown()**，stdout/stderr 持久重定向到 0600 脱敏 latestlog.txt。
/// R2.3 阶段本启动器仅完成基础设施与自检代码路径，未接入「启动游戏」按钮；
/// 未真机验证，本版仍不能进游戏。
final class JliGameLauncher {
    static let shared = JliGameLauncher()

    private let lock = NSLock()
    private var activeThread: Thread? = nil
    private var activeLogPipe: RedactedLogPipe? = nil
    private var isRunning: Bool = false

    private init() {}

    /// 当前是否已有常驻 JVM 线程在运行。
    var isGameJvmRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isRunning
    }

    /// 启动常驻 JVM（异步返回；JLI_Launch 在后台线程阻塞运行至 JVM 退出）。
    /// - Parameters:
    ///   - config: 由 LaunchService / 自检构造的启动配置。
    ///   - completion: 主线程回调，如实返回 JLI_Launch 的退出码或失败原因。
    func launchGame(
        config: GameJvmConfig,
        completion: @escaping (Result<Int32, JliGameLaunchError>) -> Void
    ) {
        // 门闩是「一次占位、失败不重置」：必须在全部前置校验与资源分配成功之后、
        // 启动 JVM 线程之前才占位，避免配置错误永久毒化进程的 JNI/JLI 自检链路。
        guard !config.javaHome.isEmpty, !config.ameHome.isEmpty else {
            DispatchQueue.main.async {
                completion(.failure(.invalidConfiguration("javaHome / ameHome 不能为空")))
            }
            return
        }
        // v0.3.8 R4 P1-1：Java 端 Tools.DIR_BUNDLE = getenv("BUNDLE_PATH")，未 setenv 时为空，
        // 会让 1.16.5 的 log4j 配置路径变成 "null/log4j-rce-patch-1.12.xml"。
        // NativeLaunchArguments.environment 里的 BUNDLE_PATH 从未写入进程环境，这里显式注入。
        setenv("BUNDLE_PATH", Bundle.main.bundlePath, 1)
        guard NativeSurfaceRegistry.shared.prepareJvmEnvironment(
            javaHome: config.javaHome,
            ameHome: config.ameHome,
            gameDir: config.gameDir,
            renderer: config.renderer,
            width: config.surfaceWidth,
            height: config.surfaceHeight
        ) else {
            DispatchQueue.main.async { completion(.failure(.environmentPreparationFailed)) }
            return
        }

        let javaHomeURL = URL(fileURLWithPath: config.javaHome, isDirectory: true)
        let libjli8 = javaHomeURL.appendingPathComponent("lib/jli/libjli.dylib").path
        let libjli11 = javaHomeURL.appendingPathComponent("lib/libjli.dylib").path
        let libjliPath = FileManager.default.fileExists(atPath: libjli8) ? libjli8 : libjli11
        let opened = JliSymbolTable.open(libjliPath: libjliPath)
        let table: JliSymbolTable
        switch opened {
        case .failure(let error):
            DispatchQueue.main.async { completion(.failure(.libjliFailed(error))) }
            return
        case .success(let symbolTable):
            table = symbolTable
        }
        guard let launchFunction = table.launchFunction() else {
            DispatchQueue.main.async {
                completion(.failure(.libjliFailed(.symbolNotFound("JLI_Launch（函数指针为空）"))))
            }
            return
        }

        let arguments = ["fclce-jli-game"] + config.assembleArguments()
        var cArguments: [UnsafeMutablePointer<CChar>?] = []
        for argument in arguments {
            guard let duplicated = argument.withCString({ strdup($0) }) else {
                for pointer in cArguments { if let pointer = pointer { free(pointer) } }
                DispatchQueue.main.async {
                    completion(.failure(.invalidConfiguration("argv 分配失败：\(argument.prefix(64))")))
                }
                return
            }
            cArguments.append(duplicated)
        }
        let argvBuffer = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: cArguments.count + 1)
        for (index, pointer) in cArguments.enumerated() { argvBuffer[index] = pointer }
        argvBuffer[cArguments.count] = nil

        guard let fullVersion = strdup("1.8.0-internal"),
              let dotVersion = strdup("1.8"),
              let programName = strdup("java"),
              let launcherName = strdup("openjdk") else {
            argvBuffer.deallocate()
            for pointer in cArguments { if let pointer = pointer { free(pointer) } }
            DispatchQueue.main.async {
                completion(.failure(.invalidConfiguration("JLI 版本文本分配失败")))
            }
            return
        }

        // 持久脱敏日志（0600）：重定向 stdout/stderr 到管道，不恢复 fd。
        let logURL = URL(fileURLWithPath: config.ameHome, isDirectory: true)
            .appendingPathComponent("latestlog.txt")
        guard let logPipe = RedactedLogPipe(logURL: logURL) else {
            argvBuffer.deallocate()
            for pointer in cArguments { if let pointer = pointer { free(pointer) } }
            free(fullVersion); free(dotVersion); free(programName); free(launcherName)
            DispatchQueue.main.async {
                completion(.failure(.invalidConfiguration("无法创建持久脱敏日志 \(logURL.path)")))
            }
            return
        }
        logPipe.redirectStandardStreams()

        // 全部校验、argv/版本文本与脱敏日志管道就绪后，才原子占位一次性 JVM 门闩。
        guard JvmProcessGate.shared.tryReserveVM() else {
            argvBuffer.deallocate()
            for pointer in cArguments { if let pointer = pointer { free(pointer) } }
            free(fullVersion); free(dotVersion); free(programName); free(launcherName)
            DispatchQueue.main.async { completion(.failure(.gateReserved)) }
            return
        }

        _ = signal(SIGSEGV, SIG_DFL)
        _ = signal(SIGBUS, SIG_DFL)
        _ = signal(SIGPIPE, SIG_DFL)
        _ = signal(SIGILL, SIG_DFL)
        _ = signal(SIGFPE, SIG_DFL)

        let thread = Thread {
            let returnCode = launchFunction(
                Int32(cArguments.count),
                argvBuffer,
                0, nil,
                0, nil,
                UnsafePointer(fullVersion),
                UnsafePointer(dotVersion),
                UnsafePointer(programName),
                UnsafePointer(launcherName),
                0, 0, 0, 0
            )
            fflush(nil)
            argvBuffer.deallocate()
            for pointer in cArguments { if let pointer = pointer { free(pointer) } }
            free(fullVersion); free(dotVersion); free(programName); free(launcherName)

            self.lock.lock()
            self.isRunning = false
            self.activeThread = nil
            self.activeLogPipe = nil
            self.lock.unlock()

            LogStructured("常驻 JVM JLI_Launch 已返回（不调用 nativeShutdown）", fields: [
                "returnCode": "\(returnCode)",
                "state": "未真机验证，本版仍不能进游戏"
            ])
            DispatchQueue.main.async {
                completion(returnCode == 0 ? .success(0) : .failure(.runtimeExited(returnCode)))
            }
        }
        thread.name = "com.fclce.ios.jli-game-vm"
        thread.qualityOfService = .userInitiated

        self.lock.lock()
        self.activeThread = thread
        self.activeLogPipe = logPipe
        self.isRunning = true
        self.lock.unlock()

        Logging.structured("启动常驻 JVM 后台线程（14 参数 JLI_Launch）", fields: [
            "libjli": libjliPath,
            "argvCount": "\(arguments.count)",
            "log": logURL.path,
            "state": "未真机验证，本版仍不能进游戏"
        ])
        thread.start()
    }

    /// 协作式停止请求：仅记录意图，不强制杀线程、不调用 nativeShutdown。
    /// JVM 生命周期由 Java 侧退出决定（R3 完成后再接入 UI 退出流程）。
    func terminate() {
        lock.lock()
        let running = isRunning
        lock.unlock()
        Logging.note("JliGameLauncher.terminate() 协作请求（running=\(running)）；不调用 nativeShutdown；未真机验证，本版仍不能进游戏")
    }
}

// MARK: - 持久脱敏 stdout/stderr 管道

/// 把 JVM 的 stdout/stderr 逐行脱敏后追加写入 0600 的 latestlog.txt；
/// 不恢复原 fd（JVM 存活期间日志持续可写），并过滤 Session ID / accessToken。
private final class RedactedLogPipe {
    private let readFD: Int32
    private let logFD: Int32
    private let readerThread: Thread

    init?(logURL: URL) {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return nil }
        let logFD = logURL.path.withCString {
            open($0, O_WRONLY | O_CREAT | O_APPEND, mode_t(0o600))
        }
        guard logFD >= 0 else {
            close(fds[0]); close(fds[1])
            return nil
        }
        self.readFD = fds[0]
        self.logFD = logFD
        let writer = fds[1]
        let thread = Thread { [readFD, logFD] in
            Self.pump(readFD: readFD, logFD: logFD)
        }
        thread.name = "com.fclce.ios.jli-game-log"
        self.readerThread = thread
        _ = dup2(writer, STDOUT_FILENO)
        _ = dup2(writer, STDERR_FILENO)
        close(writer)
        thread.start()
    }

    func redirectStandardStreams() {
        // 管道 dup2 已在 init 完成；本方法保留为显式生命周期锚点。
        setvbuf(stdout, nil, _IONBF, 0)
        setvbuf(stderr, nil, _IONBF, 0)
    }

    deinit {
        // 不关闭 logFD / readFD，保证 JVM 残留线程写日志不触发 SIGPIPE。
    }

    private static func pump(readFD: Int32, logFD: Int32) {
        var buffer = [UInt8](repeating: 0, count: 4096)
        var pending = Data()
        while true {
            let count = buffer.withUnsafeMutableBytes { read(readFD, $0.baseAddress, $0.count) }
            if count <= 0 { break }
            pending.append(buffer, count: count)
            while let newline = pending.firstIndex(of: 0x0A) {
                var line = Data(pending[..<newline])
                pending.removeSubrange(...newline)
                line.append(0x0A)
                writeLine(line, to: logFD)
            }
        }
        if !pending.isEmpty {
            writeLine(pending, to: logFD)
        }
    }

    private static func writeLine(_ data: Data, to fd: Int32) {
        guard let raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return }
        var clean = Redaction.sanitize(raw)
        clean = clean.replacingOccurrences(
            of: #"(?i)(Session ID is|Session ID:)\s+\S+"#,
            with: "$1 [已脱敏]",
            options: .regularExpression
        )
        clean = clean.replacingOccurrences(
            of: #"(?i)(--accessToken\s+)\S+"#,
            with: "$1[已脱敏]",
            options: .regularExpression
        )
        clean.withCString { cString in
            _ = write(fd, cString, strlen(cString))
        }
    }
}

/// 与现有 Logging.structured 一致的轻量日志入口（T03 新增）。
private func LogStructured(_ message: String, fields: [String: String]) {
    Logging.structured(message, fields: fields)
}
