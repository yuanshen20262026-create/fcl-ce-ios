import Foundation

/// 外置登录：authlib-injector / Yggdrasil 认证、角色选择、令牌刷新（A-03/A-04/N-10）。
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

    /// 认证会话（本地生成 clientToken）。
    private let clientToken = UUID().uuidString

    /// 探测服务器元信息（GET /api/yggdrasil）。
    func probe(server: AuthServer) async -> Result<ServerInfo, FclError> {
        guard let url = URL(string: server.baseURL) else {
            return .failure(FclError.make("AUTHSERVER_URL_INVALID", "服务器地址无效"))
        }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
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

    /// 登录并拉取角色列表（POST /authserver/authenticate）。
    func authenticate(server: AuthServer, username: String, password: String) async -> Result<[GameProfile], FclError> {
        guard let url = URL(string: server.baseURL + "/authserver/authenticate") else {
            return .failure(FclError.make("AUTH_URL_INVALID", "认证地址无效"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "username": username,
            "password": password,
            "clientToken": clientToken,
            "requestUser": true
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
            return .failure(FclError.make("AUTH_BODY_INVALID", "认证请求体构造失败"))
        }
        request.httpBody = bodyData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                return .failure(FclError.make("AUTH_REJECTED", "认证被拒绝，请检查账号密码"))
            }
            struct Draft: Decodable {
                let selectedProfile: ProfileDraft?
                let availableProfiles: [ProfileDraft]?
            }
            struct ProfileDraft: Decodable {
                let id: String
                let name: String
            }
            let decoded = try JSONDecoder().decode(Draft.self, from: data)
            let profiles = (decoded.availableProfiles ?? []).map {
                GameProfile(identifier: $0.id, name: $0.name)
            }
            if profiles.isEmpty, let selected = decoded.selectedProfile {
                return .success([GameProfile(identifier: selected.id, name: selected.name)])
            }
            return .success(profiles)
        } catch {
            return .failure(FclError.make("AUTH_FAILED", "认证失败：\(error.localizedDescription)", underlying: error))
        }
    }

    /// 用选中的角色生成 Account（token 占位，真实 token 由认证响应提供）。
    func makeAccount(profile: GameProfile, server: AuthServer) -> Account {
        Account(
            identifier: UUID().uuidString,
            playerName: profile.name,
            kind: .external,
            accessToken: "",
            tokenExpiresAt: .distantFuture,
            authServer: server.baseURL,
            authServerName: server.name
        )
    }

    /// 令牌刷新（A-04）：占位。
    func refresh(server: AuthServer, account: Account) -> Result<Account, FclError> {
        guard let base = account.authServer, !base.isEmpty else {
            return .failure(FclError.make("NO_AUTHSERVER", "账户未绑定外置服务器"))
        }
        // TODO(runtime spike): POST /authserver/refresh，携带 accessToken/clientToken
        // 换取新令牌并回写 AccountStore；需与具体外置服务器联调，故明确返回降级错误。
        return .failure(FclError.make(
            "REFRESH_PENDING",
            "外置令牌刷新需真机 spike 后接入",
            suggestion: "请重新登录外置服务器以刷新凭据"
        ))
    }
}
