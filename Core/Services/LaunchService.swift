import Foundation

/// 启动服务：拼装命令行并调用运行时桥接。
/// 当前壳层不集成 JVM/Metal/JIT，launch 返回降级提示。
final class LaunchService {
    static let shared = LaunchService()

    enum LaunchOutcome {
        case runtimeNotIntegrated
        case jitGuidanceRequired(String)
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

    /// 当前仅预览命令行，不执行任何游戏进程。
    func launch(
        profileId: String,
        profiles: ProfileStore,
        options: LaunchOptions
    ) async -> Result<LaunchOutcome, FclError> {
        guard let profile = profiles.list().first(where: { $0.identifier == profileId }) else {
            return .failure(FclError.make("PROFILE_MISSING", "找不到所选实例"))
        }
        let command = buildCommand(profile: profile, options: options, accessToken: "")
        Logging.note("已拼装命令行（仅预览，不会执行）：\(command.joined(separator: " "))")
        return .success(.runtimeNotIntegrated)
    }
}
