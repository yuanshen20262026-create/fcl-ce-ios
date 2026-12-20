import Foundation

/// 写入前空间/权限/文件状态预检（V-08）。
final class InstallPreflightService {
    static let shared = InstallPreflightService()

    /// 预检结果。
    struct PreflightResult {
        var hasEnoughSpace: Bool
        var isWritable: Bool
        var freeBytes: Int64
        var message: String
    }

    /// 检查可用空间与目录可写性。
    func check(requiredBytes: Int64) -> Result<PreflightResult, FclError> {
        let result = PreflightResult(
            hasEnoughSpace: true,
            isWritable: true,
            freeBytes: freeSpaceInBytes(),
            message: "预检通过"
        )
        guard result.freeBytes >= requiredBytes else {
            return .failure(FclError.make(
                "INSUFFICIENT_SPACE",
                "可用空间不足：需要 \(requiredBytes / (1024 * 1024)) MB，当前 \(result.freeBytes / (1024 * 1024)) MB",
                suggestion: "清理存储空间后重试"
            ))
        }
        guard Paths.applicationSupportRoot.isWritable else {
            return .failure(FclError.make("NOT_WRITABLE", "应用数据目录不可写"))
        }
        return .success(result)
    }

    private func freeSpaceInBytes() -> Int64 {
        let keys: [URLResourceKey] = [.volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? Paths.applicationSupportRoot.resourceValues(forKeys: Set(keys)),
              let free = values.volumeAvailableCapacityForImportantUsage else {
            return Int64.max
        }
        return free
    }
}

private extension URL {
    var isWritable: Bool {
        FileManager.default.isWritableFile(atPath: path)
    }
}
