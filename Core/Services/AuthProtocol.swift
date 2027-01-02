import Foundation

/// 认证协议错误（纯值类型，零网络 / 零 UI 依赖）。
/// 说明：本文件属于 CI `swiftc` 白名单里的「纯 Foundation 文件」，不能引用工程内其它类型，
/// 因此协议层用自带的 `AuthProtocolError` 表达失败；网络编排层（`MicrosoftAuthService` /
/// `YggdrasilAuthService`）再把它转成 `FclError`（错误码 / 中文原因 / 建议逐字保留）。
struct AuthProtocolError: Error, Equatable {
    /// 全大写下划线错误码。
    var code: String
    /// 中文原因（用户可读）。
    var reason: String
    /// 用户可执行建议。
    var suggestion: String? = nil
    /// 是否属于用户可取消的场景。
    var isCancellable: Bool = false
}

/// 外置登录角色（纯值类型，避免协议层依赖服务层的 `GameProfile`）。
struct YggdrasilProfile: Equatable, Hashable, Identifiable {
    var identifier: String
    var name: String
    var id: String { identifier }
}

/// 外置登录成功响应（含真令牌与角色列表）。
struct YggdrasilAuthOutcome: Equatable {
    var accessToken: String
    var clientToken: String
    var availableProfiles: [YggdrasilProfile]
    var selectedProfile: YggdrasilProfile?
}

/// 外置刷新 / 校验后的会话。
struct YggdrasilSession: Equatable {
    var accessToken: String
    var clientToken: String
}

/// 微软登录阶段（与安卓 `STAGE_*` 语义一致，各阶段一条中文进度文案）。
enum MicrosoftAuthStage: String, CaseIterable {
    case deviceCode
    case tokenPoll
    case xbox
    case xsts
    case minecraft
    case ownership
    case profile
    case refresh

    /// 进度文案。
    var label: String {
        switch self {
        case .deviceCode: return "正在请求设备验证码…"
        case .tokenPoll: return "等待浏览器确认…"
        case .xbox: return "正在验证 Xbox 账号…"
        case .xsts: return "正在授权 XSTS…"
        case .minecraft: return "正在登录 Minecraft…"
        case .ownership: return "正在校验是否拥有游戏…"
        case .profile: return "正在读取游戏档案…"
        case .refresh: return "正在刷新令牌…"
        }
    }
}

/// 设备码会话。`deviceCode` 只用于轮询，绝不显示、绝不写日志。
struct MicrosoftDeviceCodeSession: Equatable {
    var userCode: String
    var deviceCode: String
    var verificationUri: String
    var interval: TimeInterval
    var expiresAt: Date
    var instruction: String?
}

/// 微软 live 令牌对（access_token + refresh_token）。
struct MicrosoftLiveTokenPair: Equatable {
    var liveAccessToken: String
    var liveRefreshToken: String
}

/// 交换链完整结果（可直接落成 `Account`，不含任何日志用途）。
struct MicrosoftExchangeResult: Equatable {
    var mcAccessToken: String
    var tokenType: String
    var expiresAt: Date
    var profileUUID: String
    var profileName: String
    var liveRefreshToken: String
}

/// Xbox Live / XSTS 授权结果。
struct XboxAuthOutcome: Equatable {
    var token: String
    var userHash: String
}

/// 设备码轮询单次结果。
enum TokenPollOutcome: Equatable {
    case pending
    case slowDown
    case token(MicrosoftLiveTokenPair)
    case failure(AuthProtocolError)
}

/// 微软正版 + 外置登录的纯协议层：端点常量、请求体构造、响应解析、错误映射。
/// 零网络、零 UI、零跨文件依赖，可在 Linux 上被 `swiftc` 直接编译并断言。
enum AuthProtocol {
    // MARK: - 端点常量（只含地址，不含任何凭据）

    static let deviceCodeEndpoint = "https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode"
    static let tokenEndpoint = "https://login.microsoftonline.com/consumers/oauth2/v2.0/token"
    static let xboxLiveEndpoint = "https://user.auth.xboxlive.com/user/authenticate"
    static let xstsEndpoint = "https://xsts.auth.xboxlive.com/xsts/authorize"
    static let minecraftLoginEndpoint = "https://api.minecraftservices.com/authentication/login_with_xbox"
    static let entitlementsEndpoint = "https://api.minecraftservices.com/entitlements/mcstore"
    static let profileEndpoint = "https://api.minecraftservices.com/minecraft/profile"

    /// 设备码流程申请的 scope。
    static let deviceCodeScope = "XboxLive.signin offline_access"
    /// 设备码授权类型。
    static let deviceCodeGrantType = "urn:ietf:params:oauth:grant-type:device_code"
    /// 设备码缺省轮询间隔（秒）。
    static let defaultPollInterval: TimeInterval = 5
    /// 设备码缺省有效期（秒）。
    static let defaultDeviceCodeLifetime: TimeInterval = 900
    /// `slow_down` 时的间隔增量（秒）。
    static let slowDownIncrement: TimeInterval = 5
    /// 轮询间隔上限（秒），避免异常响应把间隔拉到不可用。
    static let maximumPollInterval: TimeInterval = 60

    // MARK: - 微软：请求体构造

    /// 设备码请求表单。
    static func deviceCodeBody(clientId: String) -> [String: String] {
        [
            "client_id": clientId,
            "scope": deviceCodeScope
        ]
    }

    /// 轮询令牌请求表单（device_code 授权类型）。
    static func deviceCodeTokenBody(clientId: String, deviceCode: String) -> [String: String] {
        [
            "grant_type": deviceCodeGrantType,
            "client_id": clientId,
            "device_code": deviceCode
        ]
    }

    /// 刷新令牌请求表单（refresh_token 授权类型）。
    static func refreshTokenBody(clientId: String, refreshToken: String) -> [String: String] {
        [
            "grant_type": "refresh_token",
            "client_id": clientId,
            "refresh_token": refreshToken
        ]
    }

    /// Xbox Live 用户授权请求体（RpsTicket 必须带 `d=` 前缀）。
    static func xboxLiveBody(liveAccessToken: String) -> [String: Any] {
        [
            "Properties": [
                "AuthMethod": "RPS",
                "SiteName": "user.auth.xboxlive.com",
                "RpsTicket": "d=\(liveAccessToken)"
            ],
            "RelyingParty": "http://auth.xboxlive.com",
            "TokenType": "JWT"
        ]
    }

    /// XSTS 授权请求体（RETAIL 沙箱 + Minecraft 服务依赖方）。
    static func xstsBody(xboxToken: String) -> [String: Any] {
        [
            "Properties": [
                "SandboxId": "RETAIL",
                "UserTokens": [xboxToken]
            ],
            "RelyingParty": "rp://api.minecraftservices.com/",
            "TokenType": "JWT"
        ]
    }

    /// `XBL3.0 x=<uhs>;<xstsToken>` 身份令牌拼接。
    static func identityToken(userHash: String, xstsToken: String) -> String {
        "XBL3.0 x=\(userHash);\(xstsToken)"
    }

    /// Minecraft 登录请求体。
    static func minecraftLoginBody(userHash: String, xstsToken: String) -> [String: String] {
        ["identityToken": identityToken(userHash: userHash, xstsToken: xstsToken)]
    }

    // MARK: - 微软：响应解析与错误映射

    /// 解析设备码响应。
    static func parseDeviceCode(_ data: Data, now: Date) -> Result<MicrosoftDeviceCodeSession, AuthProtocolError> {
        guard let json = jsonObject(data) else {
            return .failure(AuthProtocolError(
                code: "DEVICE_CODE_BAD_JSON",
                reason: "设备码响应不是合法 JSON"
            ))
        }
        guard let userCode = stringValue(in: json, keys: ["user_code", "userCode"]), !userCode.isEmpty,
              let deviceCode = stringValue(in: json, keys: ["device_code", "deviceCode"]), !deviceCode.isEmpty,
              let verificationUri = stringValue(
                in: json,
                keys: ["verification_uri", "verificationUri", "verification_url", "verificationUrl"]
              ), !verificationUri.isEmpty else {
            if let error = stringValue(in: json, keys: ["error"]), !error.isEmpty {
                return .failure(mapOAuthError(error))
            }
            return .failure(AuthProtocolError(
                code: "DEVICE_CODE_MALFORMED",
                reason: "设备码响应缺少 user_code / verification_uri",
                suggestion: "请确认 Azure 应用已开启「允许公共客户端流（设备码）」"
            ))
        }
        let intervalRaw = doubleValue(in: json, keys: ["interval"]) ?? defaultPollInterval
        let expiresRaw = doubleValue(in: json, keys: ["expires_in", "expiresIn"]) ?? defaultDeviceCodeLifetime
        return .success(MicrosoftDeviceCodeSession(
            userCode: userCode,
            deviceCode: deviceCode,
            verificationUri: verificationUri,
            interval: max(1, intervalRaw),
            expiresAt: now.addingTimeInterval(max(60, expiresRaw)),
            instruction: stringValue(in: json, keys: ["message"])
        ))
    }

    /// 解析轮询结果：`authorization_pending` 继续、`slow_down` 加长间隔、其余按错误或令牌处理。
    static func parseTokenPoll(_ data: Data, statusCode: Int, now: Date) -> TokenPollOutcome {
        guard let json = jsonObject(data) else {
            if statusCode == 200 {
                return .failure(AuthProtocolError(code: "TOKEN_BAD_JSON", reason: "令牌响应不是合法 JSON"))
            }
            return .failure(AuthProtocolError(
                code: "TOKEN_HTTP_ERROR",
                reason: "令牌端点返回 HTTP \(statusCode)"
            ))
        }
        if let error = stringValue(in: json, keys: ["error"]) {
            switch error {
            case "authorization_pending":
                return .pending
            case "slow_down":
                return .slowDown
            case "expired_token", "code_expired":
                return .failure(AuthProtocolError(
                    code: "DEVICE_CODE_EXPIRED",
                    reason: "设备验证码已过期",
                    suggestion: "请重新发起微软登录"
                ))
            case "access_denied", "authorization_declined":
                return .failure(AuthProtocolError(
                    code: "DEVICE_CODE_DENIED",
                    reason: "用户在浏览器中拒绝了授权",
                    suggestion: "请重新发起微软登录并同意授权"
                ))
            default:
                return .failure(mapOAuthError(error))
            }
        }
        guard let accessToken = stringValue(in: json, keys: ["access_token", "accessToken"]), !accessToken.isEmpty,
              let refreshToken = stringValue(in: json, keys: ["refresh_token", "refreshToken"]), !refreshToken.isEmpty else {
            return .failure(AuthProtocolError(
                code: "TOKEN_RESPONSE_INCOMPLETE",
                reason: "令牌响应缺少 access_token / refresh_token"
            ))
        }
        _ = now
        return .token(MicrosoftLiveTokenPair(liveAccessToken: accessToken, liveRefreshToken: refreshToken))
    }

    /// 解析 Xbox Live / STS 授权响应；`expectedUserHash` 非 nil 时校验 uhs 一致。
    static func parseXboxAuth(
        _ data: Data,
        statusCode: Int,
        expectedUserHash: String?
    ) -> Result<XboxAuthOutcome, AuthProtocolError> {
        if statusCode == 401 {
            let json = jsonObject(data)
            let xerr = int64Value(in: json, keys: ["XErr", "xerr"])
            return .failure(mapXstsError(xerr: xerr, httpStatus: statusCode))
        }
        guard statusCode == 200 else {
            return .failure(AuthProtocolError(
                code: "XBOX_AUTH_FAILED",
                reason: "Xbox 授权失败（HTTP \(statusCode)）",
                suggestion: "请稍后重试；若持续失败请检查网络"
            ))
        }
        guard let json = jsonObject(data),
              let token = stringValue(in: json, keys: ["Token", "token"]), !token.isEmpty else {
            return .failure(AuthProtocolError(
                code: "XSTS_RESPONSE_MALFORMED",
                reason: "Xbox 授权响应缺少 Token 字段"
            ))
        }
        guard let userHash = userHash(in: json), !userHash.isEmpty else {
            return .failure(AuthProtocolError(
                code: "XSTS_RESPONSE_MALFORMED",
                reason: "Xbox 授权响应缺少 DisplayClaims.xui.uhs"
            ))
        }
        if let expectedUserHash, expectedUserHash != userHash {
            return .failure(AuthProtocolError(
                code: "XSTS_RESPONSE_MALFORMED",
                reason: "XSTS 返回的 uhs 与 Xbox Live 步骤不一致（响应异常）",
                suggestion: "请重新发起登录"
            ))
        }
        return .success(XboxAuthOutcome(token: token, userHash: userHash))
    }

    /// 解析 Minecraft 登录响应，算出到期时间。
    static func parseMinecraftLogin(
        _ data: Data,
        statusCode: Int,
        now: Date
    ) -> Result<(accessToken: String, tokenType: String, expiresAt: Date), AuthProtocolError> {
        guard statusCode == 200 else {
            return .failure(AuthProtocolError(
                code: "MINECRAFT_LOGIN_FAILED",
                reason: "Minecraft 登录失败（HTTP \(statusCode)）",
                suggestion: "请重新发起登录"
            ))
        }
        guard let json = jsonObject(data),
              let accessToken = stringValue(in: json, keys: ["access_token", "accessToken"]), !accessToken.isEmpty else {
            return .failure(AuthProtocolError(
                code: "MINECRAFT_LOGIN_MALFORMED",
                reason: "Minecraft 登录响应缺少 access_token"
            ))
        }
        let tokenType = stringValue(in: json, keys: ["token_type", "tokenType"]) ?? "Bearer"
        let expiresIn = doubleValue(in: json, keys: ["expires_in", "expiresIn"]) ?? 0
        let expiresAt = now.addingTimeInterval(max(60, expiresIn))
        return .success((accessToken: accessToken, tokenType: tokenType, expiresAt: expiresAt))
    }

    /// 解析游戏档案（uuid + 玩家名）。
    static func parseProfile(_ data: Data, statusCode: Int) -> Result<(uuid: String, name: String), AuthProtocolError> {
        guard statusCode == 200 else {
            return .failure(AuthProtocolError(
                code: "PROFILE_FETCH_FAILED",
                reason: "读取 Minecraft 档案失败（HTTP \(statusCode)）",
                suggestion: "请确认该账号已创建游戏档案"
            ))
        }
        guard let json = jsonObject(data),
              let uuid = stringValue(in: json, keys: ["id", "uuid"]), !uuid.isEmpty,
              let name = stringValue(in: json, keys: ["name"]), !name.isEmpty else {
            return .failure(AuthProtocolError(
                code: "PROFILE_MALFORMED",
                reason: "Minecraft 档案响应缺少 id / name"
            ))
        }
        return .success((uuid: uuid, name: name))
    }

    /// 下一次轮询间隔：`slow_down` 时加长 5 秒，并夹紧到上限。
    static func nextInterval(current: TimeInterval, outcome: TokenPollOutcome) -> TimeInterval {
        switch outcome {
        case .slowDown:
            return min(maximumPollInterval, max(1, current + slowDownIncrement))
        case .pending, .token, .failure:
            return min(maximumPollInterval, max(1, current))
        }
    }

    /// XSTS 错误码 → 人话。401 且无 XErr 视为响应异常。
    static func mapXstsError(xerr: Int64?, httpStatus: Int) -> AuthProtocolError {
        if let xerr {
            switch xerr {
            case 2148916233:
                return AuthProtocolError(
                    code: "XSTS_NO_XBOX_ACCOUNT",
                    reason: "该微软账号没有 Xbox 档案",
                    suggestion: "请先在 xbox.com 创建 Xbox 档案后重试"
                )
            case 2148916238:
                return AuthProtocolError(
                    code: "XSTS_CHILD_ACCOUNT",
                    reason: "未成年账号尚未加入微软家庭组",
                    suggestion: "请由家长把该账号加入微软家庭组后重试"
                )
            case 2148916235:
                return AuthProtocolError(
                    code: "XSTS_REGION_UNSUPPORTED",
                    reason: "所在地区不支持 Xbox Live",
                    suggestion: "请更换受支持地区的网络环境后重试"
                )
            case 2148916227:
                return AuthProtocolError(
                    code: "XSTS_ACCOUNT_BANNED",
                    reason: "该账号已被 Xbox Live 封禁",
                    suggestion: "请登录 Xbox 支持页面查看封禁原因"
                )
            default:
                break
            }
        }
        return AuthProtocolError(
            code: "XSTS_AUTH_REJECTED",
            reason: "XSTS 授权被拒（响应异常，HTTP \(httpStatus)）",
            suggestion: "请重新发起登录；若持续失败请检查账号状态"
        )
    }

    /// 拥有校验失败（非 200 一律按「未拥有游戏」提示）。
    static func mapOwnershipFailure(statusCode: Int) -> AuthProtocolError {
        AuthProtocolError(
            code: "OWNERSHIP_MISSING",
            reason: "未检测到该账号拥有 Minecraft（HTTP \(statusCode)）",
            suggestion: "请确认该微软账号已购买 Minecraft: Java Edition"
        )
    }

    /// OAuth 通用错误码 → 人话。
    static func mapOAuthError(_ raw: String) -> AuthProtocolError {
        switch raw {
        case "unauthorized_client":
            return AuthProtocolError(
                code: "OAUTH_CLIENT_NOT_PUBLIC",
                reason: "该 Client ID 不允许公共客户端设备码流程",
                suggestion: "请在 Azure 应用里开启「允许公共客户端流」，并确认它是移动端/桌面端应用"
            )
        case "invalid_client":
            return AuthProtocolError(
                code: "OAUTH_CLIENT_INVALID",
                reason: "Client ID 无效",
                suggestion: "请在设置中重新填写自备的 Client ID"
            )
        case "invalid_grant":
            return AuthProtocolError(
                code: "OAUTH_GRANT_INVALID",
                reason: "授权已失效，请重新登录",
                suggestion: "请重新发起微软登录"
            )
        case "interaction_required", "consent_required", "login_required":
            return AuthProtocolError(
                code: "OAUTH_INTERACTION_REQUIRED",
                reason: "需要重新在浏览器完成授权",
                suggestion: "请重新发起微软登录"
            )
        case "temporarily_unavailable", "server_error":
            return AuthProtocolError(
                code: "OAUTH_SERVER_UNAVAILABLE",
                reason: "微软授权服务暂时不可用",
                suggestion: "请稍后重试"
            )
        default:
            return AuthProtocolError(
                code: "OAUTH_FAILED",
                reason: "微软授权失败：\(raw)",
                suggestion: "请稍后重试或检查 Client ID 配置"
            )
        }
    }

    // MARK: - 外置（Yggdrasil / authlib-injector）

    /// 登录请求体（`clientToken` 按账户生成，`requestUser` 便于服务端返回用户信息）。
    static func yggdrasilAuthenticateBody(username: String, password: String, clientToken: String) -> [String: Any] {
        [
            "username": username,
            "password": password,
            "clientToken": clientToken,
            "requestUser": true,
            "agent": ["name": "Minecraft", "version": 1]
        ]
    }

    /// 刷新请求体。
    static func yggdrasilRefreshBody(accessToken: String, clientToken: String) -> [String: String] {
        [
            "accessToken": accessToken,
            "clientToken": clientToken
        ]
    }

    /// 校验请求体。
    static func yggdrasilValidateBody(accessToken: String, clientToken: String) -> [String: String] {
        [
            "accessToken": accessToken,
            "clientToken": clientToken
        ]
    }

    /// 解析登录响应（含真令牌与角色列表）。
    static func parseYggdrasilAuth(_ data: Data, statusCode: Int) -> Result<YggdrasilAuthOutcome, AuthProtocolError> {
        if statusCode == 403 || statusCode == 401 {
            return .failure(AuthProtocolError(
                code: "AUTH_REJECTED",
                reason: "认证被拒绝，请检查账号密码",
                suggestion: "确认账号密码正确；部分服务器要求先在网页注册角色"
            ))
        }
        guard statusCode == 200 else {
            return .failure(AuthProtocolError(
                code: "AUTH_HTTP_ERROR",
                reason: "认证服务器返回 HTTP \(statusCode)",
                suggestion: "请检查服务器地址与网络"
            ))
        }
        guard let json = jsonObject(data) else {
            return .failure(AuthProtocolError(code: "AUTH_BAD_JSON", reason: "认证响应不是合法 JSON"))
        }
        guard let accessToken = stringValue(in: json, keys: ["accessToken"]), !accessToken.isEmpty else {
            return .failure(AuthProtocolError(code: "AUTH_MALFORMED", reason: "认证响应缺少 accessToken"))
        }
        let clientToken = stringValue(in: json, keys: ["clientToken"]) ?? ""
        let available = profiles(in: json, keys: ["availableProfiles"]).map {
            YggdrasilProfile(identifier: $0.uuid, name: $0.name)
        }
        let selected = profiles(in: json, keys: ["selectedProfile"]).first.map {
            YggdrasilProfile(identifier: $0.uuid, name: $0.name)
        }
        return .success(YggdrasilAuthOutcome(
            accessToken: accessToken,
            clientToken: clientToken,
            availableProfiles: available,
            selectedProfile: selected
        ))
    }

    /// 解析刷新响应。
    static func parseYggdrasilRefresh(_ data: Data, statusCode: Int) -> Result<YggdrasilSession, AuthProtocolError> {
        if statusCode == 403 || statusCode == 401 {
            return .failure(AuthProtocolError(
                code: "REFRESH_TOKEN_EXPIRED",
                reason: "刷新凭据已失效，请重新登录该外置账号",
                suggestion: "请重新用账号密码登录外置服务器"
            ))
        }
        guard statusCode == 200 else {
            return .failure(AuthProtocolError(
                code: "REFRESH_HTTP_ERROR",
                reason: "刷新令牌返回 HTTP \(statusCode)",
                suggestion: "请稍后重试"
            ))
        }
        guard let json = jsonObject(data),
              let accessToken = stringValue(in: json, keys: ["accessToken"]), !accessToken.isEmpty else {
            return .failure(AuthProtocolError(code: "REFRESH_MALFORMED", reason: "刷新响应缺少 accessToken"))
        }
        let clientToken = stringValue(in: json, keys: ["clientToken"]) ?? ""
        return .success(YggdrasilSession(accessToken: accessToken, clientToken: clientToken))
    }

    /// 解析校验响应（204 有效 / 403 无效）。
    static func parseYggdrasilValidate(_ data: Data, statusCode: Int) -> Result<Bool, AuthProtocolError> {
        if statusCode == 204 || statusCode == 200 { return .success(true) }
        if statusCode == 403 || statusCode == 401 { return .success(false) }
        return .failure(AuthProtocolError(
            code: "VALIDATE_HTTP_ERROR",
            reason: "校验令牌返回 HTTP \(statusCode)",
            suggestion: "请检查服务器是否可访问"
        ))
    }

    /// 生成按账户（而非全局单例）的 clientToken。
    static func newClientToken() -> String {
        UUID().uuidString
    }

    // MARK: - 容错 JSON 取值（字段名大小写不敏感，应对不同实现的响应差异）

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        guard !data.isEmpty else { return nil }
        return (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
    }

    private static func value(in json: [String: Any], keys: [String]) -> Any? {
        for key in keys {
            if let direct = json[key] { return direct }
        }
        let lowered = Set(keys.map { $0.lowercased() })
        for (key, item) in json where lowered.contains(key.lowercased()) {
            return item
        }
        return nil
    }

    private static func stringValue(in json: [String: Any], keys: [String]) -> String? {
        guard let raw = value(in: json, keys: keys) else { return nil }
        if let text = raw as? String { return text }
        return nil
    }

    private static func doubleValue(in json: [String: Any], keys: [String]) -> Double? {
        guard let raw = value(in: json, keys: keys) else { return nil }
        if let number = raw as? NSNumber { return number.doubleValue }
        if let text = raw as? String { return Double(text) }
        return nil
    }

    private static func int64Value(in json: [String: Any]?, keys: [String]) -> Int64? {
        guard let json else { return nil }
        guard let raw = value(in: json, keys: keys) else { return nil }
        if let number = raw as? NSNumber { return number.int64Value }
        if let text = raw as? String { return Int64(text) }
        return nil
    }

    /// 取 `DisplayClaims.xui[0].uhs`（键名大小写不敏感）。
    private static func userHash(in json: [String: Any]) -> String? {
        guard let claimsRaw = value(in: json, keys: ["DisplayClaims", "displayClaims"]),
              let claims = claimsRaw as? [String: Any] else { return nil }
        guard let xuiRaw = value(in: claims, keys: ["xui"]),
              let xui = xuiRaw as? [[String: Any]],
              let first = xui.first else { return nil }
        return stringValue(in: first, keys: ["uhs", "UHS"])
    }

    private static func profiles(in json: [String: Any], keys: [String]) -> [(uuid: String, name: String)] {
        guard let raw = value(in: json, keys: keys) else { return [] }
        var result: [(uuid: String, name: String)] = []
        if let list = raw as? [[String: Any]] {
            for item in list {
                if let id = stringValue(in: item, keys: ["id"]),
                   let name = stringValue(in: item, keys: ["name"]),
                   !id.isEmpty, !name.isEmpty {
                    result.append((uuid: id, name: name))
                }
            }
        } else if let single = raw as? [String: Any] {
            if let id = stringValue(in: single, keys: ["id"]),
               let name = stringValue(in: single, keys: ["name"]),
               !id.isEmpty, !name.isEmpty {
                result.append((uuid: id, name: name))
            }
        }
        return result
    }
}
