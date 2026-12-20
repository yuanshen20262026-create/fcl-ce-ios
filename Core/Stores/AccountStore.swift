import Foundation
import Combine

/// 账户持久化仓库（A-01/A-09）。token 仅存本地 JSON，不上传。
final class AccountStore: JSONStore<Account> {
    init() {
        super.init(location: Paths.accountsIndex)
    }

    func upsert(_ account: Account) throws {
        if let index = items.firstIndex(where: { $0.identifier == account.identifier }) {
            items[index] = account
        } else {
            items.append(account)
        }
        try persist()
    }

    func list() -> [Account] { items }

    /// 取令牌（过期返回空串，调用方需触发刷新）。
    func tokenFor(id: String) -> String {
        guard let account = items.first(where: { $0.identifier == id }),
              !account.tokenIsExpired() else { return "" }
        return account.accessToken
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}
