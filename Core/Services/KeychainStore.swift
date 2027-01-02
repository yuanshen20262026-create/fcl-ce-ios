import Foundation
import Security

/// 账户令牌 Keychain 存取（A-09，v0.3.2；v0.4.0 增加 refresh_token 通道）。
/// - `kSecClassGenericPassword`；service 取 bundle identifier（缺省回退固定前缀
///   `com.fclce.ios.accounts`），accessToken 的 account = `account:<identifier>`，
///   refreshToken 的 account = `refresh:<identifier>`；
/// - 操作失败（如无签名环境 `errSecMissingEntitlement`）返回 false / nil，不崩溃；
///   调用方（`AccountStore`）自动回退为 JSON 明文行为并标注边界。
/// - 令牌值绝不写入任何日志。
enum KeychainStore {
    /// Bundle identifier 缺失时的固定 service 前缀。
    static let fallbackService = "com.fclce.ios.accounts"

    /// Keychain service 名：bundle identifier（缺省回退固定前缀）。
    static var service: String {
        let bundleId = Bundle.main.bundleIdentifier ?? ""
        return bundleId.isEmpty ? fallbackService : bundleId
    }

    /// accessToken 的 Keychain account 名：`account:<identifier>`。
    static func accountName(for identifier: String) -> String {
        "account:\(identifier)"
    }

    /// refreshToken 的 Keychain account 名：`refresh:<identifier>`。
    static func refreshAccountName(for identifier: String) -> String {
        "refresh:\(identifier)"
    }

    /// 写入（或更新）accessToken；成功返回 true，失败返回 false（不崩溃）。
    @discardableResult
    static func saveToken(_ token: String, for identifier: String) -> Bool {
        save(token, accountName: accountName(for: identifier))
    }

    /// 读取 accessToken；不存在或失败返回 nil（不崩溃）。
    static func loadToken(for identifier: String) -> String? {
        load(accountName: accountName(for: identifier))
    }

    /// 写入（或更新）refreshToken；成功返回 true，失败返回 false（不崩溃）。
    @discardableResult
    static func saveRefreshToken(_ token: String, for identifier: String) -> Bool {
        save(token, accountName: refreshAccountName(for: identifier))
    }

    /// 读取 refreshToken；不存在或失败返回 nil（不崩溃）。
    static func loadRefreshToken(for identifier: String) -> String? {
        load(accountName: refreshAccountName(for: identifier))
    }

    /// 删除 accessToken 与 refreshToken（不存在视为成功）；任一失败返回 false（不崩溃）。
    @discardableResult
    static func deleteToken(for identifier: String) -> Bool {
        let accessDeleted = delete(accountName: accountName(for: identifier))
        let refreshDeleted = delete(accountName: refreshAccountName(for: identifier))
        return accessDeleted && refreshDeleted
    }

    // MARK: - 私有实现（同一条 kSecClassGenericPassword 通道，仅 account 名不同）

    private static func baseQuery(accountName: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountName
        ]
    }

    @discardableResult
    private static func save(_ token: String, accountName: String) -> Bool {
        let data = Data(token.utf8)
        let query = baseQuery(accountName: accountName)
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

    private static func load(accountName: String) -> String? {
        var query = baseQuery(accountName: accountName)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data, encoding: .utf8) else {
            return nil
        }
        return token
    }

    @discardableResult
    private static func delete(accountName: String) -> Bool {
        let query = baseQuery(accountName: accountName)
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
