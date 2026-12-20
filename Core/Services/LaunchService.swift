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
    /// TODO(Batch E): 追加 libraries classpath、主类与 --username/--token 认证参数。
    func buildCommand(profile: LauncherProfile, options: LaunchOptions, accessToken: String) -> [String] {
        var parts: [String] = []
        parts.append(contentsOf: options.extraJvmArguments)
        parts.append("-Xms\(options.heapMinimumMB)m")
        parts.append("-Xmx\(options.heapMaximumMB)m")
        parts.append("-Dfclce.profile=\(profile.identifier)")
        parts.append("-Dfclce.renderer=\(options.renderer.rawValue)")
        parts.append("-Dfclce.gameDir=\(options.gameDirectoryName)")
        if !accessToken.isEmpty {
            parts.append("-Dfclce.hasToken=1")
        }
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

    /// 降级判定（L-01/L-12）：运行时未集成时恒定返回降级态，禁止静默成功。
    func isLauncherOnly() -> Bool {
        true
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
