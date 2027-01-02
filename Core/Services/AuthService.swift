import Foundation
import UIKit
import AuthenticationServices

/// 账户认证入口（A-01/A-02/A-04）：离线账户创建、验证页打开、按账户类型分派的令牌刷新。
/// - 微软正版登录（设备码 + 五段交换）在 `MicrosoftAuthService`；
/// - 外置登录（authlib-injector / Yggdrasil）在 `YggdrasilAuthService`；
/// - 本类只做分派与落库，令牌仍只进 Keychain，绝不写日志。
final class AuthService: NSObject {
    static let shared = AuthService()

    /// 登录结果（保留给旧的授权码回调路径与调用方）。
    enum LoginResult {
        case success(Account)
        case cancelled
        case failed(FclError)
    }

    /// 创建离线账户（A-01）。名称由调用方传入（不再自动拼 `PlayerN`）。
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

    /// 在浏览器打开设备码验证页（对齐安卓：跳系统浏览器）。
    /// 系统浏览器打不开时退回 `ASWebAuthenticationSession` 内嵌会话（`fclce://auth` 保留但非主流程）。
    func openVerificationPage(urlString: String, completion: ((Bool) -> Void)? = nil) {
        guard let url = URL(string: urlString) else {
            Logging.error("验证页地址无效，无法打开")
            completion?(false)
            return
        }
        UIApplication.shared.open(url, options: [:]) { [weak self] opened in
            if opened {
                completion?(true)
                return
            }
            self?.openVerificationPageInSession(url: url, completion: completion)
        }
    }

    /// 兜底：用 `ASWebAuthenticationSession` 打开同一个页面（不再承担令牌交换）。
    private func openVerificationPageInSession(url: URL, completion: ((Bool) -> Void)?) {
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "fclce") { _, error in
            // 兜底会话只负责把页面展示给用户；若用户取消，说明两种情况之一（取消/无法完成），
            // 具体是否完成以设备码轮询结果为准，因此这里不返回登录结果。
            if let error {
                Logging.note("验证页兜底会话结束：\(error.localizedDescription)")
            }
            DispatchQueue.main.async { completion?(true) }
        }
        session.presentationContextProvider = self
        session.start()
    }

    // MARK: - 令牌刷新（按账户类型分派）

    /// 刷新账户令牌。
    /// - 离线账户：直接成功（无远端凭据，只把到期时间顺延）。
    /// - 微软账户：`refresh_token` → 换 live 令牌对 → 重跑 Xbox / XSTS / Minecraft / 拥有校验 / 档案五段。
    /// - 外置账户：`POST <baseURL>/authserver/refresh`。
    func refresh(
        account: Account,
        accountStore: AccountStore,
        configStore: ConfigStore
    ) async -> Result<Account, FclError> {
        switch account.kind {
        case .offline:
            var updated = account
            updated.tokenExpiresAt = .distantFuture
            return .success(updated)
        case .microsoft:
            return await refreshMicrosoft(account: account, accountStore: accountStore, configStore: configStore)
        case .external:
            return await refreshExternal(account: account, accountStore: accountStore)
        }
    }

    /// 到期前自动刷新：令牌未过期则原样返回，过期才真正发请求。
    func refreshIfNeeded(
        account: Account,
        accountStore: AccountStore,
        configStore: ConfigStore
    ) async -> Result<Account, FclError> {
        guard account.tokenIsExpired() else { return .success(account) }
        return await refresh(account: account, accountStore: accountStore, configStore: configStore)
    }

    private func refreshMicrosoft(
        account: Account,
        accountStore: AccountStore,
        configStore: ConfigStore
    ) async -> Result<Account, FclError> {
        guard let refreshToken = accountStore.refreshTokenFor(id: account.identifier), !refreshToken.isEmpty else {
            return .failure(FclError.make(
                "REFRESH_TOKEN_EXPIRED",
                "缺少微软刷新凭据，请重新登录该账户",
                suggestion: "在账户卡片点「删除」后重新添加微软账户"
            ))
        }
        let clientId = configStore.microsoftClientId
        guard !clientId.isEmpty else {
            return .failure(MicrosoftAuthService.clientIdMissingError())
        }
        let result = await MicrosoftAuthService.shared.refresh(
            liveRefreshToken: refreshToken,
            clientId: clientId,
            onStage: { stage in
                Logging.note("微软刷新阶段：\(stage.label)")
            }
        )
        switch result {
        case .failure(let error):
            return .failure(error)
        case .success(let exchange):
            var updated = account
            updated.playerName = exchange.profileName
            updated.accessToken = exchange.mcAccessToken
            updated.refreshToken = exchange.liveRefreshToken
            updated.tokenExpiresAt = exchange.expiresAt
            do {
                try accountStore.upsert(updated)
            } catch {
                return .failure(FclError.make(
                    "ACCOUNT_SAVE_FAILED",
                    "刷新成功但账户写入失败：\(error.localizedDescription)",
                    underlying: error
                ))
            }
            Logging.note("微软令牌刷新成功：profile=\(exchange.profileName)")
            return .success(updated)
        }
    }

    private func refreshExternal(
        account: Account,
        accountStore: AccountStore
    ) async -> Result<Account, FclError> {
        guard let baseURL = account.authServer, !baseURL.isEmpty else {
            return .failure(FclError.make(
                "NO_AUTHSERVER",
                "该外置账户未绑定认证服务器",
                suggestion: "请删除后重新添加外置账户"
            ))
        }
        let server = AuthServer(
            identifier: "external-\(account.identifier)",
            name: account.authServerName ?? baseURL,
            baseURL: baseURL,
            isPreset: false
        )
        let clientToken = account.clientToken
            ?? accountStore.refreshTokenFor(id: account.identifier)
            ?? AuthProtocol.newClientToken()
        // 刷新必须把「已过期」的旧令牌交给服务端，因此这里取原始令牌（不做过期判定）。
        var working = account
        working.accessToken = accountStore.storedTokenFor(id: account.identifier)
        let result = await YggdrasilAuthService.shared.refresh(
            server: server,
            account: working,
            clientToken: clientToken
        )
        switch result {
        case .failure(let error):
            return .failure(error)
        case .success(let session):
            var updated = account
            updated.accessToken = session.accessToken
            updated.clientToken = session.clientToken.isEmpty ? clientToken : session.clientToken
            updated.refreshToken = updated.clientToken
            updated.tokenExpiresAt = Date().addingTimeInterval(86400)
            do {
                try accountStore.upsert(updated)
            } catch {
                return .failure(FclError.make(
                    "ACCOUNT_SAVE_FAILED",
                    "刷新成功但账户写入失败：\(error.localizedDescription)",
                    underlying: error
                ))
            }
            Logging.note("外置令牌刷新成功：profile=\(updated.playerName)")
            return .success(updated)
        }
    }

    /// 构造 Amethyst `MinecraftAccount.load` 可识别的账户载荷（R3 / T04）。
    /// 真实 token 仅从 Keychain / AccountStore 读取并注入 0600 账户文件与启动参数，
    /// 绝不写入任何日志、预览命令行或 Crash 报告；未真机验证，本版仍不能进游戏。
    func amethystPayload(for account: Account, accountStore: AccountStore) -> AmethystAccountPayload {
        let token = accountStore.tokenFor(id: account.identifier)
        let fallbackClientToken: String
        if account.kind == .offline {
            fallbackClientToken = "0"
        } else {
            fallbackClientToken = account.clientToken ?? account.identifier
        }
        let clientToken = fallbackClientToken.isEmpty ? account.identifier : fallbackClientToken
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
