import Foundation
import Combine

/// 账户持久化仓库（A-01/A-09）。token 仅存本地（优先 Keychain），不上传。
/// v0.3.2（A-09）：accessToken 优先写入系统 Keychain；JSON（accounts.json）中已迁移账户的
/// token 置空（不落明文）。读取时优先 Keychain，缺失则回退旧 JSON 明文并自动迁移
/// （迁移成功后重写 JSON 清掉明文）。Keychain 不可用（如无签名环境）时不崩溃，
/// 自动回退为 JSON 明文行为并保持既有调用方语义。
final class AccountStore: JSONStore<Account> {
    /// 已成功写入 Keychain 的账户标识集合（这些账户的 accessToken 不落 JSON 明文）。
    private var keychainBacked: Set<String> = []

    init() {
        super.init(location: Paths.accountsIndex)
        migrateTokensToKeychain()
    }

    func upsert(_ account: Account) throws {
        if !account.accessToken.isEmpty {
            if KeychainStore.saveToken(account.accessToken, for: account.identifier) {
                keychainBacked.insert(account.identifier)
            } else {
                // Keychain 不可用：回退 JSON 明文行为。
                keychainBacked.remove(account.identifier)
            }
        } else {
            KeychainStore.deleteToken(for: account.identifier)
            keychainBacked.remove(account.identifier)
        }
        if let index = items.firstIndex(where: { $0.identifier == account.identifier }) {
            items[index] = account
        } else {
            items.append(account)
        }
        try persist()
    }

    func list() -> [Account] { items }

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

    func remove(identifier: String) throws {
        KeychainStore.deleteToken(for: identifier)
        keychainBacked.remove(identifier)
        items.removeAll { $0.identifier == identifier }
        try persist()
    }

    // MARK: - 持久化（JSON 不含已迁移账户的明文令牌）

    override func persist() throws {
        let payload = Self.sanitizedForPersistence(items, keychainBacked: keychainBacked)
        let data = try encoder.encode(payload)
        try AtomicFile.write(data, to: location)
    }

    /// 纯函数（可离线断言）：把已迁移到 Keychain 的账户在 JSON 副本中把 accessToken 置空；
    /// 未迁移（Keychain 不可用回退）的账户保留明文，保证令牌不丢。
    static func sanitizedForPersistence(_ accounts: [Account], keychainBacked: Set<String>) -> [Account] {
        accounts.map { account in
            guard keychainBacked.contains(account.identifier) else { return account }
            var copy = account
            copy.accessToken = ""
            return copy
        }
    }

    // MARK: - 迁移

    /// 读取 JSON 后按 Keychain 优先回填令牌，并把旧 JSON 明文自动迁移进 Keychain。
    /// 迁移成功或 JSON 仍残留明文时重写 accounts.json 清掉明文；Keychain 不可用时保留明文回退。
    private func migrateTokensToKeychain() {
        guard !items.isEmpty else { return }
        var backed: Set<String> = []
        var needsRewrite = false
        for index in items.indices {
            let identifier = items[index].identifier
            let jsonToken = items[index].accessToken
            if let stored = KeychainStore.loadToken(for: identifier), !stored.isEmpty {
                if !jsonToken.isEmpty { needsRewrite = true }
                items[index].accessToken = stored
                backed.insert(identifier)
            } else if !jsonToken.isEmpty {
                if KeychainStore.saveToken(jsonToken, for: identifier) {
                    backed.insert(identifier)
                    needsRewrite = true
                    Logging.note("账户令牌已迁移到 Keychain（\(identifier)）")
                }
                // 写入失败：保持 JSON 明文回退（不加入 keychainBacked）。
            }
        }
        keychainBacked = backed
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
