# FCL-CE iOS 版「全量对齐安卓版」增量 PRD（简单 PRD）

## 1. 项目信息

| 项目 | 内容 |
|---|---|
| 文档版本 | v1.0（简单 PRD / 不含竞品与市场分析） |
| 日期 | 2027-01-02 |
| 作者 | 许清楚（Xu）· 产品经理 |
| 需求来源 | 主理人齐活林派发；用户原话「ipa更新支持所以版本ui布居什么的直接变得和安卓版一样支持第三方认证账号登录和正版账号登录」 |
| 目标工程 | `/workspace/FCL-iOS`（Swift 5.9 / SwiftUI，179 个 Swift 文件，最低 iOS 15.0，当前 `App/Info.plist` = 0.3.8 / build 41，URL scheme `fclce`） |
| 对照基线 | `/workspace/FCL`（Android，`FCL/build.gradle.kts` = versionCode 44 / 0.3.9） |
| 编程语言 | Swift + SwiftUI（沿用现工程，不引入第三方 Swift 包；文件由 `project.yml` 按 `Features/`、`Core/` 目录整体纳入，新增文件无需改 project.yml） |
| 项目名 | `fcl-ios-android-parity` |
| 本轮范围 | **只落盘本 PRD**；不改任何源码、不改版本号、不改 CI |

### 1.1 用户需求复述（已澄清为三项）

1. **支持所有 Minecraft 游戏版本**：接入官方 / BMCL 版本清单，提供完整版本列表，任意版本都能安装并进入版本页。
2. **UI 布局完整对齐安卓版**：主导航改为安卓侧边栏；启动 / 版本 / 下载 / 管理 / 账户 / 联机 / 设置逐页按安卓版布局重做（不是只改配色）。
3. **三类账户登录全部打通**：微软正版 OAuth 贯通（真实令牌交换与刷新，去掉占位失败）+ 第三方认证 / 外置登录（authlib-injector / Yggdrasil）完善 + 离线账户（命名 / 皮肤编辑等）。

### 1.2 现状差距（逐文件读码结论，作为需求依据）

| 事实（代码位置） | 说明 |
|---|---|
| `App/ContentView.swift:14-31` | 根视图是 `TabView` + 8 个 `.tabItem`（启动/版本/下载/管理/账户/联机/工具/设置），无侧边栏、无标题、无右列面板 |
| `Core/Services/AuthService.swift:77-85` | 授权码回调里**固定**返回 `.failed("OAUTH_EXCHANGE_PENDING")`，注释写明「令牌交换需真机 spike」——微软登录目前永远走不到成功分支 |
| `Core/Services/AuthService.swift:92-103` | `refresh(account:)` 固定返回 `.failure("REFRESH_PENDING")`，无任何网络请求 |
| `Core/Models/Account.swift` | `Account` 只有 `accessToken`，**没有 `refreshToken` 字段**（`Core/Services/KeychainStore.swift:7` 注释亦确认）；`amethystProfileId` 直接复用 `identifier`，未区分 Xbox UHS / 真实 profile UUID |
| `Core/Services/YggdrasilAuthService.swift:97-107` | `makeAccount` 把 `accessToken` 写成 `""`（空串）——外置登录拿到的真令牌**从未落库** |
| `Core/Services/YggdrasilAuthService.swift:110-121` | `refresh` 为占位 TODO，未请求 `/authserver/refresh`；`clientToken` 是单例常量，多账户会共用 |
| `Features/Accounts/AccountListView.swift:72-78` | 离线账户按钮直接命名 `Player\(count+1)`，**没有命名输入框** |
| `Features/Accounts/AccountListView.swift` | 账户行只有名称+类型+checkmark；无头像 / 刷新令牌 / 复制 UUID / 编辑 / 皮肤入口；无「创建账户」侧列 |
| `Core/Services/DownloadService.swift:37-72` | 全仓唯一真实清单入口 `fetchCatalog(filter:)`：写死 `piston-meta.mojang.com/mc/game/version_manifest_v2.json`，**无 BMCL 回退**，`.prefix(100)` 截断，`VersionDraft` 只解 `id/type/time` —— **丢弃了每个版本的 `url` 字段**；且 grep 确认**没有任何 UI 调用它** |
| `Core/Services/VersionInstallService.swift:37` | 版本 JSON 地址写死 `https://piston-meta.mojang.com/v1/packages/placeholder/<id>.json`，路径里的 `placeholder` 无法命中真实文件 → 任何版本安装必然在拉清单步失败 |
| `Features/Versions/VersionInstallView.swift:19` | 装版本只能手输版本号 `TextField("版本号（如 1.20.1）")`，无版本列表、无分类、无刷新 |
| `Features/Versions/VersionListView.swift` | 版本页只有本地实例列表 + 搜索 + 收藏筛选 + 右上下拉菜单（新建实例/安装版本）；无版本清单分类 Tab（安卓为 Fabric/Forge/NeoForge/其他）、无刷新键、无渲染器入口 |
| `Core/Services/ManifestParser.swift` | 已能解析 `libraries / assetIndex / downloads.client / inheritsFrom`；`VersionRepository.resolveChain` 已实现继承链合并与循环检测 → **清单解析这层不用重写，缺的是「清单来源」与「安装入口」** |
| `Core/Services/DownloadMirrorService.swift:22-28` | 镜像候选模板仅 `cdn.jsdelivr.net/gh/fclce/mirror@main` 与 `bmclapi2.bangbang93.com`；`fetchCatalog` 未走它 |
| `docs/ios-parity-checklist.md` §2/§10 | V-03 与 A-02 / A-04 自评为 🟡，备注与上述读码结论一致（151 项口径：✅76 / 🟡57 / ⚠️13 / ❌5） |

---

## 2. 产品定义

### 2.1 产品目标（3 个正交目标）

| # | 目标 | 可验证含义 |
|---|---|---|
| G-1 | **版本全覆盖**：iOS 端能列出并安装任意 Minecraft 版本 | 从清单拿到 release / snapshot / old_beta / old_alpha 全部条目（不截断 100 条），选任意一条能完成「版本 JSON → jar → 库 → 注册实例」，并在版本页看到该实例 |
| G-2 | **布局同构**：从 8 个底部 Tab 改成安卓式「左侧竖排侧边栏 + 中间内容页 + 右侧面板（25% 宽）」壳，7 个页面按安卓每页的实际控件与分区重做 | 逐页对照表（§4.1）中「安卓布局特征」每一条在 iOS 有对应控件；不再以「配色不同」充当对齐 |
| G-3 | **三类账户可用**：微软正版 / 外置认证 / 离线三种账户都能真正登录成功并刷新令牌 | 微软走真实 5 段令牌交换、外置登录真令牌落库且能 refresh、离线能自定义命名；三条链路都不再返回 `OAUTH_EXCHANGE_PENDING` / `REFRESH_PENDING` 这类占位失败 |

### 2.2 明确不做什么（边界，写死）

| 不做 | 依据 / 说明 |
|---|---|
| **不承诺「能进游戏」** | 本版只到「安装成功 + 版本页可见 + 账户凭据可用」。`Runtime/RuntimeBridge.start()` 仍恒 `.failure`、`status()` 仍 `.notIntegrated`、`isGameRuntimeReady()` 仍恒 `false`；安装完成的实例依然只能停在启动器层。iOS 运行时（JVM / Metal / JIT / 输入注入）不在本轮，也不因本轮放宽 |
| **不内嵌任何第三方 OAuth Client ID / Secret** | 安卓把 Client ID 放在 `FCL/src/main/res/values/…`（`R.string.oauth_api_key`）并声明 `isPublicClient() == true`；iOS 侧**沿用「用户自备 Client ID」策略**（与现有 `AuthService.swift:44` 的 `OAUTH_CLIENT_ID_MISSING` 文案一致），Client ID 只存本机配置，不随包分发、不写进源码 |
| **不改许可证与署名** | 仍为 GPL-3.0；保留 FCL-Team 署名、官方地址与「社区非官方版」声明（`App/Info.plist` 的 `FCLCEBuildChannel=community-unofficial`、`docs/THIRD_PARTY_NOTICES.md` 不动） |
| **不移植 Android 专属机制** | 插件 APK 页（S-17，清单已标 ❌）、边缘手势抑制（S-19）、通知权限（Android 13+ 专属）、录音权限（S-24）不做 |
| **不改最低系统与包身份** | 最低 iOS 15.0、bundle id `com.fclce.ios`、URL scheme `fclce` 保持不变 |
| **不引入第三方依赖** | 仍纯 Foundation / UIKit / AuthenticationServices / SwiftUI；不新增 Swift Package、不引入 Alamofire / Lottie 等 |
| **不搬运 Android 源码** | 只参考页面结构、字段语义、端点与错误分支，Swift 侧洁净室原创（与既有 `docs/ios-feature-parity-prd.md` 的硬约束一致） |

### 2.3 用户故事

**A 组 · 版本清单（对应需求 1）**

1. 作为玩家，我想在下载页的「游戏」标签里直接看到完整的 Minecraft 版本清单（含正式版 / 快照 / 旧版 / 愚人节），这样我不用背版本号手输，**验收**：打开「下载 → 游戏」，在未输入任何字符时列表即有条目，条数 ≥ 官方清单当前条目数（不被 100 条截断），每条显示版本号与类型。
2. 作为玩家，我想勾选「快照 / 旧版 / 愚人节」筛出平时看不到的版本，这样老整合包 / 老服务器用的版本也能装，**验收**：勾选「旧版」后列表出现 `old_beta`/`old_alpha` 条目；四个筛选可任意组合。
3. 作为玩家，我想点清单里任意一条就开始安装，安装完成回到「版本」页就能看到这个实例，**验收**：选 `1.20.1` 与一个旧版（如 `a1.2.6`）各装一次，两次都在「版本」页出现可点击的实例条目，且 `.minecraft/versions/<id>/<id>.json` 与 jar 文件实存。
4. 作为网络受限的玩家，我想官方清单拉不动时自动走 BMCL 镜像，这样不会一直转圈，**验收**：把官方地址置为不可达（或切换下载源为 BMCL）后刷新清单仍能出结果；两个源都失败时提示具体原因，不停在空列表。

**B 组 · 布局对齐（对应需求 2）**

5. 作为安卓版老用户，我想 iOS 的主导航跟安卓一样是左侧竖排菜单 + 右侧面板，这样我不用重新学，**验收**：主界面底部无 TabView；左侧有「启动 / 管理 / 下载 / 控制器 / 联机 / 设置 + 返回」竖排项；右侧列有「下载进度波浪 + 账户卡片 + 版本卡片 + 启动按钮」。
6. 作为玩家，我想点账户卡片进账户页、点版本卡片进版本页（跟安卓一致），这样导航路径一模一样，**验收**：点右侧账户卡片 → 账户页；点右侧版本卡片 → 版本页；点版本卡片上的齿轮 → 该实例的设置页；侧边栏任一项 → 对应内容页且该项高亮。
7. 作为玩家，我想每个页面内部结构跟安卓一样（下载页 8 个标签、管理页 8 个分区、设置页 4 个分区、账户页左侧创建列 + 右侧卡片列），**验收**：逐条对照 §4.1 表格「iOS 应改成什么」列，无一项缺失。

**C 组 · 三类账户（对应需求 3）**

8. 作为正版玩家，我想用微软账号登录并真的拿到令牌（不是每次都弹「令牌交换需真机 spike」），**验收**：填入自备 Client ID，用手机浏览器完成验证码确认后，账户页出现该微软账户，`playerName` 等于 Minecraft profile 名，令牌写入 Keychain，重启 App 仍是当前账户。
9. 作为正版玩家，我想令牌过期后自动刷新，不用反复登录，**验收**：清除 `accessToken`（或等到过期）后触发刷新，能重新拿到 accessToken（不再返回 `REFRESH_PENDING`），失败时给出「请重新登录」的可读原因。
10. 作为第三方认证（authlib-injector / Yggdrasil）服玩家，我想选服务器、输账号密码、从角色列表里挑一个角色，**验收**：多角色服务器返回 2 个以上 profile 时出现「选择角色」列表，选定后生成的账户 `accessToken` 非空。
11. 作为第三方认证服玩家，我想令牌过期时能刷新而不是重新输密码，**验收**：对已登录外置账户触发刷新，请求 `POST <baseURL>/authserver/refresh`，成功则更新令牌，令牌失效（403）则明确提示重新登录。
12. 作为离线玩家，我想自己给账户命名并改皮肤，**验收**：新建离线账户时能输入名字（不再自动叫 `Player1`）；能在账户卡片里进入皮肤预览 / 换本地皮肤文件 / 切换 Steve·Alex 模型。

---

## 3. 技术规范

### 3.1 需求池

#### P0（Must have —— 不做完就不算「和安卓一样」）

| 编号 | 需求描述 | 验收标准 |
|---|---|---|
| UIX-01 | 用「侧边栏壳」替换 `App/ContentView.swift` 的 `TabView`：左竖排 6 项（启动/管理/下载/控制器/联机/设置）+ 返回项；内容区承载 8 个页面（含账户、版本）；右列 25% 宽面板含下载波浪进度、账户卡片、版本卡片（含齿轮）、启动按钮；页面切换统一淡入 + 上滑 250ms；选中项高亮可单点 | 底部 TabBar 消失；6 项侧边栏可切页且高亮同步；右列卡片按 §4.1 可点；切页有过渡；`UIScale` 六档仍生效 |
| UIX-02 | 启动页按安卓 `ui_main` 重做：公告卡片（标题 + 内容 + 日期 + 「隐藏」按钮）+ 皮肤 3D 预览区（无皮肤时给占位角色，不伪造纹理） | 启动页同时存在公告区与皮肤区；点「隐藏」后公告不再显示（持久化）；皮肤区不显示假皮肤并标注当前为占位 |
| UIX-03 | 版本页按安卓 `page_version_list` 重做：左列（搜索 + 实例列表 + 刷新 + 新建实例 + 渲染器入口）+ 右列（分类 Tab：全部 / Fabric / Forge / NeoForge / 其他 + 版本列表） | 左列 5 个控件齐全；右列有分类 Tab 且能过滤；刷新键触发重新扫描实例 |
| UIX-04 | 下载页按安卓 `ui_download` 重做：8 个 Material 风格标签（游戏 / 整合包 / 模组 / 蓝图 / 资源包 / 世界 / 光影 / 收藏）+ 内容页；**「安装版本」入口从版本页菜单迁移到「游戏」标签** | 8 标签顺序与安卓一致（现 `SourceCatalogService.Category` 顺序已一致，仅改外观）；「游戏」标签内为版本清单页；版本页菜单不再有「安装版本」 |
| UIX-05 | 管理页按安卓 `ui_manage` 重做：8 个分区标签（游戏设置 / 管理 / 安装器 / 模组 / 世界 / 资源包 / 光影 / 蓝图），每分区对应现有一级列表 | 8 分区可切换；现有 `ModListView`/`WorldListView`/`ShaderPackListView` 等挂在对应分区下；「游戏设置」「安装器」两个新分区有内容或明确空态说明 |
| UIX-06 | 账户页按安卓 `ui_account` 重做：左列 30%（「创建账户」标题 + 离线 + 微软 + 认证服务器列表 + 添加认证服务器）+ 右列 70%（账户卡片列表，卡片含选中圆点 / 头像 / 名称 / 类型 / 皮肤 / 刷新 / 复制 UUID / 编辑 / 删除） | 左列四个入口齐全；右列卡片至少含头像、名称、类型、选中态；「复制 UUID」「删除」可用；不同 kind 的卡片副标题显示不同来源（微软 / 离线 / 服务器名） |
| UIX-07 | 联机页按安卓 `ui_multiplayer` 重做：左列（陶瓦 / 红石 / 关于） + 启用多人联机开关 + 教程按钮（开房 / 加入） + 红石节点区 + 导出日志分享 | 页面存在左列三入口与「启用多人联机」开关；教程有开房/加入两份；日志导出仍弹系统分享（不回归为只提示文件名） |
| UIX-08 | 设置页按安卓 `ui_setting` 重做：4 个分区标签（全局游戏设置 / 启动器 / 插件 / 关于），插件分区明确标注 iOS 不支持并说明原因（不留空 Tab） | 4 分区可切换；「全局游戏设置」承载现有渲染器/内存/分辨率项，「启动器」承载外观/主题/UI 缩放等，「关于」承载合规章节；插件分区有明确不可用说明 |
| AUTH-01 | 微软登录改为**设备码流程**（对齐安卓 `OAuth.MICROSOFT` + `GrantFlow.DEVICE`）：`POST consumers/oauth2/v2.0/devicecode` 取 `user_code`/`verification_uri`/`interval`，展示可复制验证码 + 「打开浏览器」按钮，按 `interval` 轮询 `consumers/oauth2/v2.0/token`，支持取消 | 未配置 Client ID 时给明确引导（不静默失败）；验证码可复制；轮询中显示「等待浏览器确认…」；取消后立刻停轮询；成功后进入交换链 |
| AUTH-02 | 实现真实令牌交换链（对齐安卓 `MicrosoftService.authenticateViaLiveAccessToken`）：① Xbox Live `user.auth.xboxlive.com/user/authenticate`（RpsTicket=`d=<ms accessToken>`）→ 取 `displayClaims.xui[0].uhs`；② XSTS `xsts.auth.xboxlive.com/xsts/authorize`（RelyingParty=`rp://api.minecraftservices.com/`）且校验 `uhs` 一致；③ `api.minecraftservices.com/authentication/login_with_xbox`（identityToken=`XBL3.0 x=<uhs>;<xstsToken>`）→ MC accessToken + `expiresIn`；④ `GET entitlements/mcstore` 校验拥有游戏；⑤ `GET minecraft/profile` 取 uuid / name | 五段逐段有进度文案（对应 Xbox / XSTS / Minecraft / 拥有校验 / 资料）；任一段失败映射成人话（如 XSTS 无 Xbox 账号、未成年账号、未购买游戏）；成功后 Account 的 `playerName` = profile name、`playerName` 与 `identifier` 落到真实 profile UUID |
| AUTH-03 | `Account` 模型新增 `refreshToken`（Codable 兼容旧 JSON，缺失为 nil）；Keychain 存 accessToken + refreshToken（仍 service=`com.fclce.ios.accounts`）；实现真实刷新：`grant_type=refresh_token` 换新对 → 重跑 AUTH-02 的 5 段 → 回写；令牌到期前自动刷新 + 卡片「刷新」按钮手动刷新 | `refresh` 不再返回 `REFRESH_PENDING`；刷新成功令牌更新且 `tokenExpiresAt` 前移；403/无效 refresh token 时提示重新登录；日志与诊断包中不出现明文 token（沿用现有脱敏断言） |
| AUTH-04 | 外置登录补全：`authenticate` 响应中的 `accessToken`/`clientToken`/`selectedProfile` 真正写入 `Account` 与 Keychain；`clientToken` 改为按账户生成（不再用单例常量）；`refresh` 走 `POST <baseURL>/authserver/refresh`，403 时回退 `validate` 判定并提示重登 | 登录后 `accessToken` 非空且可回读；刷新发起真实请求；403 有可读提示；同一服务器多账户互不串 token |
| AUTH-05 | 外置登录多角色选择：`availableProfiles` > 1 时弹出角色选择（名称 + UUID），选定后写入 `selectedProfile` | 用多角色测试服登录出现角色列表；选定后卡片显示角色名与 UUID；只有 1 个角色时不弹窗直接完成 |
| AUTH-06 | 离线账户命名：新建离线账户弹输入框（非空、去首尾空格、重名提示），默认名不再是 `PlayerN` 硬拼 | 空名被拦；重名给提示；创建后卡片名称 = 输入名 |
| VER-01 | 版本清单服务（双源）：主源 `piston-meta.mojang.com/mc/game/version_manifest_v2.json`，失败/超时回退 BMCL `bmclapi2.bangbang93.com/mc/game/version_manifest.json`，均失败也保留上次成功缓存；**去掉 `.prefix(100)`**，解析保留 `id/type/releaseTime/url` | 冷启动能拿到完整清单（条目数 > 100 且等于源条目数）；官方源置空时能走 BMCL 出结果；两源全败时显示原因而非空列表 |
| VER-02 | 版本 JSON 真实地址：用清单条目的 `url`（而非 `placeholder`）下载版本 JSON，并支持 BMCL 同路径镜像回退；落盘 `versions/<id>/<id>.json`，SHA1 校验（有 `downloads.client.sha1` 时） | 任意版本（含旧版）能拿到 `id`/`libraries`/`assetIndex`/`inheritsFrom` 齐全的 JSON；`placeholder` 字样从代码中消失；继承链条目也能拉到父版本 JSON |
| VER-03 | 安装页版本列表 UI（下载 → 游戏）：勾选式过滤（正式版 / 快照 / 旧版 / 愚人节，可叠加）+ 搜索 + 刷新 + 列表（版本号 + 类型 + 发布日期）+ 加载中 / 失败重试状态；点条目进入安装确认（加载器选择 + 开始安装） | 四个过滤器可叠加过滤且规则与安卓一致（快照选项卡也覆盖 pending/unobfuscated 类；愚人节按版本号规则判定）；搜索即时生效；有加载态与失败重试态 |
| VER-04 | 端到端安装验收：清单 → 版本 JSON → 继承链合并 → jar + libraries + assetIndex 入队 → SHA1 校验 → 注册 `LauncherProfile` → 版本页可见 | 装 1 个正式版 + 1 个旧版 + 1 个快照版，三次均成功注册并在版本页出现；中途断网可重试；磁盘不足仍由 `InstallPreflightService` 拦下并给原因 |

#### P1（Should have —— 追加对齐，可延后到下一版）

| 编号 | 需求描述 | 验收标准 |
|---|---|---|
| UIX-09 | 控制器（工具）页对齐安卓 `ControllerUI`：下载 / 管理 / 仓库 三个子页，现有控件仓库 + 触控布局编辑挂到「管理」 | 三子页可切换；现有 `ControlPaletteView` / `TouchLayoutEditorView` / `LayoutShareView` 入口可达 |
| UIX-10 | 横屏 / iPad 三栏真实并排（右列 25% 固定）+ 设置项「交换菜单」（左右列互换，对应安卓 `swapMenus`） | iPad/横屏侧边栏与右列同时可见；开启「交换菜单」后左右列互换且不遮挡内容 |
| UIX-11 | 右列下载面板（对应安卓 `DownloadSlidePanel`）：有任务时右列顶部波浪进度，点击展开任务面板覆盖右列 | 有下载任务时出现波浪进度；点击展开任务列表；无任务时隐藏 |
| UIX-12 | 切页标题条（安卓 `FCLDynamicIsland` 标题）+ 标题切换动画 | 切页时标题文字随之变化（含账户页/版本页标题） |
| AUTH-07 | 账户卡片完整操作：编辑改名 / 皮肤（本地上传 + 重置 + Steve·Alex 模型）/ 刷新令牌 / 复制 UUID / 删除 | 每个操作有明确成功或失败提示；删除同步清 Keychain |
| AUTH-08 | 皮肤 3D 预览接真实纹理（现 `SkinPreviewService.buildScene` 纹理传 nil）+ 皮肤层/披风显示 | 指定账户皮肤后预览显示真实皮肤；无皮肤时回退占位并标注 |
| AUTH-09 | 披风管理（列表 + 预览） | 有披风时预览可见；接口不可用时明确说明 |
| VER-05 | 加载器真实安装：Fabric / Quilt / Forge / NeoForge / LiteLoader / OptiFine（现 `LoaderInstallService.apply` 只合成 meta 标记，不下载安装脚本与库） | 选 Fabric 装 1.20.1 后库齐全；Forge 走安装器流程；失败给原因 |
| VER-06 | 版本页右列分类 Tab 真实过滤（Fabric / Forge / NeoForge / 其他）依赖加载器版本探测 | Tab 能筛出对应实例；无该加载器实例时给空态 |
| VER-07 | assetIndex 完整下载（含旧版 `resources` 目录兼容） | 现代版 assetIndex 下载并校验；旧版走 legacy 路径 |
| VER-08 | 设置项「版本列表源 / 文件下载源 / 下载线程」从只读文本改为可选控件（S-14） | 三个设置可改并持久化，`fetchCatalog` 实际读取所选项 |
| VER-09 | 清单与版本 JSON 磁盘缓存（离线可列出上次清单、标「缓存」） | 断网时列表仍能展示并标注来源为缓存 |
| VER-10 | 愚人节版本识别规则（等价安卓 `GameVersionNumber.isAprilFools`） | 已知愚人节版本（如 `23w13a_or_b`、`15w14a`）被正确归入该筛选 |
| VER-11 | 版本图标像素感知加载（V-10 缺口） | 实例卡片显示对应版本图标，缺图标回退通用图标 |

#### P2（Nice to have）

| 编号 | 需求描述 | 验收标准 |
|---|---|---|
| UIX-13 | 右列两指横滑收起 / 展开（安卓手势） | 手势可开关；收起后内容区扩展且皮肤预览位置不跳动 |
| UIX-14 | 侧边栏选中旋转 + 缩放动画（安卓 `playMenuAnim`） | 点击有动画，随「动画速度」设置缩放 |
| UIX-15 | 启动页公告改为远端内容（现为本地/静态） | 远端不可用时回退本地并标注来源 |
| AUTH-10 | 同一微软账号多 profile / 多账户并存时的切换体验优化 | 多账户并存互不影响，切换即时生效 |
| VER-12 | 清单后台增量刷新 + 列表滚顶保持 | 刷新不打断滚动位置；新增版本高亮 |

### 3.2 UI 设计草案 —— 安卓 8 页 → iOS 对照表

> 安卓事实来源：`FCL/src/main/java/com/tungsten/fcl/ui/UIManager.kt`（8 页 ViewPager2）、`.../activity/MainActivity.kt`（菜单驱动）、`res/layout/activity_main.xml`、`ui_*.xml`、`page_*.xml`。
> iPhone 竖屏窄屏下「侧边栏 + 内容 + 右列 25%」三栏不可行，见 §5 问题 Q-01（P0 默认实现：iPad 与横屏三栏照搬；iPhone 竖屏保留图标侧边栏 + 内容区，右列内容折叠进启动页顶部卡片区）。

| # | 安卓页（UIManager 顺序） | 安卓布局特征（读 xml 结论） | iOS 对应页 | iOS 应改成什么 |
|---|---|---|---|---|
| 0 | **MainUI**（启动） | 左：无内容区专属控件；右列由 MainActivity 提供 → 波浪进度 + 账户卡片（52dp 头像 / 名称 / 副标题「添加账户」）+ 版本卡片（30dp 图标 / 版本名跑马灯 / 组件摘要「1.21.1, Forge:47.2.0」/ 齿轮）+ 启动按钮；页面内 = 公告卡片（标题 + 日期 + 内容 + 「隐藏」）+ `skin_viewer` 3D 皮肤 | `Features/Launch/LaunchView.swift` | 改为：页面内公告卡片（可隐藏并持久化）+ 皮肤预览区；账户切换 / 版本切换 / 启动三件事从页面内的 Picker + 按钮改为右侧面板的「账户卡片 / 版本卡片 / 启动」；版本卡片长按弹快速切换列表、齿轮进实例设置；启动按钮长按改选渲染器（安卓同款） |
| 1 | **ManageUI**（管理） | 顶部 `FCLTabLayout` 8 分区：游戏设置 / 管理 / 安装器 / 模组 / 世界 / 资源包 / 光影 / 蓝图；下方 `container` 承载子页 | `Features/Manage/ManageHomeView.swift` | 由「6 行 NavigationLink 列表」改为 8 分区 Tab；「模组 / 世界 / 资源包 / 光影 / 蓝图」挂现有 ListView；新增「游戏设置」（选中的实例的独立设置入口）与「安装器」分区；整合包入口移到下载页「整合包」标签（安卓即如此） |
| 2 | **DownloadUI**（下载） | 顶部 8 标签 TabLayout（游戏 / 整合包 / 模组 / 蓝图 / 资源包 / 世界 / 光影 / 收藏）+ `container`；**「游戏」标签 = `VersionInstallPage`（版本清单 + 安装）** | `Features/Download/DownloadHomeView.swift` | 横向图标滚动条改为等宽 Tab；「游戏」标签内容替换为 §4 的版本清单页（VER-03）；任务面板入口挂到右列波浪进度（P1 UIX-11），当前右上角按钮可保留但移入面板 |
| 3 | **ControllerUI**（控制器） | `container` 承载 4 个子页：控制器下载 / 控制器管理 / 控制器仓库 / 控制器上传 | `Features/Controls/ControlPaletteView.swift` | P1（UIX-09）：改 3 分区（下载 / 管理 / 仓库），现有控件仓库与布局编辑挂到「管理」 |
| 4 | **MultiplayerUI**（联机） | 左列：陶瓦 / 红石 / 关于（三条入口 + 「关于」说明卡）；右侧设置区：「启用多人联机」开关 + 「导出联机日志」+ 分享按钮；中段：房主教程 / 加入教程两份按钮 + 说明文案；下段：红石节点区（提示 + 节点选择 + 节点值） | `Features/Multiplayer/MultiplayerHomeView.swift` | 由「教程 / 开关 / 红石 / 会话 / 节点 / 开房加入 / 诊断」7 个 Section 堆叠改为「左列三入口 + 右侧开关与日志 + 两份教程入口 + 节点区」；六项现有功能全部保留但按安卓分区归位 |
| 5 | **SettingUI**（设置） | 4 分区 Tab：全局游戏设置 / 启动器 / 插件 / 关于 + `container` | `Features/Settings/SettingsView.swift` | Form 分组改为 4 分区 Tab；「全局游戏设置」聚合渲染器 / 内存 / 分辨率 / 全屏；「启动器」聚合主题 / UI 缩放 / 下载源（含 VER-08 控件）/ 语言；「关于」聚合合规面板 + FCL-Team 署名 + 更新检查；「插件」分区写明 iOS 无插件体系 |
| 6 | **AccountUI**（账户） | 左列 30%：「创建账户」标题 + 分隔线 + 离线 + 微软 + 认证服务器 ListView + 「添加认证服务器」；右列 70%：账户卡片 RecyclerView（item = 选中圆点 / 头像 / 名称 / 类型 / 登录进度 / 皮肤 / 皮肤进度 / 刷新 / 刷新进度 / 复制 UUID / 编辑 / 删除） | `Features/Accounts/AccountListView.swift` | 由单列 `List` + 3 个按钮改为左列创建列（含认证服务器列表）+ 右列卡片列表；卡片补头像 / 刷新 / 复制 UUID / 编辑 / 皮肤 5 个操作；离线、微软、外置三个入口改为 `CreateAccountDialog` 等价弹窗（分「离线 / 微软 / 外置」三种内容，不共用一张表单） |
| 7 | **VersionUI**（版本） | 单页 `VersionListPage`：左列 30%（搜索框 + 实例 ListView + 刷新 + 新建实例 + 渲染器按钮）；右列 70%（分类 Tab：全部 / Fabric / Forge / NeoForge / 其他 + 版本 RecyclerView） | `Features/Versions/VersionListView.swift` | 改为左右两列：左列 5 控件（刷新 / 新建 / 渲染器为按钮，非右上菜单）；右列分类 Tab + 实例列表；「安装版本」从本页移除（移到下载 → 游戏） |

补充：安卓侧边栏只有 6 项 + 返回，**账户页与版本页不是侧边栏项**，而是由右列「账户卡片 / 版本卡片」进入（`MainActivity.onClick` 与 `pageSelectedListener` 分支）。iOS 若在侧边栏额外加「账户 / 版本」两项，将与安卓不一致 —— 列在 §5 Q-02 待确认。另外安卓「管理」在未选中实例时会自动跳到版本页（`onSelect` 的 manage 分支），iOS 需同样处理空实例态。

#### 3.2.1 新导航结构（Mermaid）

```mermaid
flowchart TB
    subgraph Shell["FCLShellView 替换 TabView"]
      subgraph L["左侧竖排侧边栏 图标列"]
        N0["启动 home"]
        N1["管理 manage"]
        N2["下载 download"]
        N3["控制器 controller"]
        N4["联机 multiplayer"]
        N5["设置 setting"]
        N6["返回 back"]
      end
      subgraph C["内容区 当前页"]
        P0["LaunchPage 启动"]
        P1["ManagePage 管理 8 分区"]
        P2["DownloadPage 下载 8 标签"]
        P3["ControllerPage 控制器 3 分区"]
        P4["MultiplayerPage 联机"]
        P5["SettingPage 设置 4 分区"]
        P6["AccountPage 账户"]
        P7["VersionPage 版本"]
      end
      subgraph R["右侧面板 宽25% 可隐藏 可与左列交换"]
        R1["下载波浪进度"]
        R2["账户卡片 avatar + name + hint"]
        R3["版本卡片 icon + name + 组件摘要 + 齿轮"]
        R4["启动按钮"]
        R5["下载任务面板（覆盖态）"]
      end
    end

    N0 -->|"选中"| P0
    N1 -->|"有选中实例"| P1
    N1 -->|"无选中实例"| P7
    N2 --> P2
    N3 --> P3
    N4 --> P4
    N5 --> P5
    R2 -->|"点击"| P6
    R3 -->|"点击"| P7
    R3 -->|"点齿轮"| P7S["实例设置页"]
    R4 -->|"长按"| RD["渲染器选择"]
    R1 -->|"点击"| R5
    P2 -->|"游戏标签 → 选中版本"| P2I["安装确认（加载器 + 开始安装）"]
    P6 -->|"创建账户"| P6D["离线 / 微软(设备码) / 外置(服务器+角色)"]
```

---

## 4. 关键流程

### 4.1 微软正版 OAuth（AUTH-01 / AUTH-02 / AUTH-03）

对齐安卓 `OAuth.MICROSOFT`（`GrantFlow.DEVICE`）+ `MicrosoftService.authenticateViaLiveAccessToken`（5 个 `STAGE_*` 阶段）。

步骤（P0 采用设备码流程：public client、无需 secret、无需回调服务器；`ASWebAuthenticationSession` 仅用于打开 `verification_uri`）：

1. 读取 Client ID（`ConfigStore`，用户自备）；为空 → 明确引导去「设置 → 微软登录」填写，**不内嵌默认值**。
2. `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode`，表单 `client_id` + `scope=XboxLive.signin offline_access` → 得 `user_code` / `verification_uri` / `interval` / `expires_in`。
3. 界面显示 `user_code`（可复制）+ 「打开浏览器」；按 `interval` 轮询 `POST …/oauth2/v2.0/token`（`grant_type=urn:ietf:params:oauth:grant-type:device_code`），`authorization_pending` 继续、`slow_down` 加长间隔、`expired_token` / `access_denied` 终止并给人话原因。
4. 拿到 `access_token` + `refresh_token` 后进入交换链：
   - Xbox Live：`POST https://user.auth.xboxlive.com/user/authenticate`，`Properties.AuthMethod=RPS` / `SiteName=user.auth.xboxlive.com` / `RpsTicket="d="+access_token`，`RelyingParty=http://auth.xboxlive.com`，`TokenType=JWT` → `Token` + `displayClaims.xui[0].uhs`。
   - XSTS：`POST https://xsts.auth.xboxlive.com/xsts/authorize`，`SandboxId=RETAIL`、`UserTokens=[xboxToken]`、`RelyingParty=rp://api.minecraftservices.com/`；**校验返回 uhs 与上一步一致**（不一致按「响应异常」报错）；401 且 `XErr` 存在 → 映射成「该账号没有 Xbox 档案 / 未成年账号受限」等。
   - Minecraft：`POST https://api.minecraftservices.com/authentication/login_with_xbox`，`identityToken="XBL3.0 x=<uhs>;<xstsToken>"` → `accessToken` / `tokenType` / `expiresIn` → `tokenExpiresAt = 现在 + expiresIn`。
   - 拥有校验：`GET https://api.minecraftservices.com/entitlements/mcstore`（`Bearer <mc accessToken>`），非 200 → 「未检测到该账号拥有 Minecraft」。
   - 资料：`GET https://api.minecraftservices.com/minecraft/profile` → `uuid` / `name`。
5. 生成 `Account(kind: .microsoft, identifier: profile.uuid, playerName: profile.name, accessToken: mcAccessToken, refreshToken: 微软 refresh, tokenExpiresAt: …)`，写 `AccountStore` + Keychain（token 仅入 Keychain，JSON 里置空），设为当前账户。
6. 刷新（AUTH-03）：令牌将过期或用户点「刷新」→ `POST …/oauth2/v2.0/token`，`grant_type=refresh_token` + `refresh_token` → 新对 → **重跑第 4 步全链**（安卓亦如此，刷新不只是换 access token）。refresh token 失效则提示重新登录。

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant UI as MicrosoftLoginSheet
    participant A as MicrosoftAuthService（新）
    participant MS as 微软 OAuth
    participant XB as Xbox Live / XSTS
    participant MC as api.minecraftservices.com
    participant K as Keychain / AccountStore

    U->>UI: 点「微软登录」
    UI->>A: 读取 Client ID（空则引导去设置填写）
    A->>MS: POST /consumers/oauth2/v2.0/devicecode
    MS-->>A: user_code + verification_uri + interval
    UI-->>U: 显示验证码（可复制）+ 打开浏览器
    loop 每 interval 轮询
        A->>MS: POST /oauth2/v2.0/token（device_code）
        MS-->>A: authorization_pending / token 响应
    end
    MS-->>A: access_token + refresh_token
    A->>XB: POST user.auth.xboxlive.com/user/authenticate（RpsTicket=d+access_token）
    XB-->>A: xboxToken + uhs
    A->>XB: POST xsts.auth.xboxlive.com/xsts/authorize（RETAIL, rp=api.minecraftservices.com）
    XB-->>A: xstsToken（校验 uhs 一致；401 映射人话）
    A->>MC: POST authentication/login_with_xbox（XBL3.0 x=uhs;xstsToken）
    MC-->>A: mc accessToken + expiresIn
    A->>MC: GET entitlements/mcstore（Bearer）
    MC-->>A: 200（否则「未拥有游戏」）
    A->>MC: GET minecraft/profile
    MC-->>A: uuid + name
    A->>K: 写 Account（accessToken/refreshToken 入 Keychain）
    K-->>UI: 账户卡片出现，设为当前账户
```

### 4.2 外置登录（AUTH-04 / AUTH-05）

1. 账户页左列「添加认证服务器」→ 输入名称与 baseURL → `GET <baseURL>` 取 `meta.serverName`（现 `probe` 已有）→ `AuthServerStore` 存。
2. 左列服务器条目点开创建弹窗「外置」内容：服务器名（只读）+ 用户名 + 密码（对齐 `view_create_account_external` 的字段与「注册」链接语义，iOS 用 `SFSafariViewController`/`openURL`，不做内嵌账号注册）。
3. `POST <baseURL>/authserver/authenticate`，body `username` / `password` / `clientToken`（按账户生成）/ `requestUser:true`。
4. 响应 `availableProfiles` > 1 → 角色选择列表（名称 + UUID）；= 1 或仅 `selectedProfile` → 直接落。
5. `POST <baseURL>/authserver/refresh`（`accessToken` + `clientToken`）确认令牌可用，写 `Account(kind: .external, authServer, authServerName, accessToken=<真令牌>, tokenExpiresAt=按响应或保守值)` + Keychain。
6. 刷新：转台/过期时 `POST /authserver/refresh`；403 → 提示重新登录（可选 `POST /authserver/validate` 做区分：令牌失效 vs 服务器不可达）。

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant UI as 账户页 / 创建账户弹窗（外置）
    participant Y as YggdrasilAuthService
    participant S as 认证服务器
    participant DB as AuthServerStore / AccountStore

    U->>UI: 添加认证服务器 + 选择服务器
    UI->>Y: probe(server.baseURL)
    Y->>S: GET <baseURL>（meta.serverName / implementationName）
    S-->>Y: meta
    Y-->>DB: 保存 AuthServer
    U->>UI: 输入用户名 + 密码 → 登录并获取角色
    Y->>S: POST /authserver/authenticate（clientToken 按账户生成）
    S-->>Y: accessToken + availableProfiles / selectedProfile
    alt 角色数 > 1
        UI-->>U: 角色选择列表（名称 + UUID）
        U->>UI: 选定角色
    else 单角色
        UI->>UI: 直接采用 selectedProfile
    end
    Y->>S: POST /authserver/refresh（校验令牌可用）
    S-->>Y: 新令牌 / 200
    Y-->>DB: Account（真令牌入 Keychain）+ 设为当前账户
    Note over Y,S: 后续过期 → POST /authserver/refresh；403 → 提示重新登录
```

### 4.3 全版本清单安装（VER-01 ~ VER-04）

1. 清单：`GET https://piston-meta.mojang.com/mc/game/version_manifest_v2.json`；失败/超时 → `GET https://bmclapi2.bangbang93.com/mc/game/version_manifest.json`；均失败 → 用磁盘缓存并标注「缓存」。
2. 解析全部条目（`id` / `type` / `releaseTime` / `url`），**不截断**；分类映射：`release` → 正式版、`snapshot` / `pending` / `unobfuscated` → 快照、`old_beta` / `old_alpha` → 旧版、按版本号规则识别愚人节版本。
3. 用户在「下载 → 游戏」勾选过滤 + 搜索 → 列表展示（版本号 + 类型 + 日期）→ 点条目进入安装确认（加载器单选：原版 / Fabric / Forge / Neoforge / Quilt / LiteLoader / OptiFine；P0 只保证原版真装，加载器见 VER-05 P1）。
4. 版本 JSON：用条目 `url` 下载（镜像回退按 `DownloadMirrorService`：同名路径换 bmclapi 主机；`piston-meta …/v1/packages/<sha>/<id>.json` 在 BMCL 侧为 `/mc/game/<id>.json`）。写 `versions/<id>/<id>.json`。
5. 继承链：若 `inheritsFrom` 存在，拉父版本 JSON 并 `resolveChain` 合并（`VersionRepository.resolveChain` 已有，需保证父 JSON 也落盘）。
6. 资产入队：`downloads.client` → `versions/<id>/<id>.jar`；`libraries[].downloads.artifact` → `libraries/<path>`；`assetIndex` → 记入 `GameVersionMeta.assetIndexId`（P1 VER-07 下全部资源文件）。全部带 SHA1，走 `DownloadService` 队列 + 断点续传 + 校验。
7. 注册：`LauncherProfile(identifier, title = "<id>[ · <loader>]", minecraftVersion, loader, directoryName, createdAt)` → `VersionRepository.register` + `cache(manifest:)` → 版本页可见（若当前无选中实例则自动设为选中，与安卓首页版本卡片联动）。

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant D as 下载页（游戏标签）
    participant C as VersionCatalogService（新）
    participant M as 官方 / BMCL 清单
    participant P as VersionInstallService
    participant VJ as piston-meta / bmclapi 版本 JSON
    participant DL as DownloadService（队列）
    participant R as VersionRepository

    D->>C: 打开游戏标签（或点刷新）
    C->>M: GET version_manifest_v2.json（官方优先）
    alt 官方失败
        C->>M: GET bmclapi2.../mc/game/version_manifest.json
    end
    M-->>C: versions[]（id/type/releaseTime/url）
    C->>C: 过滤（正式/快照/旧版/愚人节）+ 搜索
    C-->>D: 列表（版本号 + 类型 + 日期）
    U->>D: 选中某版本 + 选原版 → 开始安装
    D->>P: install(versionId, loader)
    P->>VJ: GET 条目 url（占位地址已移除）
    VJ-->>P: 版本 JSON（libraries/assetIndex/inheritsFrom）
    alt 有 inheritsFrom
        P->>VJ: GET 父版本 JSON
    end
    P->>DL: enqueue（jar + libraries + assetIndex，带 SHA1）
    DL-->>P: 进度 / 校验通过
    P->>R: register(LauncherProfile) + cache(manifest)
    R-->>D: 版本页出现该实例
```

---

## 5. 待确认问题（Open Questions）

| # | 问题 | 默认建议（未回复即按此做） |
|---|---|---|
| Q-01 | **iPhone 竖屏做不出安卓三栏**（侧边栏 + 内容 + 右列 25%）。iOS 版是否接受「iPad / 横屏三栏照搬，iPhone 竖屏侧边栏 + 内容区，右列内容折叠进启动页顶部卡片区」？ | 接受。安卓本身是平板/横屏布局（`activity_main.xml` 右列 `layout_constraintWidth_percent=0.25`）；iPhone 竖屏硬塞三栏会把内容区压到不可用 |
| Q-02 | 侧边栏是否严格照安卓只放 6 项（账户 / 版本靠右列卡片进入），还是允许补「账户 / 版本」两项方便单手可达？ | 严格照安卓 6 项 + 返回，账户/版本走右列卡片（保证「布局和安卓一样」的验收口径） |
| Q-03 | **微软 Client ID 由用户自备**（不内嵌）是否最终确认？若希望「开箱即用」，需要用户/主理人提供自有 Azure 应用的 Client ID，并明确该 Client ID 归属与使用条款 | 沿用现策略：用户自备 + 设置项填写；包内不含任何 Client ID。若要内嵌，须由用户书面提供并确认 Azure 应用配置（public client / 允许 device code flow） |
| Q-04 | 微软登录用**设备码流程**（与安卓同）还是保留现有 `ASWebAuthenticationSession` 授权码 + `fclce://auth` 回调？ | 用设备码流程（public client 无需 secret、无需回调、与安卓同款）；`fclce://auth` scheme 与 `ASWebAuthenticationSession` 保留给「打开验证页」用 |
| Q-05 | 版本清单范围：是否包含快照 / 旧版（alpha·beta）/ 愚人节版本，还是只做正式版？ | 全部包含（四类过滤器，默认只勾「正式版」，与安卓默认态一致）；清单不设条数上限 |
| Q-06 | P0 的安装是否必须连库与资源一起装完（决定「能不能真启动」），还是只要 JSON + jar + 库入队即算通过？ | P0 到「JSON + jar + 库入队并可校验落盘 + 注册实例」；assetIndex 全量文件与加载器安装放 P1（因游戏本身仍不能启动，先保证版本页可见） |
| Q-07 | 版本号与 build：本轮是否定为 **0.4.0 / build 42**（当前 0.3.8 / build 41）？安卓侧 0.3.9 / versionCode 44，是否要求 iOS 版本号跟随安卓尾号？ | iOS 用独立语义：0.4.0 / build 42（大改版跳 minor），不跟随安卓版本号；两平台版本号无需相等 |
| Q-08 | 账户页左列「认证服务器」列表是否要支持排序 / 删除 / 编辑（安卓为 ListView + 长按？） | iOS 保留现有删除 + 新增编辑名称，排序按添加顺序（P1） |
| Q-09 | 皮肤 / 披风（AUTH-07 ~ AUTH-09）是否纳入本版 P0？本 PRD 将其放 P1，因用户原话只提「命名 / 皮肤编辑等」 | 皮肤编辑（本地文件 + Steve/Alex + 预览）提到 P0 更贴合原话；上传到微软的远端皮肤服务放 P1。请确认取舍 |
| Q-10 | 「管理」页在无选中实例时自动跳版本页（安卓行为）是否照搬？这在 iOS 上可能让用户困惑 | 照搬，但跳转时给一行提示「尚无选中实例」 |
| Q-11 | 本轮是否需要同步更新 `docs/ios-parity-checklist.md`（V-03 / A-02 / A-04 状态升级）与 `README`？ | 需要：实现完成后由工程侧更新清单状态与断言数；本 PRD 不改 |

---

### 5.1 主理人裁决（齐活林，2027-01-02，下游以此为准）

| # | 裁决 |
|---|---|
| Q-01 | 接受：iPad / 横屏三栏照搬安卓，iPhone 竖屏侧边栏 + 内容区，右列内容折叠进启动页顶部卡片区；最低 iOS 15.0 不提升，故不能用 iOS 16+ 的 `NavigationSplitView`，用自绘三栏 / 抽屉 |
| Q-02 | 严格照安卓侧边栏 6 项 + 返回；账户 / 版本入口放启动页右列（或竖屏折叠卡片区），保证与安卓一致的验收口径 |
| Q-03 | 维持用户自备微软 Client ID，包内不内嵌任何第三方凭据；设置页提供填写入口 |
| Q-04 | 采用设备码流程（与安卓一致，public client 无需 secret / 回调）；原 `fclce://auth` scheme 与 `ASWebAuthenticationSession` 保留但不再是主流程 |
| Q-05 | 清单包含正式版 / 快照 / 旧版（alpha·beta）/ 愚人节四类，默认只勾正式版，不设条数上限 |
| Q-06 | P0 覆盖 JSON + jar + 库入队并可校验落盘 + 注册实例；assetIndex 全量文件与真实加载器安装放 P1，并在 UI 如实标注 |
| Q-07 | **纠正**：iOS 定为 **0.4.0 / build 45**（主仓库 `docs/version_map.json` 中 41=iOS 0.3.8、42=安卓 0.3.7、43=安卓 0.3.8、44=安卓 0.3.9，build 42 会冲突）；iOS 与安卓版本号无需相等 |
| Q-08 | 认证服务器保留删除 + 新增编辑名称，排序按添加顺序，排序功能 P1 |
| Q-09 | 本地皮肤编辑（本地图片 + Steve/Alex 选择 + 预览）提到 P0；上传至微软皮肤服务放 P1 |
| Q-10 | 照搬安卓「管理页无选中实例跳版本页」行为，跳转时给一行提示「尚无选中实例」 |
| Q-11 | 需要：实现完成后同步更新 `docs/ios-parity-checklist.md`（V-03 / A-02 / A-04 等状态升级）与 `README.md`、断言计数 |

## 6. 验收与验证方式（提醒下游，不是需求）

- 本地 Linux 无 Xcode，Swift 编译只能走 `.github/workflows/build-ios.yml`（macOS 15 + XcodeGen，按 `Features/`、`Core/` 目录整体纳入源文件，**新增 Swift 文件不需要改 `project.yml`**）。
- 可离线验证的纯逻辑（版本清单过滤/排序、愚人节识别、Token 交换的请求体拼装与错误映射、外置 refresh 请求体）建议抽成纯函数，纳入现有 `Tools/protocol-test` 或 `RuntimeSelfCheckView` 断言，避免只能靠真机。
- 真机/联调才能验的部分（微软设备码真实登录、外置服务器 refresh、任意版本下载）必须在交付说明里如实标注「未真机验证」，不得写成已验证。
- 诚实边界随版本号递增不变：本版仍不能进游戏。
