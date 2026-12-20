import Foundation

/// 按版本 Java 要求与本机档案算推荐（V-13）。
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

    /// 判定某个 Minecraft 版本需要的 Java 主版本。
    func requiredJavaMajor(for version: String) -> Int {
        for entry in requirementTable where versionHasPrefix(version, entry.minVersion) {
            return entry.requiredJava
        }
        return 8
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
