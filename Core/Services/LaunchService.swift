import Foundation
import UIKit

/// M5 命令行预览结果（纯函数产物，不启动任何进程）。
/// 认证占位符一律 `<REDACTED_AT_LAUNCH>`，绝不写令牌明文；`requiresDeviceVerification` 恒 true。
struct LaunchPreview: Equatable {
    var jvmArguments: [String] = []
    var gameArguments: [String] = []
    var mainClass: String? = nil
    var classpath: ClasspathResolution? = nil
    var warnings: [String] = []
    var requiresDeviceVerification: Bool = true

    /// 人类可读摘要（明确样例预览、非真实 .minecraft、未启动游戏）。
    func summary() -> String {
        let jvmCount = jvmArguments.count
        let gameCount = gameArguments.count
        let jarCount = classpath?.jars.count ?? 0
        let nativeCount = classpath?.natives.count ?? 0
        return "jvmArgs=\(jvmCount) gameArgs=\(gameCount) mainClass=\(mainClass ?? "缺失") " +
            "jars=\(jarCount) natives=\(nativeCount) warnings=\(warnings.count) " +
            "requiresDeviceVerification=\(requiresDeviceVerification)（样例预览，非真实 .minecraft，未启动游戏）"
    }
}

/// 启动服务：拼装命令行并调用运行时桥接。
/// 当前壳层不集成 JVM/Metal/JIT，launch 返回降级提示。
final class LaunchService {
    static let shared = LaunchService()

    enum LaunchOutcome {
        case runtimeNotIntegrated
        case jitGuidanceRequired(String)
        /// R3/T05：已进入 JLI_Launch → PojavLauncher.main 真实启动链路；
        /// 仅表示链路进入，不代表真机跑通（未真机验证，本版仍不能进游戏）。
        case nativeBridgeLaunchRequested(String)
    }

    /// 沙盒原生库目录：与 Paths 各资源目录同级，不改动 Paths.swift。
    private static let nativesDirectory: URL = Paths.applicationSupportRoot
        .appendingPathComponent("natives", isDirectory: true)

    /// 构造 Java 启动参数（M3 前置：真实 JVM 系统属性确定性拼装，仍不启动任何进程）。
    /// classpath / 主类 / 认证参数依赖真机 JRE 与版本依赖闭包，属 TODO(runtime spike)，不得伪造已就绪。
    func buildCommand(profile: LauncherProfile, options: LaunchOptions, accessToken: String) -> [String] {
        return Self.assembleJvmArguments(
            profile: profile,
            options: options,
            accessToken: accessToken,
            userHome: Paths.applicationSupportRoot,
            gameDirectory: profile.runDirectory,
            nativesDirectory: Self.nativesDirectory
        )
    }

    // MARK: - 纯函数拼装规则（顺序确定、无副作用、可单测）

    /// 确定性拼装入口。固定顺序：
    /// 1) `extraJvmArguments`；2) 堆上下限；3) 沙盒系统属性；4) `-Dfclce.*` 诊断属性。
    /// 显式传入全部路径，便于单元测试固定期望输出，不依赖 FileManager 实时状态。
    static func assembleJvmArguments(
        profile: LauncherProfile,
        options: LaunchOptions,
        accessToken: String,
        userHome: URL,
        gameDirectory: URL,
        nativesDirectory: URL
    ) -> [String] {
        var parts: [String] = []
        parts.append(contentsOf: options.extraJvmArguments)
        parts.append(contentsOf: heapArguments(minimumMB: options.heapMinimumMB, maximumMB: options.heapMaximumMB))
        parts.append(contentsOf: sandboxPropertyArguments(
            userHome: userHome,
            gameDirectory: gameDirectory,
            nativesDirectory: nativesDirectory
        ))
        parts.append(contentsOf: diagnosticArguments(profile: profile, options: options, accessToken: accessToken))
        // TODO(runtime spike): 依版本依赖闭包展开 -cp 并追加主类；
        // 认证参数（--username/--token/uuid）需与所选 JRE 启动约定对齐后确定。
        return parts
    }

    /// 堆内存参数，顺序固定为 -Xms 后 -Xmx。
    static func heapArguments(minimumMB: Int, maximumMB: Int) -> [String] {
        return ["-Xms\(minimumMB)m", "-Xmx\(maximumMB)m"]
    }

    /// 沙盒系统属性：用户主目录、工作目录、原生库搜索路径，顺序固定。
    static func sandboxPropertyArguments(
        userHome: URL,
        gameDirectory: URL,
        nativesDirectory: URL
    ) -> [String] {
        return [
            "-Duser.home=\(userHome.path)",
            "-Duser.dir=\(gameDirectory.path)",
            "-Djava.library.path=\(nativesDirectory.path)"
        ]
    }

    /// 诊断属性（保留既有键名与顺序）；仅标记是否持有令牌，绝不写入令牌明文。
    static func diagnosticArguments(
        profile: LauncherProfile,
        options: LaunchOptions,
        accessToken: String
    ) -> [String] {
        var parts: [String] = [
            "-Dfclce.profile=\(profile.identifier)",
            "-Dfclce.renderer=\(options.renderer.rawValue)",
            "-Dfclce.gameDir=\(options.gameDirectoryName)"
        ]
        if !accessToken.isEmpty {
            parts.append("-Dfclce.hasToken=1")
        }
        parts.append("-Dfclce.version=\(profile.minecraftVersion)")
        parts.append("-Dfclce.authMode=\(accessToken.isEmpty ? "offline" : "online")")
        return parts
    }

    /// M5 纯函数命令行预览：在 `assembleJvmArguments` 后追加 `-cp`、主类与展开后的游戏参数。
    /// - 不读真实 `.minecraft`、不下载、不启动进程；路径全部来自注入的 `layout`。
    /// - `${auth_*}` 认证占位符一律以 `<REDACTED_AT_LAUNCH>` 占位并记 warning，绝不写 `accessToken` 明文。
    /// - 相同输入必得相同输出，排序确定性，可脱离 UI 单测。
    func previewGameCommand(
        manifest: MinecraftVersionManifest,
        layout: MinecraftDirectoryLayout,
        platform: PlatformContext,
        profile: LauncherProfile,
        options: LaunchOptions,
        accessToken: String
    ) -> LaunchPreview {
        let resolution = ClasspathBuilder.resolve(manifest: manifest, layout: layout, platform: platform)
        var warnings = resolution.warnings
        let nativesDirectory = layout.minecraftRoot.appendingPathComponent("natives", isDirectory: true)

        var jvmArguments = Self.assembleJvmArguments(
            profile: profile,
            options: options,
            accessToken: accessToken,
            userHome: layout.minecraftRoot,
            gameDirectory: layout.minecraftRoot,
            nativesDirectory: nativesDirectory
        )
        jvmArguments.append("-cp")
        jvmArguments.append(resolution.classpathString(separator: ":"))

        let mainClass: String?
        if let declared = manifest.mainClass, !declared.isEmpty {
            mainClass = declared
            jvmArguments.append(declared)
        } else {
            mainClass = nil
            warnings.append("版本 JSON 缺少 mainClass，未追加主类入口（需真机确认）")
        }

        let rawGameEntries: [ArgumentEntry]
        if let arguments = manifest.arguments, !arguments.game.isEmpty {
            rawGameEntries = arguments.game
        } else if let minecraftArguments = manifest.minecraftArguments, !minecraftArguments.isEmpty {
            rawGameEntries = minecraftArguments
                .split(whereSeparator: { $0.isWhitespace })
                .map { ArgumentEntry.single(String($0)) }
        } else {
            rawGameEntries = []
            warnings.append("版本 JSON 缺少 arguments.game 与 minecraftArguments")
        }

        let assetIndexName = manifest.assetIndex?.id ?? manifest.assets ?? "unknown"
        var gameArguments: [String] = []
        var authRedactionCount = 0
        for entry in rawGameEntries {
            switch entry {
            case .single(let text):
                gameArguments.append(Self.expandPlaceholders(
                    text,
                    manifest: manifest,
                    layout: layout,
                    resolution: resolution,
                    nativesDirectory: nativesDirectory,
                    assetIndexName: assetIndexName,
                    warnings: &warnings,
                    authRedactionCount: &authRedactionCount
                ))
            case .conditional(let rules, let values):
                if ClasspathBuilder.isRuleAllowed(rules, platform: platform, warnings: &warnings) {
                    for value in values {
                        gameArguments.append(Self.expandPlaceholders(
                            value,
                            manifest: manifest,
                            layout: layout,
                            resolution: resolution,
                            nativesDirectory: nativesDirectory,
                            assetIndexName: assetIndexName,
                            warnings: &warnings,
                            authRedactionCount: &authRedactionCount
                        ))
                    }
                }
            }
        }
        if authRedactionCount > 0 {
            warnings.append("\(authRedactionCount) 处认证占位符已替换为 <REDACTED_AT_LAUNCH>，绝不写令牌明文")
        }
        warnings.append("内置 JRE 已进入 JNI/JLI 自检链路（R2.1，未真机验证）；R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（未真机验证），但表面/GL 上下文与游戏输入注入未接通；本版仍不能进游戏")

        return LaunchPreview(
            jvmArguments: jvmArguments,
            gameArguments: gameArguments,
            mainClass: mainClass,
            classpath: resolution,
            warnings: warnings,
            requiresDeviceVerification: true
        )
    }

    /// 生成 options.txt（V-01）：按公开键名写入分辨率/全屏/渲染相关设置。
    func generateOptionsContent(_ options: LaunchOptions) -> String {
        var lines: [String] = []
        if options.resolution > 0 {
            lines.append("overrideWidth:\(options.resolution)")
            lines.append("overrideHeight:\(options.resolution)")
        }
        lines.append("fullscreen:\(options.fullscreen)")
        return lines.joined(separator: "\n") + "\n"
    }

    /// 降级判定（L-01/L-12）：委托运行时能力快照，禁止静默成功。
    /// Batch E 收口：由 RuntimeBridge.capability().isLauncherOnly() 统一裁决，
    /// 当前占位实现恒为 .launcherOnly，真机 spike 后由运行时上报真实能力位。
    func isLauncherOnly() -> Bool {
        return RuntimeBridge().capability().isLauncherOnly()
    }

    // MARK: - M5 游戏参数占位符展开（纯函数）

    /// 展开单个游戏参数中的 `${...}` 占位符；认证类占位符一律替换为 `<REDACTED_AT_LAUNCH>`。
    private static func expandPlaceholders(
        _ text: String,
        manifest: MinecraftVersionManifest,
        layout: MinecraftDirectoryLayout,
        resolution: ClasspathResolution,
        nativesDirectory: URL,
        assetIndexName: String,
        warnings: inout [String],
        authRedactionCount: inout Int
    ) -> String {
        // 使用有序数组而非字典/集合迭代，保证相同输入必得相同输出（严格确定性）。
        let nonAuthReplacements: [(String, String)] = [
            ("${game_directory}", layout.minecraftRoot.path),
            ("${assets_root}", layout.assetsDirectory.path),
            ("${assets_index_name}", assetIndexName),
            ("${version_name}", manifest.id),
            ("${version_type}", manifest.type ?? "release"),
            ("${auth_player_name}", "FCLCEPlayer"),
            ("${auth_uuid}", "00000000-0000-0000-0000-000000000000"),
            ("${user_type}", "legacy"),
            ("${resolution_width}", "1280"),
            ("${resolution_height}", "720"),
            ("${library_directory}", layout.librariesDirectory.path),
            ("${classpath}", resolution.classpathString(separator: ":")),
            ("${classpath_separator}", ":"),
            ("${natives_directory}", nativesDirectory.path),
            ("${launcher_name}", "FCL-CE"),
            ("${launcher_version}", "community-unofficial")
        ]
        let authPlaceholders: [String] = [
            "${auth_access_token}", "${auth_session}", "${auth_xuid}", "${clientid}"
        ]

        var result = text
        for (key, value) in nonAuthReplacements {
            result = result.replacingOccurrences(of: key, with: value)
        }
        for key in authPlaceholders {
            if result.contains(key) {
                result = result.replacingOccurrences(of: key, with: "<REDACTED_AT_LAUNCH>")
                authRedactionCount += 1
            }
        }
        // 未知占位符保守置空并告警，避免把不明凭据/字段透传到命令行。
        if let regex = try? NSRegularExpression(pattern: #"\$\{[a-zA-Z0-9_]+\}"#, options: []) {
            let matches = regex.matches(in: result, options: [], range: NSRange(result.startIndex..., in: result))
            for match in matches.reversed() {
                guard let range = Range(match.range, in: result) else { continue }
                let token = String(result[range])
                warnings.append("未知游戏参数占位符已置空：\(token)")
                result = result.replacingOccurrences(of: token, with: "")
            }
        }
        return result
    }

    // MARK: - R3 / T04–T05：.minecraft / 账户 / 原生启动参数协同

    /// 写 `AME_HOME/accounts/<username>.json`（权限 0600）并准备多目录软链（T04）。
    /// 令牌仅落此文件，绝不写日志；未真机验证，本版仍不能进游戏。
    @discardableResult
    func prepareAccountFile(
        payload: AmethystAccountPayload,
        layout: MinecraftDirectoryLayout = .defaultLayout
    ) throws -> URL {
        try layout.ensureMultiDirSymlink()
        let url = try layout.writeAccountFile(payload)
        Logging.structured("R3 Amethyst 账户文件已写入（0600，令牌不进日志）", fields: [
            "username": payload.username,
            "path": url.path,
            "state": "未真机验证，本版仍不能进游戏"
        ])
        return url
    }

    /// 从 AccountStore 读取所选账户并写 0600 账户文件（Keychain token 仅注入，不落日志）。
    @discardableResult
    func prepareAccountFile(
        account: Account,
        accountStore: AccountStore,
        layout: MinecraftDirectoryLayout = .defaultLayout
    ) throws -> URL {
        let payload = AuthService.shared.amethystPayload(for: account, accountStore: accountStore)
        return try prepareAccountFile(payload: payload, layout: layout)
    }

    /// 组装 `JLI_Launch` 的原生参数（T04）：`AME_HOME`/`GAME_DIR`/软链/Caciocavallo 预检/
    /// `-Dorg.lwjgl.opengl.libname=libgl4es_114.dylib`/classpath 前置两个 patched jar。
    func assembleNativeArgs(
        profile: LauncherProfile,
        options: LaunchOptions,
        layout: MinecraftDirectoryLayout = .defaultLayout,
        hasToken: Bool = false,
        screenWidth: Int = 1280,
        screenHeight: Int = 720
    ) -> NativeLaunchArguments {
        let bridgeRoot = Bundle.main.bundleURL
            .appendingPathComponent("Runtime/bridge", isDirectory: true)
        let major = BundledJavaMajor(rawValue: options.javaMajorVersion ?? 8) ?? .java8
        let javaHome = BundledJavaRuntimeCatalog.deploymentPlan(for: major).extractedRoot
        let cacio = layout.caciocavalloPreflight(
            bridgeRoot: bridgeRoot,
            javaHome: javaHome,
            javaMajor: major.rawValue
        )
        let physicalMB = Int(Double(ProcessInfo.processInfo.physicalMemory) / 1_048_576.0)
        let quarterMB = Int((Double(max(physicalMB, 2048)) * 0.25).rounded())
        let allocmem = min(options.heapMaximumMB, max(512, quarterMB))
        // PojavClassLoader 会在 Tools.launchMinecraft 中动态展开版本 jar 与 libraries；
        // 这里只追加已存在的客户端 jar 作预检，不重复拼完整 -cp 造成两套语义冲突。
        var versionEntries: [String] = []
        let clientJar = layout.versionJarURL(profile.minecraftVersion)
        if FileManager.default.fileExists(atPath: clientJar.path) {
            versionEntries.append(clientJar.path)
        }
        var args = layout.assembleNativeArgs(
            profileID: profile.identifier,
            minecraftVersion: profile.minecraftVersion,
            playerName: "FCLCEPlayer",
            javaHome: javaHome,
            bridgeRoot: bridgeRoot,
            versionClasspath: versionEntries,
            javaMajor: major.rawValue,
            renderer: "libgl4es_114.dylib",
            allocmemMB: allocmem,
            hasPatchJNAAgent: true,
            caciocavallo: cacio,
            screenWidth: screenWidth,
            screenHeight: screenHeight
        )
        args.warnings.append(hasToken
            ? "真实令牌仅注入 0600 账户文件与 JVM 参数，绝不进日志；未真机验证，本版仍不能进游戏"
            : "离线账户启动（accessToken=0）；未真机验证，本版仍不能进游戏")
        return args
    }

    /// R3 真实启动：保留既有纯函数预览路径，点击「启动」后进入
    /// `RuntimeBridge.shared.startGame` → `JliGameLauncher` → `JLI_Launch` → `PojavLauncher.main`。
    /// 能力位与启动器模式提示保持不变；**未真机验证、本版仍不能进游戏**。
    func launch(
        profileId: String,
        profiles: ProfileStore,
        options: LaunchOptions,
        accountStore: AccountStore? = nil,
        onExit: ((Result<Int32, JliGameLaunchError>) -> Void)? = nil
    ) async -> Result<LaunchOutcome, FclError> {
        guard let profile = profiles.list().first(where: { $0.identifier == profileId }) else {
            return .failure(FclError.make("PROFILE_MISSING", "找不到所选实例"))
        }
        let command = buildCommand(profile: profile, options: options, accessToken: "")
        Logging.note("已拼装命令行（预览，不含令牌）：\(command.joined(separator: " "))")

        let layout = MinecraftDirectoryLayout.defaultLayout
        let account = accountStore?.list().first
        let payload: AmethystAccountPayload
        if let account = account, let store = accountStore {
            payload = AuthService.shared.amethystPayload(for: account, accountStore: store)
        } else {
            payload = AmethystAccountPayload(
                username: "FCLCEPlayer",
                profileId: "00000000-0000-0000-0000-000000000000",
                accessToken: "0",
                clientToken: "0"
            )
        }
        do {
            _ = try prepareAccountFile(payload: payload, layout: layout)
        } catch {
            return .failure(FclError.make(
                "R3_ACCOUNT_FILE_FAILED",
                "账户文件/软链准备失败：\(error.localizedDescription)；未真机验证，本版仍不能进游戏",
                underlying: error
            ))
        }

        // v0.3.8 R4 P1（表面尺寸一致性）：surface 尺寸必须取自承载 CAMetalLayer 的子视图
        // （`NativeSurfaceRegistry.registeredSurfaceSize`，由 GameSurfaceHostingView 注册/同步），
        // 与 EGL surface / GLFW window / 手势像素同一坐标系；拿不到时才回退整屏像素并记录警告。
        let surfaceWidth: Int
        let surfaceHeight: Int
        let usedFullScreenFallback: Bool
        if let registered = NativeSurfaceRegistry.shared.registeredSurfaceSize,
           registered.width > 0, registered.height > 0 {
            surfaceWidth = registered.width - (registered.width % 2)
            surfaceHeight = registered.height - (registered.height % 2)
            usedFullScreenFallback = false
        } else {
            let screen = UIScreen.main.bounds.size
            let scale = UIScreen.main.scale
            let rawW = max(2, Int(round(screen.width * scale)))
            let rawH = max(2, Int(round(screen.height * scale)))
            surfaceWidth = rawW - (rawW % 2)
            surfaceHeight = rawH - (rawH % 2)
            usedFullScreenFallback = true
        }

        var nativeArgs = assembleNativeArgs(
            profile: profile,
            options: options,
            layout: layout,
            hasToken: account != nil,
            screenWidth: surfaceWidth,
            screenHeight: surfaceHeight
        )
        // 账户名由所选账户注入程序参数 args[0]（不进日志）。
        nativeArgs.appArguments = [payload.username, profile.minecraftVersion]
        if usedFullScreenFallback {
            nativeArgs.warnings.append(
                "未能读取承载视图表面尺寸，已回退整屏像素（EGL surface 与 GLFW window 可能尺寸不一致）；未真机验证，本版仍不能进游戏"
            )
        }

        let javaHome = nativeArgs.environment["FCLCE_JAVA_HOME"]
            ?? BundledJavaRuntimeCatalog.deploymentPlan(
                for: BundledJavaMajor(rawValue: options.javaMajorVersion ?? 8) ?? .java8
            ).extractedRoot.path

        let result = RuntimeBridge.shared.startGame(
            javaHome: javaHome,
            arguments: nativeArgs,
            surfaceWidth: surfaceWidth,
            surfaceHeight: surfaceHeight,
            onExit: onExit ?? { _ in }
        )
        switch result {
        case .success:
            return .success(.nativeBridgeLaunchRequested(
                "已进入 R3 真实启动链路（JLI_Launch → PojavLauncher.main）；未真机验证，本版仍不能进游戏"
            ))
        case .failure(let error):
            return .failure(error)
        }
    }
}
