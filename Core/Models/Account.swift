import Foundation

/// 账户凭据模型（独立设计）。
/// 注意：token 仅存本地，绝不上传；真实认证在 Batch D 接入。
struct Account: Codable, Identifiable, Hashable {
    var identifier: String
    var playerName: String
    var kind: Kind
    var accessToken: String
    var tokenExpiresAt: Date
    var authServer: String? = nil
    // Batch A 增量字段
    var skinModel: String = "steve"
    var capeHash: String? = nil
    var authServerName: String? = nil

    var id: String { identifier }

    enum Kind: String, Codable, CaseIterable, Hashable {
        case microsoft
        case offline
        case external
    }

    /// 令牌是否已过期。
    func tokenIsExpired(reference: Date = Date()) -> Bool {
        tokenExpiresAt <= reference
    }

    /// 作为 Amethyst `AME_HOME/accounts/<username>.json` 文件名的安全玩家名。
    var amethystAccountName: String {
        return AmethystAccountPayload.sanitizedUsername(playerName)
    }

    /// 写入账户文件与 JVM 参数时使用的 profileId（离线账户用零 UUID 兜底）。
    var amethystProfileId: String {
        return identifier.isEmpty ? "00000000-0000-0000-0000-000000000000" : identifier
    }
}
