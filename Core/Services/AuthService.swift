import Foundation
import UIKit
import AuthenticationServices

/// 微软 OAuth 设备码 / Web 登录 + 离线账户 + 令牌刷新（A-01/A-02/A-04）。
/// 认证会话用 ASWebAuthenticationSession；token 仅存本地 AccountStore。
final class AuthService: NSObject {
    static let shared = AuthService()

    /// 登录结果。
    enum LoginResult {
        case success(Account)
        case cancelled
        case failed(FclError)
    }

    /// 微软 OAuth 授权端点占位（真实 client id 由用户在设置填入，不硬编码）。
    private let authorizeEndpoint = "https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize"

    /// 创建离线账户（A-01）。
    func createOffline(playerName: String) -> Account {
        Account(
            identifier: UUID().uuidString,
            playerName: playerName,
            kind: .offline,
            accessToken: "",
            tokenExpiresAt: .distantFuture,
            authServer: nil
        )
    }

    /// 微软 Web 登录（A-02）：presenting 视图由调用方传入。
    /// 本阶段实现会话可用性与降级提示；真实 token 交换在拿到 client id 后接入。
    func signInWithMicrosoft(
        from presenting: ASPresentationAnchor,
        clientId: String,
        completion: @escaping (LoginResult) -> Void
    ) {
        guard !clientId.isEmpty,
              var components = URLComponents(string: authorizeEndpoint) else {
            completion(.failed(FclError.make(
                "OAUTH_CLIENT_ID_MISSING",
                "未配置微软 OAuth Client ID",
                suggestion: "请在设置中填入自有 Client ID（不内嵌第三方凭据）"
            )))
            return
        }
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: "fclce://auth"),
            URLQueryItem(name: "scope", value: "XboxLive.signin offline_access"),
            URLQueryItem(name: "state", value: UUID().uuidString)
        ]
        guard let url = components.url else {
            completion(.failed(FclError.make("OAUTH_URL_INVALID", "授权地址构造失败")))
            return
        }
        let session = ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: "fclce"
        ) { callbackURL, error in
            if let error {
                if #available(iOS 13.4, *) {
                    if case ASWebAuthenticationSessionError.canceledLogin = error {
                        completion(.cancelled)
                        return
                    }
                }
                completion(.failed(FclError.make("OAUTH_FAILED", "授权失败：\(error.localizedDescription)", underlying: error)))
                return
            }
            guard callbackURL != nil else {
                completion(.failed(FclError.make("OAUTH_NO_CALLBACK", "未收到授权回调")))
                return
            }
            // TODO(runtime spike): 用回调中的授权码依次交换 Xbox Live token 与 Minecraft token，
            // 校验成功后构造 Microsoft 账户并经 AccountStore 落库。该流程依赖真实 Client ID 与
            // 微软端点联调，需在真机 spike 中验证，故此处明确返回降级错误而非静默成功。
            completion(.failed(FclError.make(
                "OAUTH_EXCHANGE_PENDING",
                "授权已返回，但令牌交换需真机 spike（微软端点联调）后接入",
                cancellable: true,
                suggestion: "请暂时使用离线账户；微软登录将在后续真机验证后开放"
            )))
        }
        session.presentationContextProvider = self
        session.start()
    }

    /// 令牌刷新（A-04）：占位，返回需重新登录。
    func refresh(account: Account) -> Result<Account, FclError> {
        guard !account.accessToken.isEmpty else {
            return .failure(FclError.make("NO_TOKEN", "账户无有效令牌，请重新登录"))
        }
        // TODO(runtime spike): 用 refresh token 请求微软令牌端点换取新 access token，
        // 需要真实 Client ID 与端点联调，故明确返回降级错误。
        return .failure(FclError.make(
            "REFRESH_PENDING",
            "微软令牌刷新需真机 spike 后接入",
            suggestion: "请重新登录以刷新账户凭据"
        ))
    }

    /// 构造 Amethyst `MinecraftAccount.load` 可识别的账户载荷（R3 / T04）。
    /// 真实 token 仅从 Keychain / AccountStore 读取并注入 0600 账户文件与启动参数，
    /// 绝不写入任何日志、预览命令行或 Crash 报告；未真机验证，本版仍不能进游戏。
    func amethystPayload(for account: Account, accountStore: AccountStore) -> AmethystAccountPayload {
        let token = accountStore.tokenFor(id: account.identifier)
        let clientToken = account.kind == .offline ? "0" : account.identifier
        return AmethystAccountPayload(
            username: account.amethystAccountName,
            profileId: account.amethystProfileId,
            accessToken: token.isEmpty ? "0" : token,
            clientToken: clientToken
        )
    }
}

extension AuthService: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // iOS 15：从当前 window 取 anchor；无 window 时返回临时空 window。
        let scenes = UIApplication.shared.connectedScenes
        let windowScene = scenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
        return windowScene?.windows.first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
    }
}
