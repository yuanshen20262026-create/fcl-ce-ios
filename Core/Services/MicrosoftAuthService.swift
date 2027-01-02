import Foundation

/// 微软正版登录编排（AUTH-01 设备码 / AUTH-02 五段令牌交换 / AUTH-03 刷新）。
/// - 纯协议（请求体 / 解析 / 错误映射）在 `AuthProtocol`，本类只做网络与流程编排；
/// - 令牌（live access_token / refresh_token / device_code / MC accessToken）**绝不写日志**，
///   日志只允许阶段名、玩家名与 profile UUID；
/// - 轮询用 `Task.sleep` 分片等待，`cancel()` 后立刻停止且不再发请求。
final class MicrosoftAuthService {
    static let shared = MicrosoftAuthService()

    /// 单次请求超时（秒），与工程网络约定一致。
    private let requestTimeout: TimeInterval = 20
    private let resourceTimeout: TimeInterval = 60

    private let session: URLSession
    private let lock = NSLock()
    private var cancelRequested = false

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 60
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: configuration)
    }

    // MARK: - 取消控制

    /// 请求取消（用户点「取消」时调用）：轮询与后续请求在下一个检查点立刻结束。
    func cancel() {
        lock.lock()
        cancelRequested = true
        lock.unlock()
    }

    /// 开始一次新的登录 / 刷新操作前清除取消标记。
    func beginOperation() {
        lock.lock()
        cancelRequested = false
        lock.unlock()
    }

    private var isCancelled: Bool {
        if Task.isCancelled { return true }
        lock.lock()
        defer { lock.unlock() }
        return cancelRequested
    }

    // MARK: - 对外流程

    /// 完整登录流程：设备码 → 轮询 → 五段交换。
    /// - Parameters:
    ///   - clientId: 用户自备的 Client ID（为空时直接失败并引导去设置页填写）。
    ///   - onDeviceCode: 拿到设备码后回调（用于展示可复制的验证码与「打开浏览器」）。
    ///   - onStage: 阶段进度回调（在主线程调用）。
    func signIn(
        clientId: String,
        onDeviceCode: @escaping (MicrosoftDeviceCodeSession) -> Void,
        onStage: @escaping (MicrosoftAuthStage) -> Void
    ) async -> Result<MicrosoftExchangeResult, FclError> {
        let trimmed = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(Self.clientIdMissingError())
        }
        beginOperation()

        switch await requestDeviceCode(clientId: trimmed, onStage: onStage) {
        case .failure(let error):
            return .failure(error)
        case .success(let deviceSession):
            await MainActor.run { onDeviceCode(deviceSession) }
            switch await pollForLiveToken(
                clientId: trimmed,
                deviceSession: deviceSession,
                onStage: onStage
            ) {
            case .failure(let error):
                return .failure(error)
            case .success(let pair):
                return await exchange(
                    liveAccessToken: pair.liveAccessToken,
                    liveRefreshToken: pair.liveRefreshToken,
                    onStage: onStage
                )
            }
        }
    }

    /// 第一步：请求设备码。
    func requestDeviceCode(
        clientId: String,
        onStage: @escaping (MicrosoftAuthStage) -> Void
    ) async -> Result<MicrosoftDeviceCodeSession, FclError> {
        guard let url = URL(string: AuthProtocol.deviceCodeEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "设备码端点地址无效"))
        }
        await notifyStage(.deviceCode, onStage: onStage)
        let body = AuthProtocol.deviceCodeBody(clientId: clientId)
        let request = formRequest(url: url, body: body)
        switch await perform(request, allowRetry: true) {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            switch AuthProtocol.parseDeviceCode(payload.data, now: Date()) {
            case .success(let deviceSession):
                return .success(deviceSession)
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            }
        }
    }

    /// 第二步：按 `interval` 轮询令牌端点，直到成功 / 过期 / 取消。
    func pollForLiveToken(
        clientId: String,
        deviceSession: MicrosoftDeviceCodeSession,
        onStage: @escaping (MicrosoftAuthStage) -> Void
    ) async -> Result<MicrosoftLiveTokenPair, FclError> {
        guard let url = URL(string: AuthProtocol.tokenEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "令牌端点地址无效"))
        }
        var interval = max(1, deviceSession.interval)
        let deadline = deviceSession.expiresAt

        while Date() < deadline {
            if isCancelled {
                return .failure(Self.cancelledError())
            }
            await notifyStage(.tokenPoll, onStage: onStage)
            let body = AuthProtocol.deviceCodeTokenBody(clientId: clientId, deviceCode: deviceSession.deviceCode)
            let request = formRequest(url: url, body: body)
            switch await perform(request, allowRetry: false) {
            case .failure(let error):
                if isCancelled { return .failure(Self.cancelledError()) }
                return .failure(error)
            case .success(let payload):
                let outcome = AuthProtocol.parseTokenPoll(payload.data, statusCode: payload.statusCode, now: Date())
                switch outcome {
                case .pending:
                    break
                case .slowDown:
                    interval = AuthProtocol.nextInterval(current: interval, outcome: .slowDown)
                case .token(let pair):
                    return .success(pair)
                case .failure(let protocolError):
                    return .failure(Self.makeError(protocolError))
                }
            }
            await sleepInterruptible(seconds: interval)
        }
        if isCancelled { return .failure(Self.cancelledError()) }
        return .failure(FclError.make(
            "DEVICE_CODE_EXPIRED",
            "设备验证码已过期，请重新发起登录",
            cancellable: true,
            suggestion: "点击「重新开始」获取新的验证码"
        ))
    }

    /// 第三~五步：Xbox Live → XSTS → Minecraft → 拥有校验 → 游戏档案。
    func exchange(
        liveAccessToken: String,
        liveRefreshToken: String,
        onStage: @escaping (MicrosoftAuthStage) -> Void
    ) async -> Result<MicrosoftExchangeResult, FclError> {
        // ① Xbox Live
        await notifyStage(.xbox, onStage: onStage)
        guard let xboxURL = URL(string: AuthProtocol.xboxLiveEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "Xbox Live 端点地址无效"))
        }
        let xboxRequest = jsonRequest(url: xboxURL, body: AuthProtocol.xboxLiveBody(liveAccessToken: liveAccessToken))
        let xboxOutcome: XboxAuthOutcome
        switch await perform(xboxRequest, allowRetry: true) {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            switch AuthProtocol.parseXboxAuth(payload.data, statusCode: payload.statusCode, expectedUserHash: nil) {
            case .success(let outcome):
                xboxOutcome = outcome
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            }
        }

        // ② XSTS（校验 uhs 与上一步一致）
        await notifyStage(.xsts, onStage: onStage)
        guard let xstsURL = URL(string: AuthProtocol.xstsEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "XSTS 端点地址无效"))
        }
        let xstsRequest = jsonRequest(url: xstsURL, body: AuthProtocol.xstsBody(xboxToken: xboxOutcome.token))
        let xstsOutcome: XboxAuthOutcome
        switch await perform(xstsRequest, allowRetry: false) {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            switch AuthProtocol.parseXboxAuth(
                payload.data,
                statusCode: payload.statusCode,
                expectedUserHash: xboxOutcome.userHash
            ) {
            case .success(let outcome):
                xstsOutcome = outcome
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            }
        }

        // ③ Minecraft 登录
        await notifyStage(.minecraft, onStage: onStage)
        guard let mcURL = URL(string: AuthProtocol.minecraftLoginEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "Minecraft 登录端点地址无效"))
        }
        let mcRequest = jsonRequest(
            url: mcURL,
            body: AuthProtocol.minecraftLoginBody(userHash: xstsOutcome.userHash, xstsToken: xstsOutcome.token)
        )
        let mcAccessToken: String
        let mcTokenType: String
        let mcExpiresAt: Date
        switch await perform(mcRequest, allowRetry: true) {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            switch AuthProtocol.parseMinecraftLogin(payload.data, statusCode: payload.statusCode, now: Date()) {
            case .success(let parsed):
                mcAccessToken = parsed.accessToken
                mcTokenType = parsed.tokenType
                mcExpiresAt = parsed.expiresAt
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            }
        }

        // ④ 拥有校验
        await notifyStage(.ownership, onStage: onStage)
        guard let entitlementsURL = URL(string: AuthProtocol.entitlementsEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "拥有校验端点地址无效"))
        }
        let entitlementsRequest = bearerRequest(url: entitlementsURL, bearer: mcAccessToken)
        switch await perform(entitlementsRequest, allowRetry: true) {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            guard payload.statusCode == 200 else {
                return .failure(Self.makeError(AuthProtocol.mapOwnershipFailure(statusCode: payload.statusCode)))
            }
        }

        // ⑤ 游戏档案
        await notifyStage(.profile, onStage: onStage)
        guard let profileURL = URL(string: AuthProtocol.profileEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "游戏档案端点地址无效"))
        }
        let profileRequest = bearerRequest(url: profileURL, bearer: mcAccessToken)
        switch await perform(profileRequest, allowRetry: true) {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            switch AuthProtocol.parseProfile(payload.data, statusCode: payload.statusCode) {
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            case .success(let profile):
                Logging.note("微软登录完成：profile=\(profile.name) uuid=\(profile.uuid)")
                return .success(MicrosoftExchangeResult(
                    mcAccessToken: mcAccessToken,
                    tokenType: mcTokenType,
                    expiresAt: mcExpiresAt,
                    profileUUID: profile.uuid,
                    profileName: profile.name,
                    liveRefreshToken: liveRefreshToken
                ))
            }
        }
    }

    /// 刷新：refresh_token 换新 live 令牌对，然后**重跑完整五段**（与安卓一致）。
    func refresh(
        liveRefreshToken: String,
        clientId: String,
        onStage: @escaping (MicrosoftAuthStage) -> Void
    ) async -> Result<MicrosoftExchangeResult, FclError> {
        let trimmed = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(Self.clientIdMissingError())
        }
        guard !liveRefreshToken.isEmpty else {
            return .failure(FclError.make(
                "REFRESH_TOKEN_EXPIRED",
                "缺少刷新凭据，请重新登录微软账号",
                suggestion: "在账户卡片点「删除」后重新添加微软账户"
            ))
        }
        guard let url = URL(string: AuthProtocol.tokenEndpoint) else {
            return .failure(FclError.make("OAUTH_URL_INVALID", "令牌端点地址无效"))
        }
        beginOperation()
        await notifyStage(.refresh, onStage: onStage)
        let body = AuthProtocol.refreshTokenBody(clientId: trimmed, refreshToken: liveRefreshToken)
        let request = formRequest(url: url, body: body)
        switch await perform(request, allowRetry: false) {
        case .failure(let error):
            return .failure(error)
        case .success(let payload):
            switch AuthProtocol.parseTokenPoll(payload.data, statusCode: payload.statusCode, now: Date()) {
            case .failure(let protocolError):
                return .failure(Self.makeError(protocolError))
            case .pending, .slowDown:
                return .failure(FclError.make(
                    "REFRESH_INTERACTION_REQUIRED",
                    "刷新需要重新在浏览器完成授权",
                    suggestion: "请重新登录微软账号"
                ))
            case .token(let pair):
                let nextRefresh = pair.liveRefreshToken.isEmpty ? liveRefreshToken : pair.liveRefreshToken
                return await exchange(
                    liveAccessToken: pair.liveAccessToken,
                    liveRefreshToken: nextRefresh,
                    onStage: onStage
                )
            }
        }
    }

    // MARK: - 请求构造

    private func formRequest(url: URL, body: [String: String]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Data(Self.formEncode(body).utf8)
        return request
    }

    private func jsonRequest(url: URL, body: [String: Any]) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])
        return request
    }

    private func bearerRequest(url: URL, bearer: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = requestTimeout
        request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    /// 表单编码（顺序确定，便于断言）。
    static func formEncode(_ body: [String: String]) -> String {
        body.keys.sorted().map { key in
            "\(percentEscape(key))=\(percentEscape(body[key] ?? ""))"
        }.joined(separator: "&")
    }

    private static func percentEscape(_ raw: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
    }

    // MARK: - 网络执行

    private struct Payload {
        var data: Data
        var statusCode: Int
    }

    /// 统一请求执行：5xx / 网络错误最多重试 2 次（间隔 1s、2s），4xx 不重试。
    private func perform(_ request: URLRequest, allowRetry: Bool) async -> Result<Payload, FclError> {
        var attempt = 0
        while true {
            if isCancelled { return .failure(Self.cancelledError()) }
            do {
                let (data, response) = try await session.data(for: request)
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                if allowRetry, statusCode >= 500, attempt < 2 {
                    attempt += 1
                    await sleepInterruptible(seconds: TimeInterval(attempt))
                    continue
                }
                return .success(Payload(data: data, statusCode: statusCode))
            } catch {
                if isCancelled { return .failure(Self.cancelledError()) }
                if allowRetry, attempt < 2 {
                    attempt += 1
                    await sleepInterruptible(seconds: TimeInterval(attempt))
                    continue
                }
                return .failure(FclError.make(
                    "NETWORK_ERROR",
                    "网络请求失败：\(error.localizedDescription)",
                    underlying: error,
                    cancellable: true,
                    suggestion: "请检查网络连接后重试"
                ))
            }
        }
    }

    /// 分片等待：每 0.25s 检查取消标记，保证「取消后立刻停轮询」。
    private func sleepInterruptible(seconds: TimeInterval) async {
        var remaining = max(0, seconds)
        while remaining > 0 {
            if isCancelled { return }
            let slice = min(0.25, remaining)
            try? await Task.sleep(nanoseconds: UInt64(slice * 1_000_000_000))
            remaining -= slice
        }
    }

    // MARK: - 错误与回调辅助

    private func notifyStage(
        _ stage: MicrosoftAuthStage,
        onStage: @escaping (MicrosoftAuthStage) -> Void
    ) async {
        await MainActor.run {
            onStage(stage)
        }
    }

    static func makeError(_ error: AuthProtocolError) -> FclError {
        FclError.make(
            error.code,
            error.reason,
            cancellable: error.isCancellable,
            suggestion: error.suggestion
        )
    }

    static func cancelledError() -> FclError {
        FclError.make(
            "OAUTH_CANCELLED",
            "已取消微软登录",
            cancellable: true,
            suggestion: "需要时重新发起登录"
        )
    }

    static func clientIdMissingError() -> FclError {
        FclError.make(
            "OAUTH_CLIENT_ID_MISSING",
            "未配置微软登录 Client ID",
            suggestion: "请到「设置 → 启动器 → 微软登录 Client ID」填入你自备的 Azure 应用 ID（应用不内嵌任何凭据）"
        )
    }
}
