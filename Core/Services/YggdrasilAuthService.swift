import Foundation

/// 外置登录：authlib-injector / Yggdrasil 认证、角色选择、令牌刷新（A-03/A-04/N-10）。
/// v0.4.0：真令牌落库（不再写空串）、`clientToken` 按账户生成（不再用单例常量）、
/// 刷新走 `POST <baseURL>/authserver/refresh`，403 回退 `validate` 区分「令牌失效」与「服务器不可达」。
final class YggdrasilAuthService {
    static let shared = YggdrasilAuthService()

    /// 外置服务器能力探测结果。
    struct ServerInfo: Hashable {
        var name: String = ""
        var target: String = ""
    }

    /// 角色（profile）精简模型。
    struct GameProfile: Identifiable, Hashable {
        var identifier: String
        var name: String
        var id: String { identifier }
    }

    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: configuration)
    }

    /// 探测服务器元信息（GET <baseURL>）。
    func probe(server: AuthServer) async -> Result<ServerInfo, FclError> {
        guard let url = URL(string: server.baseURL) else {
            return .failure(FclError.make("AUTHSERVER_URL_INVALID", "服务器地址无效"))
        }
        do {
            let (data, _) = try await session.data(from: url)
            struct Draft: Decodable {
                let meta: MetaDraft?
            }
            struct MetaDraft: Decodable {
                let serverName: String?
                let implementationName: String?
            }
            let decoded = try? JSONDecoder().decode(Draft.self, from: data)
            return .success(ServerInfo(
                name: decoded?.meta?.serverName ?? server.name,
                target: decoded?.meta?.implementationName ?? "Yggdrasil"
            ))
        } catch {
            return .failure(FclError.make(
                "AUTHSERVER_PROBE_FAILED",
                "服务器探测失败：\(error.localizedDescription)",
                underlying: error,
                suggestion: "确认服务器地址可访问，或检查网络"
            ))
        }
    }

    /// 登录并拉取角色列表（POST <baseURL>/authserver/authenticate）。
    /// 返回真令牌 + 角色列表；`clientToken` 由调用方按账户生成并传入。
    func authenticate(
        server: AuthServer,
        username: String,
        password: String,
        clientToken: String
    ) async -> Result<YggdrasilAuthOutcome, FclError> {
        guard let url = URL(string: server.baseURL + "/authserver/authenticate") else {
            return .failure(FclError.make("AUTH_URL_INVALID", "认证地址无效"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let body = AuthProtocol.yggdrasilAuthenticateBody(
            username: username,
            password: password,
            clientToken: clientToken
        )
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body, options: []) else {
            return .failure(FclError.make("AUTH_BODY_INVALID", "认证请求体构造失败"))
        }
        request.httpBody = bodyData
        do {
            let (data, response) = try await session.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch AuthProtocol.parseYggdrasilAuth(data, statusCode: statusCode) {
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            case .success(let outcome):
                var filled = outcome
                if filled.clientToken.isEmpty { filled.clientToken = clientToken }
                return .success(filled)
            }
        } catch {
            return .failure(FclError.make(
                "AUTH_FAILED",
                "认证失败：\(error.localizedDescription)",
                underlying: error,
                suggestion: "请检查网络与服务器地址"
            ))
        }
    }

    /// 把协议层角色列表转成服务层模型（供 UI 使用）。
    static func gameProfiles(from outcome: YggdrasilAuthOutcome) -> [GameProfile] {
        outcome.availableProfiles.map { GameProfile(identifier: $0.identifier, name: $0.name) }
    }

    /// 用选中的角色生成 Account：**accessToken 写真令牌**，clientToken 落库。
    func makeAccount(
        outcome: YggdrasilAuthOutcome,
        profile: GameProfile,
        server: AuthServer,
        clientToken: String
    ) -> Account {
        let resolvedClientToken = outcome.clientToken.isEmpty ? clientToken : outcome.clientToken
        return Account(
            identifier: profile.identifier,
            playerName: profile.name,
            kind: .external,
            accessToken: outcome.accessToken,
            tokenExpiresAt: Date().addingTimeInterval(86400),
            authServer: server.baseURL,
            skinModel: "steve",
            capeHash: nil,
            authServerName: server.name,
            refreshToken: resolvedClientToken,
            clientToken: resolvedClientToken,
            skinFile: nil
        )
    }

    /// 刷新令牌（POST <baseURL>/authserver/refresh）；403 时回退 `validate` 判定原因。
    func refresh(
        server: AuthServer,
        account: Account,
        clientToken: String
    ) async -> Result<YggdrasilSession, FclError> {
        let accountBase = account.authServer ?? ""
        let base = accountBase.isEmpty ? server.baseURL : accountBase
        guard !base.isEmpty else {
            return .failure(FclError.make("NO_AUTHSERVER", "账户未绑定外置服务器"))
        }
        guard let url = URL(string: base + "/authserver/refresh") else {
            return .failure(FclError.make("AUTH_URL_INVALID", "刷新地址无效"))
        }
        let accessToken = account.accessToken
        guard !accessToken.isEmpty else {
            return .failure(FclError.make(
                "REFRESH_TOKEN_EXPIRED",
                "该外置账户没有可刷新的令牌，请重新登录",
                suggestion: "在账户卡片点「删除」后重新用账号密码登录"
            ))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let body = AuthProtocol.yggdrasilRefreshBody(accessToken: accessToken, clientToken: clientToken)
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        do {
            let (data, response) = try await session.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch AuthProtocol.parseYggdrasilRefresh(data, statusCode: statusCode) {
            case .success(let session):
                return .success(session)
            case .failure(let protocolError):
                if statusCode == 403 || statusCode == 401 {
                    // 回退 validate：区分「令牌确实失效」与「服务器拒绝/不可达」。
                    switch await validate(server: server, accessToken: accessToken, clientToken: clientToken) {
                    case .success(false):
                        return .failure(Self.makeError(protocolError))
                    case .success(true):
                        return .failure(FclError.make(
                            "AUTH_REFRESH_REJECTED",
                            "服务器拒绝刷新（HTTP \(statusCode)），但令牌仍被判定有效",
                            suggestion: "请重新登录该外置账号以获取新令牌"
                        ))
                    case .failure(let error):
                        return .failure(error)
                    }
                }
                return .failure(Self.makeError(protocolError))
            }
        } catch {
            return .failure(FclError.make(
                "REFRESH_FAILED",
                "刷新失败：\(error.localizedDescription)",
                underlying: error,
                suggestion: "请检查网络与认证服务器是否可访问"
            ))
        }
    }

    /// 校验令牌（POST <baseURL>/authserver/validate）：204 有效 / 403 无效。
    func validate(
        server: AuthServer,
        accessToken: String,
        clientToken: String
    ) async -> Result<Bool, FclError> {
        guard let url = URL(string: server.baseURL + "/authserver/validate") else {
            return .failure(FclError.make("AUTH_URL_INVALID", "校验地址无效"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body = AuthProtocol.yggdrasilValidateBody(accessToken: accessToken, clientToken: clientToken)
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        do {
            let (data, response) = try await session.data(for: request)
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch AuthProtocol.parseYggdrasilValidate(data, statusCode: statusCode) {
            case .success(let valid):
                return .success(valid)
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            }
        } catch {
            return .failure(FclError.make(
                "VALIDATE_FAILED",
                "令牌校验失败：\(error.localizedDescription)",
                underlying: error,
                suggestion: "请检查网络与认证服务器是否可访问"
            ))
        }
    }

    // MARK: - 错误转换

    static func makeError(_ error: AuthProtocolError) -> FclError {
        FclError.make(
            error.code,
            error.reason,
            cancellable: error.isCancellable,
            suggestion: error.suggestion
        )
    }
}
