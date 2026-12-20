import Foundation

/// 启动器统一错误模型。
/// 约定：所有 Service 返回 Result<T, FclError>；underlying 保留原始错误对象。
struct FclError: Error, LocalizedError {
    var code: String
    var reason: String
    var underlying: Error?

    var errorDescription: String? { reason }

    static func make(_ code: String, _ reason: String, underlying: Error? = nil) -> FclError {
        FclError(code: code, reason: reason, underlying: underlying)
    }
}
