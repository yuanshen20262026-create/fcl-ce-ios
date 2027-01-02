import Foundation
import Combine

/// 账户持久化仓库（A-01/A-09；v0.4.0 双令牌）。
/// token 仅存本地（优先 Keychain），不上传。
/// v0.3.2（A-09）：accessToken 优先写入系统 Keychain；JSON（accounts.json）中已迁移账户的
/// token 置空（不落明文）。读取时优先 Keychain，缺失则回退旧 JSON 明文并自动迁移
/// （迁移成功后重写 JSON 清掉明文）。Keychain 不可用（如无签名环境）时不崩溃，
/// 自动回退为 JSON 明文行为并保持既有调用方语义。
/// v0.4.0：新增 refreshToken 通道（`refresh:<identifier>`），accessToken 与 refreshToken
/// 分别记录迁移状态，任一未迁移时该字段保留 JSON 明文（不丢令牌）。
final class AccountStore: JSONStore<Account> {
    /// accessToken 已成功写入 Keychain 的账户标识集合（这些账户的 accessToken 不落 JSON 明文）。
    private var accessBacked: Set<String> = []
    /// refreshToken 已成功写入 Keychain 的账户标识集合。
    private var refreshBacked: Set<String> = []

    init() {
        super.init(location: Paths.accountsIndex)
        migrateTokensToKeychain()
    }

    func upsert(_ account: Account) throws {
        let identifier = account.identifier
        if !account.accessToken.isEmpty {
            if KeychainStore.saveToken(account.accessToken, for: identifier) {
                accessBacked.insert(identifier)
            } else {
                // Keychain 不可用：回退 JSON 明文行为。
                accessBacked.remove(identifier)
            }
        } else {
            KeychainStore.deleteToken(for: identifier)
            accessBacked.remove(identifier)
            refreshBacked.remove(identifier)
        }
        if let refresh = account.refreshToken, !refresh.isEmpty {
            if KeychainStore.saveRefreshToken(refresh, for: identifier) {
                refreshBacked.insert(identifier)
            } else {
                refreshBacked.remove(identifier)
            }
        } else {
            // 无刷新凭据：不再写空串进 Keychain（读取端会把空串视为缺失）。
            refreshBacked.remove(identifier)
        }
        if let index = items.firstIndex(where: { $0.identifier == identifier }) {
            items[index] = account
        } else {
            items.append(account)
        }
        try persist()
    }

    func list() -> [Account] { items }

    /// 按标识取账户。
    func account(for identifier: String) -> Account? {
        items.first(where: { $0.identifier == identifier })
    }

    /// 改名（只改 `playerName`，凭据不动）。
    func rename(id: String, to newName: String) throws {
        guard let index = items.firstIndex(where: { $0.identifier == id }) else {
            throw FclError.make("ACCOUNT_NOT_FOUND", "未找到该账户")
        }
        items[index].playerName = newName
        try persist()
    }

    /// 取令牌（过期返回空串，调用方需触发刷新）。
    /// 优先读 Keychain；Keychain 无值或读取失败时回退内存中的 JSON 明文值。
    func tokenFor(id: String) -> String {
        guard let account = items.first(where: { $0.identifier == id }),
              !account.tokenIsExpired() else { return "" }
        if let stored = KeychainStore.loadToken(for: id), !stored.isEmpty {
            return stored
        }
        return account.accessToken
    }

    /// 取原始 accessToken（**不做过期判定**，供刷新链路把旧令牌交给服务端换取新令牌）。
    func storedTokenFor(id: String) -> String {
        if let stored = KeychainStore.loadToken(for: id), !stored.isEmpty {
            return stored
        }
        return items.first(where: { $0.identifier == id })?.accessToken ?? ""
    }

    /// 取刷新凭据（不做过期判定：刷新凭据本身没有本地过期时间）。
    /// 优先读 Keychain，其次回退账户对象里的值。
    func refreshTokenFor(id: String) -> String? {
        if let stored = KeychainStore.loadRefreshToken(for: id), !stored.isEmpty {
            return stored
        }
        guard let account = items.first(where: { $0.identifier == id }) else { return nil }
        guard let token = account.refreshToken, !token.isEmpty else { return nil }
        return token
    }

    func remove(identifier: String) throws {
        KeychainStore.deleteToken(for: identifier)
        accessBacked.remove(identifier)
        refreshBacked.remove(identifier)
        items.removeAll { $0.identifier == identifier }
        try persist()
    }

    // MARK: - 持久化（JSON 不含已迁移账户的明文令牌）

    override func persist() throws {
        let payload = Self.sanitizedForPersistence(
            items,
            accessBacked: accessBacked,
            refreshBacked: refreshBacked
        )
        let data = try encoder.encode(payload)
        try AtomicFile.write(data, to: location)
    }

    /// 纯函数（可离线断言）：把已迁移到 Keychain 的账户在 JSON 副本中把令牌置空；
    /// 未迁移（Keychain 不可用回退）的账户保留明文，保证令牌不丢。
    /// 双参数版本：可分别表达 accessToken 与 refreshToken 的迁移状态。
    static func sanitizedForPersistence(
        _ accounts: [Account],
        accessBacked: Set<String>,
        refreshBacked: Set<String>
    ) -> [Account] {
        accounts.map { account in
            var copy = account
            if accessBacked.contains(account.identifier) {
                copy.accessToken = ""
            }
            if refreshBacked.contains(account.identifier) {
                copy.refreshToken = nil
            }
            return copy
        }
    }

    /// 兼容既有调用点（单个集合同时代表两条令牌均已迁移）。
    static func sanitizedForPersistence(_ accounts: [Account], keychainBacked: Set<String>) -> [Account] {
        sanitizedForPersistence(accounts, accessBacked: keychainBacked, refreshBacked: keychainBacked)
    }

    // MARK: - 迁移

    /// 读取 JSON 后按 Keychain 优先回填令牌，并把旧 JSON 明文自动迁移进 Keychain。
    /// 迁移成功或 JSON 仍残留明文时重写 accounts.json 清掉明文；Keychain 不可用时保留明文回退。
    private func migrateTokensToKeychain() {
        guard !items.isEmpty else { return }
        var backedAccess: Set<String> = []
        var backedRefresh: Set<String> = []
        var needsRewrite = false
        for index in items.indices {
            let identifier = items[index].identifier
            let jsonToken = items[index].accessToken
            if let stored = KeychainStore.loadToken(for: identifier), !stored.isEmpty {
                if !jsonToken.isEmpty { needsRewrite = true }
                items[index].accessToken = stored
                backedAccess.insert(identifier)
            } else if !jsonToken.isEmpty {
                if KeychainStore.saveToken(jsonToken, for: identifier) {
                    backedAccess.insert(identifier)
                    needsRewrite = true
                    Logging.note("账户令牌已迁移到 Keychain（\(identifier)）")
                }
                // 写入失败：保持 JSON 明文回退（不加入 accessBacked）。
            }
            let jsonRefresh = items[index].refreshToken ?? ""
            if let storedRefresh = KeychainStore.loadRefreshToken(for: identifier), !storedRefresh.isEmpty {
                if !jsonRefresh.isEmpty { needsRewrite = true }
                items[index].refreshToken = storedRefresh
                backedRefresh.insert(identifier)
            } else if !jsonRefresh.isEmpty {
                if KeychainStore.saveRefreshToken(jsonRefresh, for: identifier) {
                    backedRefresh.insert(identifier)
                    needsRewrite = true
                    Logging.note("账户刷新凭据已迁移到 Keychain（\(identifier)）")
                }
            }
        }
        accessBacked = backedAccess
        refreshBacked = backedRefresh
        if needsRewrite {
            do {
                try persist()
                Logging.note("accounts.json 已重写：已迁移账户的令牌不再落明文")
            } catch {
                Logging.error("重写 accounts.json 失败：\(error.localizedDescription)")
            }
        }
    }
}
