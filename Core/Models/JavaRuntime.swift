import Foundation

/// Java 运行时档案（V-13）。
struct JavaRuntime: Codable, Identifiable, Hashable {
    var identifier: String
    var majorVersion: Int
    var architecture: String = "arm64"
    var installPath: String = ""
    var displayName: String = ""

    var id: String { identifier }

    /// 是否 suffices 指定版本要求（公开 Java 版本语义）。
    func satisfies(requiredMajor: Int) -> Bool {
        majorVersion >= requiredMajor
    }
}
