import Foundation

// FCL-CE iOS v0.4.0「全量对齐安卓版」纯函数断言集（CI 用，不进 App target）。
// 覆盖三块纯逻辑：
//   1) 版本清单模型（VersionCatalog.swift）：渠道归一 / 四类过滤叠加 / 愚人节识别 / 排序 / 不截断；
//   2) 认证协议层（AuthProtocol.swift）：微软设备码 + 五段交换的请求体、响应解析、错误映射；外置登录请求体与解析；
//   3) 壳层模型（ShellModels.swift）：侧边栏 6 项、布局模式阈值、管理页无选中实例回退版本页。
//
// 约束：本文件与上述三个被断言文件都只 import Foundation，可在 Linux 上直接 `swiftc` 编译。
// 调用方式：由 Tools/protocol-test/main.swift 调用 `ParitySelfTest.run()`（不新增 CI step）。

enum ParitySelfTest {
    /// 运行全部断言，返回（断言数, 失败数）。
    static func run() -> (checks: Int, failures: Int) {
        var checks = 0
        var failures = 0

        func expect(_ name: String, _ condition: Bool, _ detail: String = "") {
            checks += 1
            if condition {
                print("PASS  \(name)\(detail.isEmpty ? "" : " — \(detail)")")
            } else {
                failures += 1
                print("FAIL  \(name)\(detail.isEmpty ? "" : " — \(detail)")")
            }
        }

        // MARK: - 1. 版本清单模型

        expect(
            "渠道归一：release/snapshot/pending/unobfuscated/old_beta/old_alpha/未知",
            VersionFilterEngine.channel(fromType: "release") == .release
                && VersionFilterEngine.channel(fromType: "snapshot") == .snapshot
                && VersionFilterEngine.channel(fromType: "pending") == .pending
                && VersionFilterEngine.channel(fromType: "unobfuscated") == .unobfuscated
                && VersionFilterEngine.channel(fromType: "old_beta") == .oldBeta
                && VersionFilterEngine.channel(fromType: "old_alpha") == .oldAlpha
                && VersionFilterEngine.channel(fromType: "whatever") == .unknown
        )

        func entry(_ id: String, _ type: String, _ dayOffset: TimeInterval) -> GameVersionEntry {
            GameVersionEntry(
                identifier: id,
                channel: VersionFilterEngine.channel(fromType: type),
                publishedAt: Date(timeIntervalSince1970: dayOffset),
                manifestURL: "https://piston-meta.mojang.com/v1/packages/sha/\(id).json"
            )
        }

        let releaseEntry = entry("1.20.1", "release", 1000)
        let snapshotEntry = entry("24w40a", "snapshot", 2000)
        let aprilEntry = entry("23w13a_or_b", "snapshot", 3000)
        let pendingEntry = entry("24w99a", "pending", 4000)
        let unobfuscatedEntry = entry("24w98a", "unobfuscated", 5000)
        let oldBetaEntry = entry("b1.7.3", "old_beta", 500)
        let oldAlphaEntry = entry("a1.2.6", "old_alpha", 400)

        // 用例：四类标签各自正确
        let releaseTags = VersionFilterEngine.tags(for: releaseEntry)
        expect(
            "正式版条目只带 release 标签",
            releaseTags == Set([VersionTag.release]),
            "\(releaseTags.map { $0.rawValue })"
        )
        let snapshotTags = VersionFilterEngine.tags(for: snapshotEntry)
        expect(
            "快照条目带 snapshot 标签",
            snapshotTags == Set([VersionTag.snapshot]),
            "\(snapshotTags.map { $0.rawValue })"
        )
        let aprilTags = VersionFilterEngine.tags(for: aprilEntry)
        expect(
            "愚人节快照同时带 snapshot 与 aprilFools 标签",
            aprilTags == Set([VersionTag.snapshot, VersionTag.aprilFools]),
            "\(aprilTags.map { $0.rawValue }.sorted())"
        )
        expect(
            "pending / unobfuscated 也算快照过滤",
            VersionFilterEngine.tags(for: pendingEntry) == Set([VersionTag.snapshot])
                && VersionFilterEngine.tags(for: unobfuscatedEntry) == Set([VersionTag.snapshot])
        )
        expect(
            "old_beta / old_alpha 都归入旧版过滤",
            VersionFilterEngine.tags(for: oldBetaEntry) == Set([VersionTag.old])
                && VersionFilterEngine.tags(for: oldAlphaEntry) == Set([VersionTag.old])
        )

        // 用例：愚人节版本识别（已知集合 + 版本号规则）
        let knownAprilFools = ["15w14a", "1.rv-pre1", "3D Shareware v1.34", "20w14infinite",
                               "22w13oneblockatatime", "23w13a_or_b", "24w14potato", "25w14craftmine"]
        expect(
            "愚人节识别：8 个已知版本全部命中",
            knownAprilFools.allSatisfy { VersionFilterEngine.isAprilFools(id: $0) },
            knownAprilFools.filter { !VersionFilterEngine.isAprilFools(id: $0) }.joined(separator: ",")
        )
        expect(
            "愚人节识别：规则命中（_a_or_b 后缀 / oneblockatatime / craftmine / infinite / shareware）",
            VersionFilterEngine.isAprilFools(id: "26w13a_or_b")
                && VersionFilterEngine.isAprilFools(id: "22w13oneblockatatime")
                && VersionFilterEngine.isAprilFools(id: "25w14CraftMine")
                && VersionFilterEngine.isAprilFools(id: "20w14Infinite")
                && VersionFilterEngine.isAprilFools(id: "3D Shareware v1.34")
        )
        expect(
            "愚人节识别：正常版本不误判",
            !VersionFilterEngine.isAprilFools(id: "1.20.1")
                && !VersionFilterEngine.isAprilFools(id: "24w40a")
                && !VersionFilterEngine.isAprilFools(id: "1.21.4")
        )

        // 用例：四类过滤可叠加
        let allEntries = [
            releaseEntry, snapshotEntry, aprilEntry, pendingEntry, unobfuscatedEntry, oldBetaEntry, oldAlphaEntry
        ]
        expect("默认过滤只勾正式版", VersionFilter.default == [.release])
        let defaultResult = VersionFilterEngine.apply(filter: .default, keyword: "", to: allEntries)
        expect(
            "默认过滤只返回正式版（1 条）",
            defaultResult.count == 1 && defaultResult.first?.identifier == "1.20.1",
            "count=\(defaultResult.count)"
        )
        let stacked = VersionFilterEngine.apply(filter: [.release, .old], keyword: "", to: allEntries)
        expect(
            "正式版 + 旧版可叠加（3 条）",
            stacked.count == 3,
            "count=\(stacked.count)"
        )
        let snapshotOnly = VersionFilterEngine.apply(filter: [.snapshot], keyword: "", to: allEntries)
        expect(
            "快照过滤覆盖 snapshot / pending / unobfuscated / 愚人节快照（4 条）",
            snapshotOnly.count == 4,
            "count=\(snapshotOnly.count)"
        )
        let aprilOnly = VersionFilterEngine.apply(filter: [.aprilFools], keyword: "", to: allEntries)
        expect(
            "愚人节过滤只命中愚人节条目（1 条）",
            aprilOnly.count == 1 && aprilOnly.first?.identifier == "23w13a_or_b",
            "count=\(aprilOnly.count)"
        )
        let emptyFilter = VersionFilterEngine.apply(filter: [], keyword: "", to: allEntries)
        expect("过滤器为空时无结果（不静默全量返回）", emptyFilter.isEmpty)
        let allFour = VersionFilterEngine.apply(filter: .all, keyword: "", to: allEntries)
        expect("四类全选返回全部条目（7 条）", allFour.count == 7, "count=\(allFour.count)")

        // 用例：关键词搜索（大小写不敏感、空关键词不过滤）
        let keywordResult = VersionFilterEngine.apply(filter: .default, keyword: " 1.20 ", to: allEntries)
        expect(
            "关键词去空白后匹配版本号",
            keywordResult.count == 1 && keywordResult.first?.identifier == "1.20.1",
            "count=\(keywordResult.count)"
        )
        let upperKeyword = VersionFilterEngine.apply(filter: [.old], keyword: "B1.7", to: allEntries)
        expect(
            "关键词大小写不敏感",
            upperKeyword.count == 1 && upperKeyword.first?.identifier == "b1.7.3",
            "count=\(upperKeyword.count)"
        )
        let blankKeyword = VersionFilterEngine.apply(filter: .default, keyword: "   ", to: allEntries)
        expect("空关键词不过滤", blankKeyword.count == 1)

        // 用例：排序为发布日期倒序
        let sorted = VersionFilterEngine.sort(allEntries)
        let sortedIDs = sorted.map { $0.identifier }
        expect(
            "排序：发布日期倒序",
            sortedIDs.first == "24w98a" && sortedIDs.last == "a1.2.6",
            "\(sortedIDs.first ?? "nil") → \(sortedIDs.last ?? "nil")"
        )
        let descending = zip(sorted, sorted.dropFirst()).allSatisfy { pair in
            pair.0.publishedAt >= pair.1.publishedAt
        }
        expect("排序：整体单调不增", descending)

        // 用例：不设条数上限（历史实现里的 100 条截断必须消失）
        var manyEntries: [GameVersionEntry] = []
        for index in 0..<150 {
            manyEntries.append(entry("1.0.\(index)", "release", TimeInterval(index)))
        }
        let manyResult = VersionFilterEngine.apply(filter: .default, keyword: "", to: manyEntries)
        expect(
            "清单不做 100 条截断（150 条全返回）",
            manyResult.count == 150,
            "count=\(manyResult.count)"
        )

        // 用例：条目保留真实 url（安装靠它）
        expect(
            "条目保留 manifestURL（不再丢弃 url 字段）",
            releaseEntry.manifestURL.hasSuffix("/1.20.1.json")
                && releaseEntry.manifestURL.hasPrefix("https://")
        )

        // 用例：快照编解码往返（缓存落盘用）
        let snapshotToEncode = VersionCatalogSnapshot(
            entries: [releaseEntry, oldAlphaEntry],
            source: .cache,
            fetchedAt: Date(timeIntervalSince1970: 12345),
            latestRelease: "1.20.1",
            latestSnapshot: "24w98a"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoded = try? encoder.encode(snapshotToEncode)
        let decoded = encoded.flatMap { try? decoder.decode(VersionCatalogSnapshot.self, from: $0) }
        expect(
            "清单快照可编解码往返（含来源标记）",
            decoded?.entries.count == 2 && decoded?.source == .cache && decoded?.latestRelease == "1.20.1",
            decoded == nil ? "解码失败" : "source=\(decoded?.source.rawValue ?? "nil")"
        )
        expect(
            "来源文案：缓存必须明确标注「缓存」",
            VersionCatalogSource.cache.displayName == "缓存"
                && VersionCatalogSource.bmcl.displayName == "BMCL 镜像"
                && VersionCatalogSource.official.displayName == "官方"
        )

        // MARK: - 2. 认证协议层

        // 2.1 设备码请求体
        let deviceBody = AuthProtocol.deviceCodeBody(clientId: "test-client-id")
        expect(
            "设备码请求体：client_id + XboxLive.signin offline_access",
            deviceBody["client_id"] == "test-client-id"
                && deviceBody["scope"] == "XboxLive.signin offline_access"
        )
        let deviceTokenBody = AuthProtocol.deviceCodeTokenBody(clientId: "c", deviceCode: "d")
        expect(
            "设备码轮询请求体：grant_type=device_code + client_id + device_code",
            deviceTokenBody["grant_type"] == "urn:ietf:params:oauth:grant-type:device_code"
                && deviceTokenBody["client_id"] == "c"
                && deviceTokenBody["device_code"] == "d"
        )
        let refreshBody = AuthProtocol.refreshTokenBody(clientId: "c", refreshToken: "r")
        expect(
            "刷新请求体：grant_type=refresh_token",
            refreshBody["grant_type"] == "refresh_token"
                && refreshBody["client_id"] == "c"
                && refreshBody["refresh_token"] == "r"
        )

        // 2.2 Xbox Live / XSTS / Minecraft 请求体
        let xboxBody = AuthProtocol.xboxLiveBody(liveAccessToken: "live-token")
        let xboxProperties = xboxBody["Properties"] as? [String: Any]
        expect(
            "Xbox Live 请求体：RpsTicket 带 d= 前缀 + AuthMethod=RPS",
            (xboxProperties?["RpsTicket"] as? String) == "d=live-token"
                && (xboxProperties?["AuthMethod"] as? String) == "RPS"
                && (xboxBody["RelyingParty"] as? String) == "http://auth.xboxlive.com"
                && (xboxBody["TokenType"] as? String) == "JWT"
        )
        let xstsBody = AuthProtocol.xstsBody(xboxToken: "xbox-token")
        let xstsProperties = xstsBody["Properties"] as? [String: Any]
        expect(
            "XSTS 请求体：RETAIL 沙箱 + Minecraft 依赖方",
            (xstsProperties?["SandboxId"] as? String) == "RETAIL"
                && (xstsProperties?["UserTokens"] as? [String]) == ["xbox-token"]
                && (xstsBody["RelyingParty"] as? String) == "rp://api.minecraftservices.com/"
        )
        expect(
            "identityToken 拼接为 XBL3.0 x=<uhs>;<xsts>",
            AuthProtocol.identityToken(userHash: "uhs123", xstsToken: "xsts456") == "XBL3.0 x=uhs123;xsts456"
        )
        let mcLoginBody = AuthProtocol.minecraftLoginBody(userHash: "uhs123", xstsToken: "xsts456")
        expect(
            "Minecraft 登录请求体只带 identityToken",
            mcLoginBody["identityToken"] == "XBL3.0 x=uhs123;xsts456" && mcLoginBody.count == 1
        )

        // 2.3 设备码响应解析
        let deviceJSON = """
        {"user_code":"ABC123","device_code":"dev-code","verification_uri":"https://microsoft.com/devicelogin","interval":5,"expires_in":900,"message":"hi"}
        """
        let now = Date(timeIntervalSince1970: 1_000_000)
        switch AuthProtocol.parseDeviceCode(Data(deviceJSON.utf8), now: now) {
        case .failure(let error):
            expect("设备码响应解析成功", false, error.code)
        case .success(let session):
            expect(
                "设备码响应解析：验证码 / 校验地址 / 间隔 / 有效期",
                session.userCode == "ABC123"
                    && session.deviceCode == "dev-code"
                    && session.verificationUri == "https://microsoft.com/devicelogin"
                    && session.interval == 5
                    && abs(session.expiresAt.timeIntervalSince(now) - 900) < 0.001,
                "code=\(session.userCode)"
            )
        }
        switch AuthProtocol.parseDeviceCode(Data("{\"error\":\"unauthorized_client\"}".utf8), now: now) {
        case .failure(let error):
            expect(
                "设备码响应：unauthorized_client → 提示开启公共客户端流",
                error.code == "OAUTH_CLIENT_NOT_PUBLIC" && error.reason.contains("公共客户端"),
                error.code
            )
        case .success:
            expect("设备码响应：unauthorized_client 必须失败", false)
        }

        // 2.4 轮询结果解析
        expect(
            "轮询：authorization_pending → pending",
            ifCasePending(AuthProtocol.parseTokenPoll(Data("{\"error\":\"authorization_pending\"}".utf8), statusCode: 400, now: now))
        )
        expect(
            "轮询：slow_down → slowDown",
            ifCaseSlowDown(AuthProtocol.parseTokenPoll(Data("{\"error\":\"slow_down\"}".utf8), statusCode: 400, now: now))
        )
        switch AuthProtocol.parseTokenPoll(Data("{\"error\":\"expired_token\"}".utf8), statusCode: 400, now: now) {
        case .failure(let error):
            expect("轮询：expired_token → DEVICE_CODE_EXPIRED", error.code == "DEVICE_CODE_EXPIRED", error.code)
        default:
            expect("轮询：expired_token 必须终止", false)
        }
        switch AuthProtocol.parseTokenPoll(Data("{\"error\":\"access_denied\"}".utf8), statusCode: 400, now: now) {
        case .failure(let error):
            expect("轮询：access_denied → DEVICE_CODE_DENIED", error.code == "DEVICE_CODE_DENIED", error.code)
        default:
            expect("轮询：access_denied 必须终止", false)
        }
        let tokenJSON = "{\"access_token\":\"live-access\",\"refresh_token\":\"live-refresh\",\"expires_in\":3600}"
        switch AuthProtocol.parseTokenPoll(Data(tokenJSON.utf8), statusCode: 200, now: now) {
        case .token(let pair):
            expect(
                "轮询：拿到 live 令牌对",
                pair.liveAccessToken == "live-access" && pair.liveRefreshToken == "live-refresh"
            )
        default:
            expect("轮询：token 响应应解析成令牌对", false)
        }

        // 2.5 轮询间隔
        expect(
            "轮询间隔：pending 保持不变，slow_down 加 5 秒，上限 60 秒",
            AuthProtocol.nextInterval(current: 5, outcome: .pending) == 5
                && AuthProtocol.nextInterval(current: 5, outcome: .slowDown) == 10
                && AuthProtocol.nextInterval(current: 58, outcome: .slowDown) == 60,
            "slow=\(AuthProtocol.nextInterval(current: 5, outcome: .slowDown))"
        )

        // 2.6 XSTS 错误码映射
        let xerrCases: [(Int64, String)] = [
            (2148916233, "XSTS_NO_XBOX_ACCOUNT"),
            (2148916238, "XSTS_CHILD_ACCOUNT"),
            (2148916235, "XSTS_REGION_UNSUPPORTED"),
            (2148916227, "XSTS_ACCOUNT_BANNED")
        ]
        let mappedCodes = xerrCases.map { AuthProtocol.mapXstsError(xerr: $0.0, httpStatus: 401).code }
        expect(
            "XSTS 错误码映射：33 / 38 / 35 / 27 四个码各自给人话",
            mappedCodes == xerrCases.map { $0.1 },
            mappedCodes.joined(separator: ",")
        )
        expect(
            "XSTS 错误码映射：401 且无 XErr → 响应异常",
            AuthProtocol.mapXstsError(xerr: nil, httpStatus: 401).code == "XSTS_AUTH_REJECTED"
                && AuthProtocol.mapXstsError(xerr: 999, httpStatus: 401).code == "XSTS_AUTH_REJECTED"
        )

        // 2.7 Xbox / XSTS 响应解析
        let xboxJSON = "{\"Token\":\"xbox-token\",\"DisplayClaims\":{\"xui\":[{\"uhs\":\"uhs-value\"}]}}"
        switch AuthProtocol.parseXboxAuth(Data(xboxJSON.utf8), statusCode: 200, expectedUserHash: nil) {
        case .success(let outcome):
            expect(
                "Xbox 响应解析：Token + DisplayClaims.xui[0].uhs",
                outcome.token == "xbox-token" && outcome.userHash == "uhs-value",
                outcome.userHash
            )
        case .failure(let error):
            expect("Xbox 响应解析成功", false, error.code)
        }
        switch AuthProtocol.parseXboxAuth(Data(xboxJSON.utf8), statusCode: 200, expectedUserHash: "other-uhs") {
        case .failure(let error):
            expect(
                "XSTS uhs 与 Xbox 步不一致 → 响应异常",
                error.code == "XSTS_RESPONSE_MALFORMED" && error.reason.contains("不一致"),
                error.code
            )
        case .success:
            expect("XSTS uhs 不一致必须报错", false)
        }
        switch AuthProtocol.parseXboxAuth(Data("{\"XErr\":2148916233}".utf8), statusCode: 401, expectedUserHash: nil) {
        case .failure(let error):
            expect("XSTS 401 + XErr 走人话映射", error.code == "XSTS_NO_XBOX_ACCOUNT", error.code)
        case .success:
            expect("XSTS 401 必须失败", false)
        }

        // 2.8 Minecraft 登录 / 档案 / 拥有校验
        let mcJSON = "{\"access_token\":\"mc-token\",\"token_type\":\"Bearer\",\"expires_in\":86400}"
        switch AuthProtocol.parseMinecraftLogin(Data(mcJSON.utf8), statusCode: 200, now: now) {
        case .success(let parsed):
            expect(
                "Minecraft 登录解析：token + expiresAt = now + expires_in",
                parsed.accessToken == "mc-token"
                    && parsed.tokenType == "Bearer"
                    && abs(parsed.expiresAt.timeIntervalSince(now) - 86400) < 0.001
            )
        case .failure(let error):
            expect("Minecraft 登录解析成功", false, error.code)
        }
        switch AuthProtocol.parseProfile(Data("{\"id\":\"uuid-1\",\"name\":\"Steve\"}".utf8), statusCode: 200) {
        case .success(let profile):
            expect(
                "档案解析：id(uuid) + name",
                profile.uuid == "uuid-1" && profile.name == "Steve"
            )
        case .failure(let error):
            expect("档案解析成功", false, error.code)
        }
        expect(
            "拥有校验失败文案：未拥有游戏",
            AuthProtocol.mapOwnershipFailure(statusCode: 404).reason.contains("未检测到该账号拥有 Minecraft")
                && AuthProtocol.mapOwnershipFailure(statusCode: 404).code == "OWNERSHIP_MISSING"
        )

        // 2.9 外置登录请求体与解析
        let yggBody = AuthProtocol.yggdrasilAuthenticateBody(username: "u", password: "p", clientToken: "ct")
        expect(
            "外置登录请求体：username/password/clientToken + requestUser",
            (yggBody["username"] as? String) == "u"
                && (yggBody["password"] as? String) == "p"
                && (yggBody["clientToken"] as? String) == "ct"
                && (yggBody["requestUser"] as? Bool) == true
        )
        let yggRefresh = AuthProtocol.yggdrasilRefreshBody(accessToken: "a", clientToken: "c")
        expect(
            "外置刷新请求体：accessToken + clientToken",
            yggRefresh["accessToken"] == "a" && yggRefresh["clientToken"] == "c"
        )
        let yggValidate = AuthProtocol.yggdrasilValidateBody(accessToken: "a", clientToken: "c")
        expect(
            "外置校验请求体：accessToken + clientToken",
            yggValidate["accessToken"] == "a" && yggValidate["clientToken"] == "c"
        )
        let yggAuthJSON = """
        {"accessToken":"ygg-access","clientToken":"ygg-client","availableProfiles":[{"id":"p1","name":"Alice"},{"id":"p2","name":"Bob"}],"selectedProfile":{"id":"p1","name":"Alice"}}
        """
        switch AuthProtocol.parseYggdrasilAuth(Data(yggAuthJSON.utf8), statusCode: 200) {
        case .success(let outcome):
            expect(
                "外置登录解析：多角色（2 个）+ 选中角色 + 真令牌",
                outcome.accessToken == "ygg-access"
                    && outcome.availableProfiles.count == 2
                    && outcome.selectedProfile?.name == "Alice",
                "profiles=\(outcome.availableProfiles.count)"
            )
        case .failure(let error):
            expect("外置登录解析成功", false, error.code)
        }
        switch AuthProtocol.parseYggdrasilAuth(Data("{\"error\":\"ForbiddenOperationException\"}".utf8), statusCode: 403) {
        case .failure(let error):
            expect("外置登录 403 → AUTH_REJECTED", error.code == "AUTH_REJECTED", error.code)
        case .success:
            expect("外置登录 403 必须失败", false)
        }
        switch AuthProtocol.parseYggdrasilRefresh(Data("{\"accessToken\":\"new-access\"}".utf8), statusCode: 200) {
        case .success(let session):
            expect("外置刷新解析：拿到新令牌", session.accessToken == "new-access")
        case .failure(let error):
            expect("外置刷新解析成功", false, error.code)
        }
        switch AuthProtocol.parseYggdrasilRefresh(Data("{}".utf8), statusCode: 403) {
        case .failure(let error):
            expect(
                "外置刷新 403 → REFRESH_TOKEN_EXPIRED（提示重新登录）",
                error.code == "REFRESH_TOKEN_EXPIRED" && error.reason.contains("重新登录"),
                error.code
            )
        case .success:
            expect("外置刷新 403 必须失败", false)
        }
        switch AuthProtocol.parseYggdrasilValidate(Data(), statusCode: 204) {
        case .success(let valid):
            expect("外置校验 204 → 令牌有效", valid == true)
        case .failure:
            expect("外置校验 204 应判有效", false)
        }
        switch AuthProtocol.parseYggdrasilValidate(Data(), statusCode: 403) {
        case .success(let valid):
            expect("外置校验 403 → 令牌无效（不当作网络错误）", valid == false)
        case .failure:
            expect("外置校验 403 应判无效", false)
        }
        let firstToken = AuthProtocol.newClientToken()
        let secondToken = AuthProtocol.newClientToken()
        expect(
            "clientToken 按账户生成：非空且两次不同（不再用单例常量）",
            !firstToken.isEmpty && firstToken != secondToken,
            "\(firstToken.prefix(8))…"
        )

        // 2.10 阶段文案齐全（五段交换 + 设备码 + 刷新）
        let stageLabels = MicrosoftAuthStage.allCases.map { $0.label }
        expect(
            "阶段文案：8 个阶段都有中文进度文案",
            MicrosoftAuthStage.allCases.count == 8
                && stageLabels.allSatisfy { !$0.isEmpty && $0.contains("…") }
                && MicrosoftAuthStage.xbox.label.contains("Xbox")
                && MicrosoftAuthStage.xsts.label.contains("XSTS")
                && MicrosoftAuthStage.minecraft.label.contains("Minecraft")
                && MicrosoftAuthStage.ownership.label.contains("拥有")
                && MicrosoftAuthStage.profile.label.contains("档案"),
            "\(stageLabels.count) 条"
        )

        // 2.11 端点常量（只含地址，不含任何凭据）
        expect(
            "端点常量：微软五个端点 + 两个 Minecraft 端点",
            AuthProtocol.deviceCodeEndpoint.hasSuffix("/consumers/oauth2/v2.0/devicecode")
                && AuthProtocol.tokenEndpoint.hasSuffix("/consumers/oauth2/v2.0/token")
                && AuthProtocol.xboxLiveEndpoint == "https://user.auth.xboxlive.com/user/authenticate"
                && AuthProtocol.xstsEndpoint == "https://xsts.auth.xboxlive.com/xsts/authorize"
                && AuthProtocol.minecraftLoginEndpoint == "https://api.minecraftservices.com/authentication/login_with_xbox"
                && AuthProtocol.entitlementsEndpoint == "https://api.minecraftservices.com/entitlements/mcstore"
                && AuthProtocol.profileEndpoint == "https://api.minecraftservices.com/minecraft/profile"
        )

        // MARK: - 3. 壳层模型

        expect(
            "侧边栏只有 6 项（启动 / 管理 / 下载 / 控制器 / 联机 / 设置）",
            ShellPage.sidebarItems.count == 6
                && ShellPage.sidebarItems == [.launch, .manage, .download, .controller, .multiplayer, .setting],
            ShellPage.sidebarItems.map { $0.rawValue }.joined(separator: ",")
        )
        expect(
            "账户页与版本页不是侧边栏项",
            !ShellPage.account.isSidebarItem && !ShellPage.version.isSidebarItem
                && ShellPage.launch.isSidebarItem && ShellPage.setting.isSidebarItem
        )
        expect(
            "壳层共 8 个页面且都有中文标题与图标",
            ShellPage.allCases.count == 8
                && ShellPage.allCases.allSatisfy { !$0.title.isEmpty && !$0.iconName.isEmpty }
        )
        expect(
            "布局模式阈值：699 为紧凑、700 为三栏",
            ShellLayoutMode.resolve(width: 699) == .compact
                && ShellLayoutMode.resolve(width: 700) == .threeColumn
                && ShellLayoutMode.resolve(width: 375) == .compact
                && ShellLayoutMode.resolve(width: 1024) == .threeColumn
        )
        let manageWithoutProfile = ShellRoute.destination(for: .manage, hasSelectedProfile: false)
        expect(
            "管理页无选中实例 → 回退版本页并给一行提示",
            manageWithoutProfile.page == .version
                && manageWithoutProfile.notice == "尚无选中实例"
                && manageWithoutProfile.notice == ShellRoute.noSelectedProfileNotice,
            "notice=\(manageWithoutProfile.notice ?? "nil")"
        )
        let manageWithProfile = ShellRoute.destination(for: .manage, hasSelectedProfile: true)
        expect(
            "管理页有选中实例 → 停在管理页且无提示",
            manageWithProfile.page == .manage && manageWithProfile.notice == nil
        )
        let launchRoute = ShellRoute.destination(for: .launch, hasSelectedProfile: false)
        expect(
            "其它页面不受选中实例影响",
            launchRoute.page == .launch && launchRoute.notice == nil
                && ShellRoute.destination(for: .download, hasSelectedProfile: false).page == .download
                && ShellRoute.destination(for: .account, hasSelectedProfile: false).page == .account
        )

        return (checks, failures)
    }

    // MARK: - 模式匹配的小工具（把 switch 判断压成布尔表达式）

    private static func ifCasePending(_ outcome: TokenPollOutcome) -> Bool {
        if case .pending = outcome { return true }
        return false
    }

    private static func ifCaseSlowDown(_ outcome: TokenPollOutcome) -> Bool {
        if case .slowDown = outcome { return true }
        return false
    }
}
