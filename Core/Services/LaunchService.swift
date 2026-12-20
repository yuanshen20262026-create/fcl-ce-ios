import Foundation

/// 启动服务：拼装命令行并调用运行时桥接。
/// 当前壳层不集成 JVM/Metal/JIT，launch 返回降级提示。
final class LaunchService {
    static let shared = LaunchService()

    enum LaunchOutcome {
        case runtimeNotIntegrated
        case jitGuidanceRequired(String)
    }

    /// 构造 Java 启动参数（骨架）。
    /// TODO(T04): 追加 libraries classpath、主类、游戏目录与 --username/--token 认证参数。
    func buildCommand(profile: LauncherProfile, options: LaunchOptions, accessToken: String) -> [String] {
        var parts: [String] = []
        parts.append(contentsOf: options.extraJvmArguments)
        parts.append("-Xms\(options.heapMinimumMB)m")
        parts.append("-Xmx\(options.heapMaximumMB)m")
        parts.append("-Dfclce.profile=\(profile.identifier)")
        parts.append("-Dfclce.renderer=\(options.renderer.rawValue)")
        parts.append("-Dfclce.gameDir=\(options.gameDirectoryName)")
        _ = accessToken
        return parts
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
