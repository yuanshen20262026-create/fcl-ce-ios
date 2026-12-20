import Foundation

/// 账户凭据模型（独立设计）。
/// 注意：token 仅存本地，绝不上传；T04 接入真实认证后再刷新。
struct Account: Codable, Identifiable, Hashable {
    var identifier: String
    var playerName: String
    var kind: Kind
    var accessToken: String
    var tokenExpiresAt: Date
    var authServer: String?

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
}
