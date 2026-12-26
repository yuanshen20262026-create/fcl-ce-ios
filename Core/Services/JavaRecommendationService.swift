import Foundation

/// 按版本 Java 要求与本机档案算推荐（V-13）。
/// v0.3.1：新增纯函数 `evaluate(targetVersion:configuredMajor:)`，
/// 供版本设置页展示推荐 Java 主版本并按已配置主版本给出满足/警告判定。
final class JavaRecommendationService {
    static let shared = JavaRecommendationService()

    /// 公开版本 → 所需 Java 主版本（独立整理的语义映射）。
    private let requirementTable: [(minVersion: String, requiredJava: Int)] = [
        ("1.21", 21),
        ("1.20.5", 21),
        ("1.20", 17),
        ("1.18", 17),
        ("1.17", 17),
        ("1.16", 8),
        ("1.13", 8)
    ]

    /// 评估结果（V-13）：纯值类型，UI 与断言共用。
    struct Evaluation: Equatable {
        var targetVersion: String
        var requiredMajor: Int
        var configuredMajor: Int?
        var isSatisfied: Bool
        var summary: String

        /// 仅在「已配置主版本且不满足」时给出警告（未配置仅展示推荐值）。
        var hasWarning: Bool { configuredMajor != nil && !isSatisfied }
    }

    /// 判定某个 Minecraft 版本需要的 Java 主版本。
    func requiredJavaMajor(for version: String) -> Int {
        for entry in requirementTable where versionHasPrefix(version, entry.minVersion) {
            return entry.requiredJava
        }
        return 8
    }

    /// 纯函数：按目标 MC 版本与已配置 Java 主版本给出推荐/满足判定（确定性）。
    func evaluate(targetVersion: String, configuredMajor: Int?) -> Evaluation {
        let required = requiredJavaMajor(for: targetVersion)
        let trimmed = targetVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayVersion = trimmed.isEmpty ? "未知版本" : trimmed
        if let configured = configuredMajor {
            let satisfied = configured >= required
            let summary = satisfied
                ? "目标 \(displayVersion) 需要 Java \(required)+，当前配置 Java \(configured)：满足要求。"
                : "目标 \(displayVersion) 需要 Java \(required)+，当前配置 Java \(configured)：不满足，请调高 Java 主版本。"
            return Evaluation(
                targetVersion: displayVersion,
                requiredMajor: required,
                configuredMajor: configured,
                isSatisfied: satisfied,
                summary: summary
            )
        }
        return Evaluation(
            targetVersion: displayVersion,
            requiredMajor: required,
            configuredMajor: nil,
            isSatisfied: false,
            summary: "目标 \(displayVersion) 建议使用 Java \(required)+；当前尚未指定 Java 主版本。"
        )
    }

    /// 从本机档案里挑出满足要求且版本最接近的运行时。
    func recommend(for version: String, available: [JavaRuntime]) -> JavaRuntime? {
        let required = requiredJavaMajor(for: version)
        let suitable = available.filter { $0.satisfies(requiredMajor: required) }
        return suitable.min { $0.majorVersion < $1.majorVersion }
    }

    private func versionHasPrefix(_ version: String, _ prefix: String) -> Bool {
        version == prefix || version.hasPrefix(prefix + ".")
    }
}
