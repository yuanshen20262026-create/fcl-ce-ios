import Foundation
import Security

/// 账户令牌 Keychain 存取（A-09，v0.3.2）。
/// - `kSecClassGenericPassword`；service 取 bundle identifier（缺省回退固定前缀
///   `com.fclce.ios.accounts`），account = `account:<identifier>`；
/// - 仅存 accessToken（`Account` 模型当前没有 refreshToken 字段，预留扩展点见注释）；
/// - 操作失败（如无签名环境 `errSecMissingEntitlement`）返回 false / nil，不崩溃；
///   调用方（`AccountStore`）自动回退为 JSON 明文行为并标注边界。
enum KeychainStore {
    /// Bundle identifier 缺失时的固定 service 前缀。
    static let fallbackService = "com.fclce.ios.accounts"

    /// Keychain service 名：bundle identifier（缺省回退固定前缀）。
    static var service: String {
        let bundleId = Bundle.main.bundleIdentifier ?? ""
        return bundleId.isEmpty ? fallbackService : bundleId
    }

    /// Keychain account 名：`account:<identifier>`。
    static func accountName(for identifier: String) -> String {
        "account:\(identifier)"
    }

    /// 写入（或更新）令牌；成功返回 true，失败返回 false（不崩溃）。
    @discardableResult
    static func saveToken(_ token: String, for identifier: String) -> Bool {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountName(for: identifier)
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return true }
        guard updateStatus == errSecItemNotFound else { return false }
        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        return addStatus == errSecSuccess
    }

    /// 读取令牌；不存在或失败返回 nil（不崩溃）。
    static func loadToken(for identifier: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountName(for: identifier),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data, encoding: .utf8) else {
            return nil
        }
        return token
    }

    /// 删除令牌（不存在视为成功）；失败返回 false（不崩溃）。
    @discardableResult
    static func deleteToken(for identifier: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountName(for: identifier)
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
