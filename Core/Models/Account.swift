import Foundation

/// 账户凭据模型（独立设计）。
/// 注意：token 仅存本地（Keychain 优先），绝不上传、绝不写日志。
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

    // v0.4.0 增量字段：全部 Optional，旧 accounts.json 缺键仍可解码（合成 Codable 走 decodeIfPresent）。
    /// 微软 live refresh_token（外置账户则存与之配对的 clientToken）。
    var refreshToken: String? = nil
    /// 外置登录按账户生成的 clientToken（不再用单例常量，避免同服务器多账户串令牌）。
    var clientToken: String? = nil
    /// 本地皮肤文件名（`skins/<identifier>.png`，仅记录文件名，不存绝对路径）。
    var skinFile: String? = nil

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

    /// 账户卡片副标题：微软 / 离线 / 外置服务器名。
    var kindDisplayName: String {
        switch kind {
        case .microsoft:
            return "微软账户"
        case .offline:
            return "离线账户"
        case .external:
            let name = authServerName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return name.isEmpty ? "外置账户" : name
        }
    }

    /// 头像兜底首字符（无本地皮肤时显示）。
    var avatarInitial: String {
        let trimmed = playerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "?" }
        return String(first).uppercased()
    }

    /// 账户类型对应图标（SF Symbols，iOS 15 可用）。
    var kindIconName: String {
        switch kind {
        case .microsoft: return "person.badge.key"
        case .offline: return "person.crop.circle"
        case .external: return "server.rack"
        }
    }
}
