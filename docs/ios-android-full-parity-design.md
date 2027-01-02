# FCL-CE iOS「全量对齐安卓版」系统架构设计 + 任务分解

| 项目 | 内容 |
|---|---|
| 文档版本 | v1.0（架构设计 + 有序任务分解） |
| 日期 | 2027-01-02 |
| 作者 | 高见远（Gao）· 架构师 |
| 上游输入 | 产品经理 许清楚 `docs/ios-android-full-parity-prd.md`（含 §5.1 主理人齐活林裁决） |
| 目标工程 | `/workspace/FCL-iOS`（Swift 5.9 / SwiftUI / 179 个 Swift 文件 / 最低 iOS 15.0 / 现 0.3.8 build 41） |
| 本版目标版本 | **0.4.0 / build 45**（`App/Info.plist`，主理人 Q-07 纠正值） |
| 交付性质 | 设计文档（**不改任何源码**）；工程师按 §5 任务列表一次性批量实施 |
| 硬边界 | 不内嵌微软 Client ID；`RuntimeBridge.start()` 恒失败 / 「仍不能进游戏」不改；GPL-3.0 与 FCL-Team 署名、官方地址保留；不加 SPM 依赖；不提升最低系统；Linux 无 Xcode，编译验证只走 `.github/workflows/build-ios.yml` |
| 新增文件约束 | `project.yml` 按 `Features/`、`Core/`、`Runtime/` 目录整体纳入，**新增 Swift 文件不需要改 `project.yml`** |

---

## 1. 实现方案与框架选型

### 1.1 三个技术难点与对策

| # | 难点 | 对策（本设计的选择） |
|---|---|---|
| 1 | **微软正版登录真的拿到令牌**（现 `AuthService.swift:77-85` 恒返 `OAUTH_EXCHANGE_PENDING`、`refresh` 恒返 `REFRESH_PENDING`） | 改走 **OAuth 2.0 设备码流程**（public client、无 secret、无回调服务器，与安卓 `OAuth.MICROSOFT` + `GrantFlow.DEVICE` 同款）。落地为两段：**纯函数协议层** `Core/Services/AuthProtocol.swift`（请求体 / 解析 / 错误映射 / 阶段文案，零网络类型，可在 Linux 用 `swiftc` 断言）+ **网络编排层** `Core/Services/MicrosoftAuthService.swift`（async/await + 轮询 + 取消）。Client ID 只从 `ConfigStore` 读，源码与包里不出现任何凭据 |
| 2 | **任意版本可列、可装**（现 `DownloadService.fetchCatalog` 写死官方源、`.prefix(100)`、丢弃 `url`；`VersionInstallService:37` 写死 `placeholder` 地址；且**没有任何 UI 调用** `fetchCatalog`） | 清单逻辑从 `DownloadService` 抽出成 `VersionCatalogService`（官方 → BMCL → 磁盘缓存三级回退，不截断，保留 `id/type/releaseTime/url`）；版本 JSON 一律用清单条目的 `url` 下载，并按候选列表做镜像回退；继承链父版本 JSON 也落盘。清单解析 `ManifestParser` 与继承链合并 `VersionRepository.resolveChain` **已有且正确，不重写** |
| 3 | **iOS 15 做不了安卓三栏**（`NavigationSplitView` 是 iOS 16+） | 自绘三栏：`HStack { 侧边栏图标列(56pt) | 内容区 | 右列(宽 25%) }`。宽度 ≥ 700pt（iPad / iPhone 横屏）走三栏；< 700pt（iPhone 竖屏）侧边栏保留 + 右列内容**折叠**为启动页顶部卡片条（主理人 Q-01 裁决）。切页用 `.transition(.opacity.combined(with: .offset(y: 30)))` + `withAnimation(.easeOut(duration: 0.25))`（对齐安卓 `alpha 0→1 + 30dp 上滑 250ms`）。`UIScale` 六档通过根视图 `.dynamicTypeSize(...)` 继续生效，不新增机制 |

### 1.2 框架与库选择（全部为系统框架，**无 SPM 第三方依赖**）

| 用途 | 选择 | 理由 |
|---|---|---|
| UI | SwiftUI（iOS 15 API 子集） | 现工程既有；禁 iOS 16+ API（`NavigationSplitView` / `.scrollContentBackground` / `Grid` 均不用） |
| 状态 | `ObservableObject` + `@Published`（Combine） | 与 `AppContainer` / `ConfigStore` / `ThemeStore` 既有模式一致；新 Store 数量控制在 2 个（`ShellNavigationState`、`VersionCatalogStore`） |
| 并发 | `async/await` + `URLSession.data(for:)` + `AsyncStream` | 现 `YggdrasilAuthService` / `DownloadService` 已用；下载进度沿用 `DownloadService.progressStream()` |
| 网络 | `URLSession`（共享 `URLSessionConfiguration`） | 不引 Alamofire；设备码轮询用 `Task.sleep` + `Task.isCancelled`，不用 Timer |
| 令牌存储 | `Security`（`KeychainStore` 既有 `kSecClassGenericPassword`） | 复用现实现，只扩 `refreshToken` 通道 |
| 摘要 | `CryptoKit`（既有 `Hashing`） | 不改 |
| 皮肤预览 | SceneKit（既有 `SkinPreviewService` / `SkinPreviewView`） | 不改渲染实现，只加本地纹理注入 |
| 打开验证页 | `AuthenticationServices` / `UIApplication.open` | `ASWebAuthenticationSession` 保留作「打开验证页」的兜底，不再是主流程 |
| 文件选择（皮肤） | `UniformTypeIdentifiers` + `.fileImporter` | 现 `LaunchView` 已用 `.fileImporter(allowedContentTypes: [.zip])`，同套写法换成 `.png` |

### 1.3 三层职责（沿用既有单向依赖：`Features → Core → Runtime`）

```
┌────────────────────────────────────────────────────────────────────┐
│ Features/  —— 视图壳层（SwiftUI View + 页内状态，不写网络/落盘）        │
│  Shell/    ShellContainerView · ShellRightColumn（自绘三栏 + 右列）    │
│  Launch/   LaunchView（公告卡 + 皮肤区 + 折叠卡片条）                  │
│  Accounts/ AccountListView(左右两列) · CreateAccountDialog · SkinEditor│
│  Versions/ VersionListView(左右两列) · VersionInstallView(清单+确认)   │
│  Download/ DownloadHomeView(8 标签，游戏标签=清单) · SharedCatalogView │
│  Manage/ Settings/ Multiplayer/ Controls/  —— 分区页（8/4/4/3）        │
└────────────────────────────────────────────────────────────────────┘
        ↑ @EnvironmentObject AppContainer（服务/Store 单例）   ↓ 方法调用
┌────────────────────────────────────────────────────────────────────┐
│ Core/  —— 领域服务层（无 SwiftUI；可被 Linux swiftc 单测的部分标 ★）    │
│  ★ Core/Models/VersionCatalog.swift        清单条目 / 过滤 / 排序       │
│  ★ Core/Services/AuthProtocol.swift        微软 + 外置 请求体/解析/映射  │
│  ★ Core/Models/ShellModels.swift           页签枚举 / 布局模式 / 路由    │
│   Core/Services/VersionCatalogService.swift 双源清单 + 缓存 + 视图模型   │
│   Core/Services/MicrosoftAuthService.swift  设备码 5 段交换 + 刷新       │
│   Core/Services/AuthService.swift  (改)      刷新路由（按 kind 分派）     │
│   Core/Services/YggdrasilAuthService.swift(改) 真令牌落库 / 多角色 / 刷新 │
│   Core/Services/VersionInstallService.swift(改) 用条目 url 安装 + 继承链  │
│   Core/Services/DownloadService.swift (改)   fetchCatalog 委托给清单服务  │
└────────────────────────────────────────────────────────────────────┘
        ↑ 只有这里碰磁盘 / Keychain / URLSession / AtomicFile
┌────────────────────────────────────────────────────────────────────┐
│ 存储与网络基座（既有，只做最小扩展）                                     │
│  ConfigStore/AppConfiguration · AccountStore · KeychainStore          │
│  VersionRepository · DownloadMirrorService · Paths · AtomicFile       │
│  Runtime/（不动）：RuntimeBridge 恒失败边界不变                        │
└────────────────────────────────────────────────────────────────────┘
```

**关键分层纪律**：UI 只调 `Core/Services`，不自己拼 `URLRequest`；`Core/Services` 只调 `Core/Stores`、`Paths`、`URLSession`，不 import SwiftUI；纯逻辑（能否离线断言）一律放 ★ 标记的三个文件，方便 CI 的 `swiftc` 步骤直接编译断言。

### 1.4 iOS 15 兼容做法速查（工程师照抄）

| 需求 | 禁用（iOS 16+） | iOS 15 做法 |
|---|---|---|
| 三栏导航 | `NavigationSplitView` | `HStack(spacing: 0)` + `GeometryReader` 取宽度判 `ShellLayoutMode` |
| 页签条（下载 8 / 管理 8 / 设置 4） | `TabView` 的 `.page` 新样式、`Picker.segmented` 新外观 | 自绘 `HStack` 按钮条 + `@State` 选中枚举；滚动用 `ScrollView(.horizontal, showsIndicators: false)` |
| 列表背景透明 | `.scrollContentBackground(.hidden)` | 保持 `List` 默认（现工程已有相同限制注释，不改） |
| 内容区圆角/玻璃 | `.background(.regularMaterial)` 之外的 iOS 16 修改器 | 继续用 `.background(.thinMaterial, in: RoundedRectangle(cornerRadius:))`（工程现成写法） |
| 切页动画 | `.transition(.slide)` 系列不可控时长 | `.transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 30)), removal: .opacity))` + `withAnimation(.easeOut(duration: 0.25))`，并用 `.id(page)` 触发 |
| 文案 3D 跑马灯（版本卡） | `Text` + `TimelineView`（iOS 15 可用，但省电差） | 简单省略截断 + `.lineLimit(1)`（P2 再谈跑马灯，不在本版） |
| 复制到剪贴板 | — | `UIPasteboard.general.string = ...` |
| 长按手势（启动按钮选渲染器） | — | `Button` + `.onLongPressGesture(minimumDuration: 0.4)` |

---

## 2. 文件列表（新增 10 / 修改 22，共 32）

约定：`＋` 新增、`~` 修改。所有路径相对仓库根 `/workspace/FCL-iOS`。

### 2.1 Core / Models

| 动作 | 路径 | 职责（一句话） |
|---|---|---|
| ＋ | `Core/Models/VersionCatalog.swift` | ★ 纯模型：`GameVersionEntry` / `VersionChannel` / `VersionTag` / `VersionFilter`(OptionSet) / `VersionCatalogSnapshot` / `VersionCatalogSource` + `VersionFilterEngine`（分类、愚人节识别、叠加过滤、排序） |
| ＋ | `Core/Models/ShellModels.swift` | ★ 纯模型：`ShellPage`(8 页)、`ShellLayoutMode`(三栏/紧凑)、`ShellRoute.resolve`（管理页无选中实例跳版本页 + 提示文案）、`ShellSidebarItem`（6 项 + 返回，不含账户/版本） |
| ~ | `Core/Models/Account.swift` | 加 `refreshToken: String?`、`clientToken: String?`、`skinFile: String?`（全部 Optional，保证旧 JSON 可解）；`avatarInitial`、`kindDisplayName` 计算属性 |
| ~ | `Core/Models/AppConfiguration.swift` | 加 `microsoftClientId: String?`、`hideAnnouncement: Bool?`、`versionListSource: DownloadSource?`（已存在，复用之）→ 只新增前两个 Optional 字段 |

### 2.2 Core / Stores

| 动作 | 路径 | 职责 |
|---|---|---|
| ~ | `Core/Stores/KeychainStore.swift` | 增 `saveRefreshToken/loadRefreshToken/deleteRefreshToken`（account 名 `refresh:<identifier>`，service 逻辑不变）；`deleteToken` 一并删 refresh |
| ~ | `Core/Stores/AccountStore.swift` | `upsert` 双令牌写入；`sanitizedForPersistence` 同时清空 `accessToken` + `refreshToken`；迁移函数扩到 refresh；新增 `refreshTokenFor(id:)`、`account(for:)`、`rename(id:to:)` |
| ~ | `Core/Stores/ConfigStore.swift` | 增 `updateMicrosoftClientId(_:)`、`updateHideAnnouncement(_:)`（局部更新，与现有 `updateTheme` 同写法） |

### 2.3 Core / Services

| 动作 | 路径 | 职责 |
|---|---|---|
| ＋ | `Core/Services/AuthProtocol.swift` | ★ 纯协议层：微软 6 个端点常量 + 设备码/令牌/刷新/Xbox/XSTS/Minecraft 请求体构造、响应解析、`XErr` 错误映射、阶段文案；外置 `authenticate/refresh/validate` 请求体与解析；全部零网络、零 UI |
| ＋ | `Core/Services/MicrosoftAuthService.swift` | 设备码拉取 → 按 `interval` 轮询（`slow_down` 加长、可取消）→ 五段交换（Xbox / XSTS / Minecraft / 拥有校验 / profile）→ 刷新；`MainActor` 推送阶段文案，令牌不进日志 |
| ~ | `Core/Services/AuthService.swift` | 删掉授权码占位交换；保留 `openVerificationPage(urlString:)`（`ASWebAuthenticationSession` + 上下文提供者）；新增 `refresh(account:) async -> Result<Account, FclError>` 按 `kind` 分派；`amethystPayload` 的 clientToken 改为按账户值 |
| ~ | `Core/Services/YggdrasilAuthService.swift` | `authenticate` 返回 `AuthOutcome`（真 `accessToken` / `clientToken` / `availableProfiles` / `selectedProfile`）；`makeAccount` 写真令牌；`refresh` 走 `POST /authserver/refresh`（403 回退 `validate` 区分"令牌失效"与"服务器不可达"）；`clientToken` 改为按账户生成并落库 |
| ＋ | `Core/Services/VersionCatalogService.swift` | 双源清单拉取（官方 → BMCL → 磁盘缓存）、不截断、缓存落 `Paths.cacheRoot`；版本 JSON 候选 URL 生成；`@MainActor VersionCatalogStore`（唯一清单视图模型，供下载页与版本页共用） |
| ~ | `Core/Services/DownloadService.swift` | `fetchCatalog(filter:)` 改为委托 `VersionCatalogService`（保留旧签名防调用点断裂），删掉 `.prefix(100)` 与硬编码 URL；`enqueue` 增加 `mirrorFallback` 支持（同路径镜像候选） |
| ~ | `Core/Services/VersionInstallService.swift` | `install(entry:loader:progress:)`：用条目 `url` 取版本 JSON（`placeholder` 字样从代码中彻底消失）→ 落盘到 `versions/<id>/<id>.json`（`MinecraftDirectoryLayout.defaultLayout`）与启动器缓存 → 父版本 JSON 也落盘 → jar/库入队（目的地改游戏目录布局）→ 注册实例 |
| ~ | `Core/Services/SkinPreviewService.swift` | 增 `saveLocalSkin(data:for:)` / `loadLocalSkin(for:)` / `deleteLocalSkin(for:)`（落 `Paths.skinsRoot`，按账户 id 命名）；`detectModel` 增加 64×64 现代皮肤判定；预览可接收本地 `UIImage` |

### 2.4 Core / Utils

| 动作 | 路径 | 职责 |
|---|---|---|
| ~ | `Core/Utils/Paths.swift` | 增 `skinsRoot`（`skins/`）并加入 `requiredDirectories` |

### 2.5 Features / Shell（新增一层壳）

| 动作 | 路径 | 职责 |
|---|---|---|
| ＋ | `Features/Shell/ShellContainerView.swift` | 自绘三栏壳：侧边栏（6 项 + 返回，高亮/淡入上滑 250ms）+ 内容区（8 页路由）+ 右列（宽 25%，紧凑模式不显示）；持有 `ShellNavigationState` 与 `LaunchActionController` |
| ＋ | `Features/Shell/ShellRightColumn.swift` | 右列卡片：下载进度（有任务才现）+ 账户卡（点→账户页）+ 版本卡（点→版本页、齿轮→实例设置）+ 启动按钮（长按选渲染器）；含 `LaunchActionController`（把 `GameLaunchContext` 逻辑从 `LaunchView` 抽出复用）与紧凑模式卡片条 `ShellFoldedCardStrip` |
| ~ | `App/ContentView.swift` | `TabView` → `ShellContainerView()`；保留主题背景层、`dynamicTypeSize(UIScale…)`、三个 `environmentObject` 注入 |
| ~ | `App/AppContainer.swift` | 装配 `versionCatalogService`/`versionCatalogStore`、`microsoftAuthService`；保留既有单例不动 |

### 2.6 Features / 各页面

| 动作 | 路径 | 职责 |
|---|---|---|
| ~ | `Features/Launch/LaunchView.swift` | 启动页重做：公告卡（标题 + 日期 + 内容 + 「隐藏」持久化）+ 皮肤区（`SkinPreviewView` 复用，无皮肤走占位并标注）+ 紧凑模式嵌入 `ShellFoldedCardStrip`；移除页内 Picker/启动按钮（改由右列承担，紧凑模式经卡片条） |
| ~ | `Features/Accounts/AccountListView.swift` | 左列 30%（创建账户标题 + 离线 + 微软 + 认证服务器列表 + 添加认证服务器）+ 右列 70% 卡片列表（选中圆点 / 头像 / 名称 / 类型或服务器名 / 刷新 / 复制 UUID / 编辑 / 皮肤 / 删除）；含 `AccountAvatarView` |
| ＋ | `Features/Accounts/CreateAccountDialog.swift` | 三种创建内容不共用表单：离线（名称输入 + 校验）/ 微软（设备码：可复制验证码 + 打开浏览器 + 等待状态 + 取消）/ 外置（服务器只读 + 用户名密码 + 角色选择，复用 `ExternalLoginForm`） |
| ＋ | `Features/Accounts/SkinEditorView.swift` | 本地皮肤编辑：`.fileImporter(.png)` 选文件 → 存 `skins/<id>.png` → 切 Steve/Alex → 实时预览 → 重置 |
| ~ | `Features/Accounts/MicrosoftLoginView.swift` | 改为设备码 UI（Client ID 只读呈现 + 去设置改的引导 + 验证码 + 轮询状态 + 取消）；旧授权码文案不留 |
| ~ | `Features/Accounts/ExternalLoginView.swift` | 抽出 `ExternalLoginForm`（被 `CreateAccountDialog` 复用），补角色列表多选与真令牌落库 |
| ~ | `Features/Accounts/SkinPreviewView.swift` | 允许传入本地皮肤图与模型，纹理由 `SkinPreviewService` 注入；无皮肤时显示占位并标注「占位」 |
| ~ | `Features/Versions/VersionListView.swift` | 左右两列：左列（搜索 + 实例列表 + 刷新 + 新建实例 + 渲染器）+ 右列分类 Tab（全部/Fabric/Forge/NeoForge/其他）；**移除「安装版本」入口** |
| ~ | `Features/Versions/VersionInstallView.swift` | 拆两份：`VersionCatalogListView`（过滤四勾选 + 搜索 + 刷新 + 加载/失败重试 + 列表）与 `VersionInstallView(entry:)`（版本信息 + 加载器单选 + 开始安装 + 进度） |
| ~ | `Features/Download/DownloadHomeView.swift` | 8 个等宽标签（顺序不变，只改外观）；「游戏」标签 = `VersionCatalogListView()` |
| ~ | `Features/Download/SharedCatalogView.swift` | 不再用 `sampleEntries()` 充当游戏数据；游戏分类走 `VersionCatalogStore`，其余分类保留既有示例/空态并明确标注 |
| ~ | `Features/Manage/ManageHomeView.swift` | 8 分区标签（游戏设置 / 管理 / 安装器 / 模组 / 世界 / 资源包 / 光影 / 蓝图），既有 ListView 挂到对应分区，新增两分区给入口或明确空态 |
| ~ | `Features/Settings/SettingsView.swift` | 4 分区标签（全局游戏设置 / 启动器 / 插件 / 关于），「启动器」加「微软登录 Client ID」输入（本地存储、明文提示、不含默认值）；插件分区写明 iOS 不支持及原因 |
| ~ | `Features/Multiplayer/MultiplayerHomeView.swift` | 左列三入口（陶瓦 / 红石 / 关于）+ 右侧「启用多人联机」开关 + 导出日志（系统分享）+ 开房/加入两份教程 + 节点区；现有 7 个 Section 功能全保留、按安卓分区归位 |
| ~ | `Features/Controls/ControlPaletteView.swift` | 3 子页（下载 / 管理 / 仓库），`ControlPaletteView` 与 `TouchLayoutEditorView`/`LayoutShareView` 挂到「管理」（PRD 为 P1，本版可先落地结构） |

### 2.7 配置 / 测试 / 文档

| 动作 | 路径 | 职责 |
|---|---|---|
| ~ | `App/Info.plist` | `CFBundleShortVersionString` → `0.4.0`，`CFBundleVersion` → `45`（其余键不动，`FCLCEBuildChannel` 保留） |
| ＋ | `Tools/protocol-test/parity-selftest.swift` | 新增纯函数断言集（清单过滤/分类/愚人节/排序、微软与外置请求体与错误映射、Shell 路由规则）；不进 App target |
| ~ | `.github/workflows/build-ios.yml` | `Protocol loopback self-test` 步骤的 `swiftc` 文件列表追加 4 个纯文件（`Core/Models/VersionCatalog.swift`、`Core/Utils/DateFormatting.swift`、`Core/Services/AuthProtocol.swift`、`Core/Models/ShellModels.swift`）+ `Tools/protocol-test/parity-selftest.swift`；**不新增 step** |
| ~ | `docs/ios-parity-checklist.md` | 实现完成后升级 V-03 / A-02 / A-04 等状态与断言计数（主理人 Q-11，放在最后一个任务收尾） |

---

## 3. 数据结构与接口

### 3.1 Account（增量字段，全部 Optional 保旧 JSON 兼容）

```swift
struct Account: Codable, Identifiable, Hashable {
    var identifier: String          // 微软=真实 profile UUID；外置=profile UUID；离线=本地 UUID
    var playerName: String
    var kind: Kind                  // .microsoft / .offline / .external（不变）
    var accessToken: String         // JSON 里恒为空串（已迁移 Keychain）；Keychain 存真值
    var tokenExpiresAt: Date
    var authServer: String? = nil
    var skinModel: String = "steve"
    var capeHash: String? = nil
    var authServerName: String? = nil

    // v0.4.0 增量：Optional → 合成 Codable 走 decodeIfPresent，旧 accounts.json 仍能解码
    var refreshToken: String? = nil      // 微软 live refresh_token / 外置 clientToken 配对的刷新凭据
    var clientToken: String? = nil       // 外置登录按账户生成的 clientToken（不再用单例常量）
    var skinFile: String? = nil          // 本地皮肤文件名（skins/<identifier>.png）

    var kindDisplayName: String { … }    // 微软账户 / 离线账户 / <authServerName>
    var avatarInitial: String { … }      // 首字符大写，无头像时兜底
}
```
> **兼容性说明**：`skinModel` / `capeHash` 等既有带默认值的非 Optional 字段，Swift 合成的 `init(from:)` **不会**用 `decodeIfPresent`（旧 JSON 缺键会解码失败）——这是既有行为，本版不动，也不新增非 Optional 字段。新字段一律 Optional。

### 3.2 AuthProtocol（纯函数，可 Linux 断言）

```swift
enum MicrosoftAuthStage: String, CaseIterable {
    case deviceCode, tokenPoll, xbox, xsts, minecraft, ownership, profile, refresh
    var label: String { … }   // "请求验证码…" / "等待浏览器确认…" / "正在验证 Xbox 账号…" /
                              // "正在授权 XSTS…" / "正在登录 Minecraft…" / "正在校验是否拥有游戏…" /
                              // "正在读取游戏档案…" / "正在刷新令牌…"
}

struct MicrosoftDeviceCodeSession: Equatable {
    var userCode: String          // 展示 + 可复制
    var deviceCode: String        // 轮询用，绝不显示、绝不写日志
    var verificationUri: String   // 打开浏览器
    var interval: TimeInterval    // 轮询间隔（秒）
    var expiresAt: Date
    var instruction: String?
}

enum TokenPollOutcome: Equatable {
    case pending                 // authorization_pending → 继续
    case slowDown                // slow_down → interval + 5s
    case token(MicrosoftLiveTokenPair)
    case failure(FclError)       // expired_token / access_denied / 网络
}

struct MicrosoftLiveTokenPair: Equatable { var liveAccessToken: String; var liveRefreshToken: String }
struct MicrosoftExchangeResult: Equatable {
    var mcAccessToken: String; var tokenType: String; var expiresAt: Date
    var profileUUID: String; var profileName: String; var liveRefreshToken: String
}
struct XboxAuthOutcome: Equatable { var token: String; var userHash: String }

enum AuthProtocol {
    // —— 微软：请求体 ——
    static func deviceCodeBody(clientId: String) -> [String: String]
    static func deviceCodeTokenBody(clientId: String, deviceCode: String) -> [String: String]
    static func refreshTokenBody(clientId: String, refreshToken: String) -> [String: String]
    static func xboxLiveBody(liveAccessToken: String) -> [String: Any]
    static func xstsBody(xboxToken: String) -> [String: Any]
    static func minecraftLoginBody(userHash: String, xstsToken: String) -> [String: String]
    static func identityToken(userHash: String, xstsToken: String) -> String   // "XBL3.0 x=\(uhs);\(xsts)"

    // —— 微软：解析与映射（纯） ——
    static func parseDeviceCode(_ data: Data, now: Date) -> Result<MicrosoftDeviceCodeSession, FclError>
    static func parseTokenPoll(_ data: Data, statusCode: Int, now: Date) -> TokenPollOutcome
    static func parseXboxAuth(_ data: Data, statusCode: Int, expectedUserHash: String?) -> Result<XboxAuthOutcome, FclError>
    static func parseMinecraftLogin(_ data: Data, statusCode: Int, now: Date)
        -> Result<(accessToken: String, tokenType: String, expiresAt: Date), FclError>
    static func parseProfile(_ data: Data, statusCode: Int) -> Result<(uuid: String, name: String), FclError>
    static func nextInterval(current: TimeInterval, outcome: TokenPollOutcome) -> TimeInterval
    static func mapXstsError(xerr: Int64?, httpStatus: Int) -> FclError
        // 2148916233 → 该微软账号没有 Xbox 档案
        // 2148916238 → 未成年账号未加入家庭组
        // 2148916235 → 所在地区不支持 Xbox Live
        // 2148916227 → 账号已被封禁
        // 401 且无 XErr → "XSTS 授权被拒（响应异常）"
    static func mapOwnershipFailure(statusCode: Int) -> FclError   // "未检测到该账号拥有 Minecraft"

    // —— 外置（Yggdrasil）：请求体与解析 ——
    static func yggdrasilAuthenticateBody(username: String, password: String, clientToken: String) -> [String: Any]
    static func yggdrasilRefreshBody(accessToken: String, clientToken: String) -> [String: String]
    static func yggdrasilValidateBody(accessToken: String, clientToken: String) -> [String: String]
    static func parseYggdrasilAuth(_ data: Data, statusCode: Int) -> Result<YggdrasilAuthOutcome, FclError>
    static func parseYggdrasilRefresh(_ data: Data, statusCode: Int) -> Result<YggdrasilSession, FclError>
    static func newClientToken() -> String      // UUID().uuidString，按账户生成
}

struct YggdrasilAuthOutcome: Equatable {
    var accessToken: String; var clientToken: String
    var availableProfiles: [YggdrasilAuthService.GameProfile]
    var selectedProfile: YggdrasilAuthService.GameProfile?
}
struct YggdrasilSession: Equatable { var accessToken: String; var clientToken: String }
```

**阶段/端点常量（写死在 `AuthProtocol`，不随包分发凭据）**

| 阶段 | 方法与 URL |
|---|---|
| deviceCode | `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode`，表单 `client_id` + `scope=XboxLive.signin offline_access` |
| tokenPoll | `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/token`，`grant_type=urn:ietf:params:oauth:grant-type:device_code` + `client_id` + `device_code` |
| refresh | 同上 token 端点，`grant_type=refresh_token` + `client_id` + `refresh_token` |
| xbox | `POST https://user.auth.xboxlive.com/user/authenticate`，`RpsTicket="d="+liveAccessToken` |
| xsts | `POST https://xsts.auth.xboxlive.com/xsts/authorize`，`RelyingParty="rp://api.minecraftservices.com/"`，`SandboxId="RETAIL"`，`UserTokens=[xboxToken]` |
| minecraft | `POST https://api.minecraftservices.com/authentication/login_with_xbox`，`identityToken = "XBL3.0 x=<uhs>;<xstsToken>"` |
| ownership | `GET https://api.minecraftservices.com/entitlements/mcstore`（`Authorization: Bearer <mc token>`，非 200 → 「未拥有游戏」） |
| profile | `GET https://api.minecraftservices.com/minecraft/profile` → `id`(uuid) / `name` |

### 3.3 版本清单模型

```swift
enum VersionChannel: String, Codable { case release, snapshot, pending, unobfuscated, oldBeta, oldAlpha, unknown }

enum VersionTag: String, Hashable, CaseIterable { case release, snapshot, old, aprilFools }

struct VersionFilter: OptionSet, Hashable {
    let rawValue: Int
    static let release    = VersionFilter(rawValue: 1 << 0)
    static let snapshot   = VersionFilter(rawValue: 1 << 1)
    static let old        = VersionFilter(rawValue: 1 << 2)
    static let aprilFools = VersionFilter(rawValue: 1 << 3)
    static let `default`: VersionFilter = [.release]   // 与安卓默认态一致
}

struct GameVersionEntry: Codable, Hashable, Identifiable {
    var identifier: String        // 清单 id（如 1.20.1 / 23w13a_or_b）
    var channel: VersionChannel   // 由 type 归一
    var publishedAt: Date         // 清单 releaseTime
    var manifestURL: String       // 清单条目 url（**不再丢弃**，安装就用它）
    var id: String { identifier }
}

struct VersionCatalogSnapshot: Codable {
    var entries: [GameVersionEntry]
    var source: VersionCatalogSource      // .official / .bmcl / .cache
    var fetchedAt: Date
    var latestRelease: String?
    var latestSnapshot: String?
}

enum VersionCatalogSource: String, Codable { case official, bmcl, cache }

enum VersionFilterEngine {
    static func channel(fromType raw: String) -> VersionChannel
    static func tags(for entry: GameVersionEntry) -> Set<VersionTag>   // release / snapshot(+pending/unobfuscated) / old / aprilFools
    static func isAprilFools(id: String) -> Bool
    static func apply(filter: VersionFilter, keyword: String, to entries: [GameVersionEntry]) -> [GameVersionEntry]
    static func sort(_ entries: [GameVersionEntry]) -> [GameVersionEntry]   // publishedAt 倒序
}
```

**分类映射规则（写进 `VersionFilterEngine`，可断言）**

| 清单 `type` | `channel` | 打上的 `tags` |
|---|---|---|
| `release` | `.release` | `.release`（若 id 命中愚人节规则再叠 `.aprilFools`） |
| `snapshot` | `.snapshot` | `.snapshot` |
| `pending` / `unobfuscated` | 对应 channel | `.snapshot`（PRD VER-03：快照过滤要覆盖这两类） |
| `old_beta` | `.oldBeta` | `.old` |
| `old_alpha` | `.oldAlpha` | `.old` |

- 过滤判定：`tags ∩ filter` 非空即命中（四个勾选可任意叠加）。
- 愚人节识别：`isAprilFools(id:)` = 已知集合命中 ∪ 规则命中。已知集合含 `15w14a`、`1.rv-pre1`、`3D Shareware v1.34`、`20w14infinite`、`22w13oneblockatatime`、`23w13a_or_b`、`24w14potato`、`25w14craftmine`；规则命中含后缀 `_a_or_b` 或包含 `oneblockatatime` / `craftmine` / `infinite` / `shareware`（大小写不敏感）。
- 搜索：`identifier.lowercased().contains(keyword)`，即时生效；空关键词不过滤。
- 不设条数上限（`.prefix(100)` 删除）。

### 3.4 Shell 模型

```swift
enum ShellPage: String, CaseIterable, Hashable {
    case launch, manage, download, controller, multiplayer, setting   // 侧边栏 6 项
    case account, version                                            // 非侧边栏项，仅右列卡片进入
    var isSidebarItem: Bool { … }
    var title: String { … }        // 启动 / 管理 / 下载 / 控制器 / 联机 / 设置 / 账户 / 版本
    var iconName: String { … }
}

enum ShellLayoutMode { case threeColumn, compact
    static func resolve(width: CGFloat) -> ShellLayoutMode { width >= 700 ? .threeColumn : .compact }
}

enum ShellRoute {
    /// 管理页无选中实例 → 回退版本页并给一行提示（主理人 Q-10 照搬安卓）
    static func destination(for page: ShellPage, hasSelectedProfile: Bool) -> (page: ShellPage, notice: String?)
}
```
`ShellNavigationState`（`@MainActor final class : ObservableObject`）**不进纯文件**（依赖 Combine），声明在 `Features/Shell/ShellContainerView.swift`：
```swift
@MainActor final class ShellNavigationState: ObservableObject {
    @Published var page: ShellPage = .launch
    @Published var history: [ShellPage] = []      // 「返回」项
    @Published var notice: String?                // 顶部一行提示（如「尚无选中实例」）
    func select(_ page: ShellPage, hasSelectedProfile: Bool)
    func back()
}
```

### 3.5 类图（Mermaid）

```mermaid
classDiagram
    class Account {
        +String identifier
        +String playerName
        +Kind kind
        +String accessToken
        +Date tokenExpiresAt
        +String? authServer
        +String? authServerName
        +String skinModel
        +String? capeHash
        +String? refreshToken
        +String? clientToken
        +String? skinFile
        +kindDisplayName() String
        +tokenIsExpired(reference) Bool
    }

    class AccountStore {
        +list() [Account]
        +upsert(account) void
        +remove(identifier) void
        +tokenFor(id) String
        +refreshTokenFor(id) String
        +account(for) Account?
        +rename(id, to) void
        +sanitizedForPersistence(accounts, keychainBacked) [Account]
    }

    class KeychainStore {
        <<enum>>
        +saveToken(token, identifier) Bool
        +loadToken(identifier) String?
        +saveRefreshToken(token, identifier) Bool
        +loadRefreshToken(identifier) String?
        +deleteToken(identifier) Bool
    }

    class AuthService {
        +shared AuthService
        +refresh(account) Result~Account, FclError~
        +openVerificationPage(urlString) void
        +amethystPayload(account, accountStore) AmethystAccountPayload
    }

    class MicrosoftAuthService {
        +shared MicrosoftAuthService
        +requestDeviceCode(clientId) Result~MicrosoftDeviceCodeSession, FclError~
        +pollForLiveToken(clientId, session, progress) Result~MicrosoftLiveTokenPair, FclError~
        +exchange(liveAccessToken, liveRefreshToken, progress) Result~MicrosoftExchangeResult, FclError~
        +refresh(liveRefreshToken, clientId, progress) Result~MicrosoftExchangeResult, FclError~
        +cancel() void
    }

    class AuthProtocol {
        <<enum>>
        +deviceCodeBody(clientId) [String:String]
        +xboxLiveBody(liveAccessToken) [String:Any]
        +xstsBody(xboxToken) [String:Any]
        +minecraftLoginBody(userHash, xstsToken) [String:String]
        +identityToken(userHash, xstsToken) String
        +parseTokenPoll(data, statusCode, now) TokenPollOutcome
        +parseXboxAuth(data, statusCode, expectedUserHash) Result
        +mapXstsError(xerr, httpStatus) FclError
        +yggdrasilAuthenticateBody(username, password, clientToken) [String:Any]
        +yggdrasilRefreshBody(accessToken, clientToken) [String:String]
        +newClientToken() String
    }

    class YggdrasilAuthService {
        +shared YggdrasilAuthService
        +probe(server) Result~ServerInfo, FclError~
        +authenticate(server, username, password, clientToken) Result~YggdrasilAuthOutcome, FclError~
        +makeAccount(outcome, profile, server, clientToken) Account
        +refresh(server, account, clientToken) Result~YggdrasilSession, FclError~
        +validate(server, accessToken, clientToken) Result~Bool, FclError~
    }

    class VersionCatalogService {
        +shared VersionCatalogService
        +loadCatalog(forceRefresh) Result~VersionCatalogSnapshot, FclError~
        +versionJSONURLCandidates(entry) [URL]
        +saveCache(snapshot) void
    }

    class VersionCatalogStore {
        +State state
        +VersionFilter filter
        +String keyword
        +reload(force) void
        +visibleEntries() [GameVersionEntry]
    }

    class GameVersionEntry {
        +String identifier
        +VersionChannel channel
        +Date publishedAt
        +String manifestURL
    }

    class VersionFilterEngine {
        <<enum>>
        +tags(for) Set~VersionTag~
        +isAprilFools(id) Bool
        +apply(filter, keyword, entries) [GameVersionEntry]
        +sort(entries) [GameVersionEntry]
    }

    class VersionInstallService {
        +install(entry, loader, progress) Result~LauncherProfile, FclError~
        +install(manifestId, loader, progress) Result~LauncherProfile, FclError~
    }

    class DownloadService {
        +fetchCatalog(filter) Result~[GameVersionMeta], FclError~
        +enqueue(tasks) void
        +runPending() void
        +cancel(id) void
        +progressStream() AsyncStream~Progress~
    }

    class VersionRepository {
        +resolveChain(versionId) Result~GameVersionMeta, FclError~
        +register(profile) void
        +cache(manifest) void
    }

    class ShellNavigationState {
        +ShellPage page
        +[ShellPage] history
        +String? notice
        +select(page, hasSelectedProfile) void
        +back() void
    }

    class ShellRoute {
        <<enum>>
        +destination(page, hasSelectedProfile) (ShellPage, String?)
    }

    class LaunchActionController {
        +GameLaunchContext? context
        +launch(profileId, profiles, accountStore, options) void
    }

    AccountStore ..> Account : 持久化
    AccountStore ..> KeychainStore : 双令牌存取
    AuthService ..> MicrosoftAuthService : refresh .microsoft
    AuthService ..> YggdrasilAuthService : refresh .external
    MicrosoftAuthService ..> AuthProtocol : 请求体/解析/映射
    YggdrasilAuthService ..> AuthProtocol : 请求体/解析
    MicrosoftAuthService ..> AccountStore : 写 refreshToken
    VersionCatalogStore ..> VersionCatalogService : reload
    VersionCatalogStore ..> VersionFilterEngine : 过滤/排序
    VersionCatalogService ..> GameVersionEntry : 产出
    VersionFilterEngine ..> GameVersionEntry : 分类
    VersionInstallService ..> GameVersionEntry : 取 manifestURL
    VersionInstallService ..> DownloadService : 入队 jar/库
    VersionInstallService ..> VersionRepository : 注册/缓存
    DownloadService ..> VersionCatalogService : fetchCatalog 委托
    ShellNavigationState ..> ShellRoute : 解析管理页回退
    ShellNavigationState ..> LaunchActionController : 启动按钮
```

---

## 4. 程序调用流程

### 4.1 微软设备码五段令牌交换（AUTH-01 / AUTH-02 / AUTH-03）

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant D as CreateAccountDialog(微软)
    participant MS as MicrosoftAuthService
    participant P as AuthProtocol
    participant O as 微软 OAuth
    participant X as Xbox Live / XSTS
    participant M as api.minecraftservices.com
    participant S as AccountStore / KeychainStore

    U->>D: 点「微软账户」
    D->>D: 读 ConfigStore.microsoftClientId
    alt Client ID 为空
        D-->>U: 提示 + 「去设置填写」按钮（不静默失败）
    end
    D->>MS: requestDeviceCode(clientId)
    MS->>P: deviceCodeBody(clientId)
    MS->>O: POST /consumers/oauth2/v2.0/devicecode
    O-->>MS: user_code / verification_uri / interval / expires_in
    MS->>P: parseDeviceCode(data, now)
    MS-->>D: MicrosoftDeviceCodeSession
    D-->>U: 显示 user_code（可复制）+ 「打开浏览器」

    loop 每 interval 秒，直到成功 / 过期 / 用户取消
        MS->>P: deviceCodeTokenBody(clientId, deviceCode)
        MS->>O: POST /consumers/oauth2/v2.0/token（device_code）
        O-->>MS: authorization_pending | slow_down | token
        MS->>P: parseTokenPoll(data, statusCode, now)
        alt pending / slow_down
            MS->>P: nextInterval(current, outcome)
            MS-->>D: 进度「等待浏览器确认…」
        else token
            MS-->>MS: MicrosoftLiveTokenPair
        end
    end
    Note over MS: 用户取消 → Task 取消 → 轮询立即停，无残留请求

    MS->>P: xboxLiveBody(liveAccessToken)
    MS->>X: POST user.auth.xboxlive.com/user/authenticate
    X-->>MS: Token + DisplayClaims.xui[0].uhs
    MS->>P: parseXboxAuth(data, status, expected: nil)
    MS-->>D: 阶段「正在验证 Xbox 账号…」

    MS->>P: xstsBody(xboxToken)
    MS->>X: POST xsts.auth.xboxlive.com/xsts/authorize
    X-->>MS: xstsToken（或 401 + XErr）
    MS->>P: parseXboxAuth(data, status, expected: uhs)
    Note over P: uhs 与上一步不一致 → 报「响应异常」；401 走 mapXstsError 映射人话
    MS-->>D: 阶段「正在授权 XSTS…」

    MS->>P: minecraftLoginBody(uhs, xstsToken)
    MS->>M: POST authentication/login_with_xbox（XBL3.0 x=uhs;xsts）
    M-->>MS: access_token + token_type + expires_in
    MS->>P: parseMinecraftLogin(data, status, now) → expiresAt = now + expires_in
    MS-->>D: 阶段「正在登录 Minecraft…」

    MS->>M: GET entitlements/mcstore（Bearer）
    M-->>MS: 200 / 其它
    MS->>P: mapOwnershipFailure(statusCode)
    MS-->>D: 阶段「正在校验是否拥有游戏…」

    MS->>M: GET minecraft/profile（Bearer）
    M-->>MS: id(uuid) + name
    MS->>P: parseProfile(data, status)
    MS-->>D: 阶段「正在读取游戏档案…」

    MS-->>D: MicrosoftExchangeResult
    D->>S: upsert(Account .microsoft, identifier=profile.uuid, playerName=profile.name,
    D->>S:   accessToken=mcToken, refreshToken=liveRefreshToken, tokenExpiresAt)
    S->>S: accessToken/refreshToken 入 Keychain，JSON 里置空
    D-->>U: 账户卡片出现并设为当前账户

    Note over U,S: 刷新（AUTH-03）：POST token（grant_type=refresh_token）→ 新 live 对 → 重跑上面 4 段 → 回写
```

### 4.2 外置登录角色选择与令牌落库（AUTH-04 / AUTH-05）

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant D as CreateAccountDialog(外置) / ExternalLoginForm
    participant Y as YggdrasilAuthService
    participant P as AuthProtocol
    participant SV as 认证服务器
    participant CS as AuthServerStore / AccountStore / KeychainStore

    U->>D: 左列选服务器 + 输用户名/密码
    D->>P: newClientToken()（按账户生成，非单例常量）
    D->>Y: authenticate(server, username, password, clientToken)
    Y->>P: yggdrasilAuthenticateBody(username, password, clientToken)
    Y->>SV: POST <baseURL>/authserver/authenticate
    SV-->>Y: accessToken + clientToken + availableProfiles[] + selectedProfile
    Y->>P: parseYggdrasilAuth(data, statusCode)
    alt availableProfiles.count > 1
        Y-->>D: YggdrasilAuthOutcome（多角色）
        D-->>U: 角色选择列表（名称 + UUID）
        U->>D: 选定角色
    else 单角色 / 仅 selectedProfile
        D->>D: 直接采用 selectedProfile（不弹窗）
    end
    D->>Y: makeAccount(outcome, profile, server, clientToken)
    Note over Y: accessToken 写真令牌（不再是空串）；clientToken 落库
    D->>CS: upsert(Account .external, authServer, authServerName, accessToken, clientToken)
    CS->>CS: token 入 Keychain（account / refresh 两条），JSON 置空
    D-->>U: 卡片显示「角色名 + 服务器名」，设为当前账户

    Note over Y,SV: 刷新：POST <baseURL>/authserver/refresh（accessToken + clientToken）
    Note over Y,SV: 403 → 可选 POST /authserver/validate 区分「令牌失效」与「服务器不可达」→ 提示重新登录
```

### 4.3 全版本清单加载与任意版本安装（VER-01 ~ VER-04）

```mermaid
sequenceDiagram
    autonumber
    participant U as 用户
    participant DL as DownloadHomeView（游戏标签）/ VersionCatalogListView
    participant CS as VersionCatalogStore
    participant C as VersionCatalogService
    participant FE as VersionFilterEngine
    participant NET as 官方 / BMCL
    participant IV as VersionInstallView
    participant IS as VersionInstallService
    participant DS as DownloadService
    participant R as VersionRepository
    participant L as MinecraftDirectoryLayout

    U->>DL: 打开「下载 → 游戏」（或点刷新）
    DL->>CS: reload(force)
    CS->>C: loadCatalog(forceRefresh)
    C->>NET: GET piston-meta.../mc/game/version_manifest_v2.json
    alt 官方失败 / 超时
        C->>NET: GET bmclapi2.bangbang93.com/mc/game/version_manifest.json
    else 两源皆败
        C->>C: 读 Paths.cacheRoot 上次成功快照 → source = .cache
        C-->>CS: 缓存快照（或 FclError 明确原因）
    end
    NET-->>C: versions[]（id / type / releaseTime / url）——不截断
    C->>C: 解码为 [GameVersionEntry]（含 manifestURL）
    C->>C: saveCache(snapshot)（原子写）
    C-->>CS: VersionCatalogSnapshot
    CS->>FE: apply(filter, keyword, entries) + sort
    CS-->>DL: visibleEntries（版本号 + 类型 + 日期）
    U->>CS: 勾选 正式版/快照/旧版/愚人节（可叠加）+ 输入关键词
    CS->>FE: apply(...) 即时刷新列表

    U->>DL: 点某条版本 → 安装确认
    DL->>IV: VersionInstallView(entry)
    U->>IV: 选加载器（原版 / Fabric / Forge / NeoForge / Quilt / LiteLoader / OptiFine）+ 开始安装
    IV->>IS: install(entry, loader, progress)
    IS->>IS: InstallPreflightService.check（磁盘不足直接拦下给原因）
    IS->>C: versionJSONURLCandidates(entry)
    IS->>NET: GET entry.manifestURL（失败 → BMCL 同路径 → BMCL /mc/game/<id>.json）
    NET-->>IS: 版本 JSON（libraries / assetIndex / inheritsFrom / downloads.client）
    IS->>IS: ManifestParser.parseVersion
    alt 有 inheritsFrom
        IS->>NET: GET 父版本 JSON（同上候选顺序）
        IS->>IS: 父 JSON 也落盘，供 resolveChain 合并
    end
    IS->>L: versionJsonURL(id) / versionJarURL(id) / libraryJarURL(path)
    IS->>R: cache(manifest) + register(LauncherProfile)
    IS->>DS: enqueue（jar + libraries，带 SHA1 + 镜像候选）
    DS-->>IS: 进度 / 校验通过（SHA1 不符报 SHA1_MISMATCH）
    IS-->>IV: InstallProgress.finished
    IV-->>U: 安装完成；版本页出现该实例（无选中实例时自动设为选中）
```

---

## 5. 任务列表（T01 → T05，按依赖顺序，可一次性批量实施）

> 全部 5 个任务中，T01 完成后其余任务的接口契约即冻结；T03/T04/T05 之间**无相互依赖**（可并行或任一顺序实施）。每个任务结束时工程必须**可编译**（云端 macOS 通过）。

### T01 · 地基与契约（模型 / 存储 / 版本号 / 纯函数测试骨架）｜P0

**依赖**：无（第一个任务，含项目基础设施）

**源文件**
| 动作 | 路径 |
|---|---|
| ~ | `App/Info.plist`（0.4.0 / build 45） |
| ~ | `Core/Models/Account.swift` |
| ~ | `Core/Models/AppConfiguration.swift` |
| ~ | `Core/Stores/KeychainStore.swift` |
| ~ | `Core/Stores/AccountStore.swift` |
| ~ | `Core/Stores/ConfigStore.swift` |
| ~ | `Core/Utils/Paths.swift`（新增 `skinsRoot`） |
| ＋ | `Core/Models/VersionCatalog.swift` |
| ＋ | `Core/Models/ShellModels.swift` |
| ＋ | `Tools/protocol-test/parity-selftest.swift` |
| ~ | `.github/workflows/build-ios.yml`（只改 `Protocol loopback self-test` 步骤的 `swiftc` 文件列表） |

**验收点**
1. `App/Info.plist` 为 `0.4.0` / `45`，其余键（`FCLCEBuildChannel`、URL scheme `fclce`）未变。
2. 旧 `accounts.json`（无 `refreshToken`/`clientToken`/`skinFile`）能正常解码；`AccountStore.sanitizedForPersistence` 同时清空 `accessToken` 与 `refreshToken`（断言覆盖）。
3. Keychain 三新方法在无签名环境下返回 `false`/`nil` 而不崩溃（沿用既有降级语义，`AccountStore` 回退 JSON 明文）。
4. CI `Protocol loopback self-test` 通过，且新增断言覆盖：四个过滤可叠加、`pending`/`unobfuscated`→快照、`old_beta`/`old_alpha`→旧版、愚人节识别（含 `23w13a_or_b`、`15w14a`、`24w14potato`）、排序为 `publishedAt` 倒序、`ShellRoute.destination(.manage, hasSelectedProfile: false) == (.version, "尚无选中实例")`、`ShellPage.isSidebarItem` 只对 6 项为真、`ShellLayoutMode.resolve(width: 699/700)` 边界。
5. `Paths.skinsRoot` 进入 `requiredDirectories`（`ensureDirectories` 不抛错）。

---

### T02 · 领域服务（微软设备码 / 外置真令牌 / 双源清单 / 安装）｜P0

**依赖**：T01

**源文件**
| 动作 | 路径 |
|---|---|
| ＋ | `Core/Services/AuthProtocol.swift` |
| ＋ | `Core/Services/MicrosoftAuthService.swift` |
| ＋ | `Core/Services/VersionCatalogService.swift` |
| ~ | `Core/Services/AuthService.swift` |
| ~ | `Core/Services/YggdrasilAuthService.swift` |
| ~ | `Core/Services/DownloadService.swift` |
| ~ | `Core/Services/VersionInstallService.swift` |
| ~ | `Core/Services/SkinPreviewService.swift` |
| ~ | `App/AppContainer.swift` |

**验收点**
1. 全仓 grep：`OAUTH_EXCHANGE_PENDING`、`REFRESH_PENDING`、`placeholder`、`.prefix(100)`、`Player\(count` 全部消失（若 `AuthService.openVerificationPage` 保留授权码相关常量，仅保留 URL 构造，不再返回占位错误）。
2. `MicrosoftAuthService` 五段各有阶段回调（阶段枚举 = `xbox/xsts/minecraft/ownership/profile`）；XSTS 返回 uhs 与 Xbox 步不一致时报「响应异常」；401+`XErr` 映射为人话（33/38/35/27 四码）。
3. 轮询支持取消：取消后 `Task` 结束、不再发请求；`slow_down` 使 `interval += 5`；`expired_token`/`access_denied` 终止并给可读原因。
4. `AuthService.refresh(account:)` 分派：`.offline` 直接成功、`.microsoft` 走 `MicrosoftAuthService.refresh`（换 live 对后重跑 4 段）、`.external` 走 `YggdrasilAuthService.refresh`；任何分支都返回真实 `Result` 而非常量失败。
5. `YggdrasilAuthService.authenticate` 返回的 `accessToken` 落到 `Account.accessToken`（非空）且 `clientToken` 按账户生成（同服务器两账户不共用）。
6. `VersionCatalogService.loadCatalog` 三级回退（官方 → BMCL → 缓存），`GameVersionEntry.manifestURL` 非空，条目数不被截断；`DownloadService.fetchCatalog` 旧签名仍可用（委托实现）。
7. `VersionInstallService.install(entry:...)` 用 `manifestURL` 取 JSON，父版本 JSON 也落盘；jar/库目的地来自 `MinecraftDirectoryLayout.defaultLayout`。
8. 编译通过（云端 macOS）；**令牌不出现在任何 `Logging.note/error` 调用**（grep 复核：只允许打印阶段名与 `profileName`）。

---

### T03 · 壳层（自绘三栏 / 侧边栏 / 右列 / 启动页）｜P0

**依赖**：T01、T02

**源文件**
| 动作 | 路径 |
|---|---|
| ＋ | `Features/Shell/ShellContainerView.swift` |
| ＋ | `Features/Shell/ShellRightColumn.swift` |
| ~ | `App/ContentView.swift` |
| ~ | `Features/Launch/LaunchView.swift` |

**验收点**
1. 根视图**无 `TabView`**；iPad 与 iPhone 横屏（宽 ≥ 700pt）呈现「侧边栏 + 内容 + 右列（约 25% 宽）」，iPhone 竖屏呈现「侧边栏 + 内容区」且右列卡片折叠进启动页顶部。
2. 侧边栏**只有 6 项 + 返回**（启动 / 管理 / 下载 / 控制器 / 联机 / 设置 + 返回）；点任一项切页并同步高亮；「返回」按 `history` 回退；`.account`/`.version` 不出现在侧边栏。
3. 切页过渡为淡入 + 上滑（约 30pt）250ms；`UIScale` 六档仍生效（根视图保留 `.dynamicTypeSize`）。
4. 右列（或折叠卡片条）含：下载进度（无任务时隐藏）、账户卡（点 → 账户页）、版本卡（点 → 版本页，齿轮 → 该实例 `VersionSettingsView`）、启动按钮（长按弹渲染器选择）；`LaunchActionController` 复用 `GameLaunchContext` 逻辑，`fullScreenCover` 仍走 `GameSurfaceView`。
5. 侧边栏点「管理」且当前无选中实例 → 跳到版本页并显示一行「尚无选中实例」（`ShellRoute` 驱动）。
6. 启动页含公告卡（标题 + 日期 + 内容 + 「隐藏」按钮，隐藏后持久化于 `ConfigStore.hideAnnouncement`）与皮肤预览区；无皮肤时显示占位角色并在界面标注「占位」，**不伪造纹理**。
7. `RuntimeBridge.start()` 仍恒失败、`LaunchView` / 启动链路的诚实边界文案不删除。

---

### T04 · 账户页（三类账户 + 皮肤编辑）与版本页两列｜P0

**依赖**：T01、T02、T03

**源文件**
| 动作 | 路径 |
|---|---|
| ＋ | `Features/Accounts/CreateAccountDialog.swift` |
| ＋ | `Features/Accounts/SkinEditorView.swift` |
| ~ | `Features/Accounts/AccountListView.swift` |
| ~ | `Features/Accounts/MicrosoftLoginView.swift` |
| ~ | `Features/Accounts/ExternalLoginView.swift` |
| ~ | `Features/Accounts/SkinPreviewView.swift` |
| ~ | `Features/Versions/VersionListView.swift` |
| ~ | `Features/Versions/VersionInstallView.swift` |

**验收点**
1. 账户页左列 30%：标题「创建账户」+ 离线 + 微软 + 认证服务器列表（含预设 + 自定义）+ 「添加认证服务器」；右列 70% 卡片列表。
2. 卡片至少含：选中圆点 / 头像（有本地皮肤取纹理，否则首字母 + 类型图标）/ 名称 / 类型或服务器名（副标题区分微软 / 离线 / 服务器名）；操作含刷新 / 复制 UUID / 编辑改名 / 皮肤 / 删除（删除同步清 Keychain 两条令牌）。
3. 离线创建：名称输入框（非空、去首尾空格、重名提示），**默认名不再是 `PlayerN`**。
4. 微软创建：设备码界面（验证码可复制、打开浏览器、轮询中显示「等待浏览器确认…」、取消立刻停轮询）；Client ID 未配置给出去设置填写的引导，不静默失败。
5. 外置创建：服务器只读 + 用户名/密码；返回 2 个以上角色时出现角色列表（名称 + UUID），单选即完成；账号 `accessToken` 非空可回读。
6. 皮肤编辑：`.fileImporter` 选 PNG → 落 `skins/<id>.png` → 切 Steve/Alex → 预览即时更新 → 可重置；`SkinPreviewView` 无皮肤时标注「占位」。
7. 版本页左列 5 控件（搜索 / 实例列表 / 刷新 / 新建实例 / 渲染器）+ 右列分类 Tab（全部 / Fabric / Forge / NeoForge / 其他，无该加载器实例给空态）；**版本页不再有「安装版本」菜单项**。
8. 安装确认页：显示版本号/类型/日期 + 加载器单选（非「原版」项明确标注「仅合成元数据，真实安装器 P1」，不假装已装）+ 进度 + 失败原因。

---

### T05 · 下载 / 管理 / 设置 / 联机 / 控制器五页分区化 + 文档收尾｜P0（控制器为 P1）

**依赖**：T01、T02、T04（下载页「游戏」标签依赖 T04 的 `VersionCatalogListView`）

**源文件**
| 动作 | 路径 |
|---|---|
| ~ | `Features/Download/DownloadHomeView.swift` |
| ~ | `Features/Download/SharedCatalogView.swift` |
| ~ | `Features/Manage/ManageHomeView.swift` |
| ~ | `Features/Settings/SettingsView.swift` |
| ~ | `Features/Multiplayer/MultiplayerHomeView.swift` |
| ~ | `Features/Controls/ControlPaletteView.swift` |
| ~ | `docs/ios-parity-checklist.md` |

**验收点**
1. 下载页 8 个**等宽**标签（游戏 / 整合包 / 模组 / 蓝图 / 资源包 / 世界 / 光影 / 收藏，顺序不变）；「游戏」标签内容 = `VersionCatalogListView`（四勾选过滤器 + 搜索 + 刷新 + 加载态 + 失败重试态 + 列表显示版本号/类型/日期）；任务面板入口从导航栏按钮改为右列进度入口（紧凑模式保留可达入口）。
2. 管理页 8 分区（游戏设置 / 管理 / 安装器 / 模组 / 世界 / 资源包 / 光影 / 蓝图）可切；`ModListView` / `WorldListView` / `ResourcePackListView` / `ShaderPackListView` / `BlueprintListView` 挂对应分区；「游戏设置」「安装器」有内容或明确空态说明；整合包入口移出管理页（在下载页「整合包」标签）。
3. 设置页 4 分区（全局游戏设置 / 启动器 / 插件 / 关于）可切；全局游戏设置聚合渲染器/内存/分辨率；启动器聚合主题/UI 缩放/下载源 + **微软登录 Client ID 输入**；插件分区写明 iOS 无插件体系及原因（不留空 Tab）；关于保留 FCL-Team 署名、官方地址、GPL-3.0 与「社区非官方版」声明。
4. 联机页：左列三入口（陶瓦 / 红石 / 关于）+ 「启用多人联机」开关 + 开房/加入两份教程 + 红石节点区 + 导出日志（仍走系统分享面板）；既有 7 项功能全部保留。
5. 控制器页 3 子页（下载 / 管理 / 仓库），`ControlPaletteView`、`TouchLayoutEditorView`、`LayoutShareView` 均在「管理」可达（PRD 标 P1，本版落地结构即可）。
6. `docs/ios-parity-checklist.md` 更新 V-03 / A-02 / A-04 状态与断言计数，并写明「未真机验证」项。
7. 全部页面在 iPhone 竖屏（375pt 宽）无横向溢出、无控件遮挡（本地仅通读 + 布局约束自查，真机验证如实标注未做）。

---

## 6. 依赖包 / 系统框架清单

**不引入任何 SPM 第三方依赖**（`project.yml` 不加 `packages:`）。仅使用系统框架：

| 框架 | 用途 | 引入位置 |
|---|---|---|
| Foundation | 网络之外的模型/JSON/文件/日期 | 全部 Core 文件 |
| FoundationNetworking（`#if canImport` 条件引入） | 仅 Linux `swiftc` 单测需要；App 端不生效 | `AuthProtocol.swift` 如直接引用 `URLRequest`（若不需要则省略） |
| SwiftUI | 全部 View | `Features/**`、`App/**` |
| Combine | `ObservableObject` / `@Published` | `ShellContainerView`、`VersionCatalogService`、`AppContainer` |
| UIKit | `UIPasteboard`、`UIApplication.open`、`UIImage`、`UIFont` | 账户页、设备码页、皮肤服务 |
| AuthenticationServices | `ASWebAuthenticationSession`（仅「打开验证页」兜底）+ `ASPresentationAnchor` | `AuthService`（既有） |
| Security | Keychain（`SecItemAdd/Update/CopyMatching/Delete`） | `KeychainStore`（既有） |
| CryptoKit | SHA1 校验（既有 `Hashing`） | `DownloadService`（不变） |
| SceneKit | 皮肤 3D 预览（既有） | `SkinPreviewService` / `SkinPreviewView` |
| UniformTypeIdentifiers | 皮肤文件选择 `.png` | `SkinEditorView` |

**CI 侧新增编译输入（无新包）**：`swiftc` 追加 4 个纯文件（`VersionCatalog.swift`、`DateFormatting.swift`、`AuthProtocol.swift`、`ShellModels.swift`）+ `Tools/protocol-test/parity-selftest.swift`。注意：这 4 个文件**不得** import UIKit / SwiftUI / Combine / Security / CryptoKit / SceneKit，否则 Linux 编译失败。

---

## 7. 共享知识（跨文件约定，工程师必须遵守）

1. **命名**：类型 `UpperCamelCase`、方法与属性 `lowerCamelCase`；常量枚举用 `static let`；**不逐字复制 Android 标识符**（洁净室：用 `GameVersionEntry` 而非 `GameVersionNumber`；用 `VersionFilterEngine` 而非 `GameVersionNumber.isAprilFools` 的搬运）。新增文件命名与 §2 清单一致。
2. **错误处理**：所有服务返回 `Result<T, FclError>` 或 `async -> Result<T, FclError>`；用 `FclError.make(code:, reason:, underlying:, cancellable:, suggestion:)`，`code` 全大写下划线（如 `OAUTH_CLIENT_ID_MISSING` / `CATALOG_FETCH_FAILED` / `XSTS_NO_XBOX_ACCOUNT` / `REFRESH_TOKEN_EXPIRED` / `MANIFEST_URL_INVALID` / `SHA1_MISMATCH`）。**禁止静默失败**：失败必须有中文 `reason`，用户可做的操作写进 `suggestion`。
3. **线程**：`View` 与 `ObservableObject` 状态类标 `@MainActor`（`ShellNavigationState`、`VersionCatalogStore`、`LaunchActionController`）；`Core/Services` 的网络方法是 `async` 非 MainActor，内部不碰 UI；需要回调 UI 时显式 `await MainActor.run { }`；不要用 `DispatchQueue.main.asyncAfter` 做轮询。
4. **纯函数可测边界**（Linux `swiftc` 可断言）：`Core/Models/VersionCatalog.swift`、`Core/Services/AuthProtocol.swift`、`Core/Models/ShellModels.swift`。三文件**只 import Foundation**；不得出现 `URLSession`、`UIImage`、`ObservableObject`、`@MainActor`（`@MainActor` 可以但不必要，避免）。断言一律写成纯输入 → 纯输出。
5. **URL 与超时/重试**：
   - 网络超时：请求 `timeoutIntervalForRequest = 20s`、`timeoutIntervalForResource = 60s`；下载仍由 `DownloadService` 管（断点续传 + SHA1），不改。
   - 清单/版本 JSON 候选顺序：`官方 → BMCL 同路径 → BMCL 备用路径`，逐候选失败才换；每次成功记录 `source` 便于展示「来源：BMCL / 缓存」。
   - 不重试的失败：4xx 业务拒绝（认证失败、403、未拥有游戏）；可重试：5xx / 超时 / 网络中断（最多 2 次，间隔 1s、2s）。
   - 轮询（设备码）不是重试：按 `interval`，`slow_down` 加 5s，用户取消立刻停。
6. **令牌红线**：`accessToken` / `refreshToken` / `deviceCode` / `clientToken` **绝不进 `Logging.note/error`、绝不进诊断包、绝不进 Crash 描述、绝不写进 accounts.json 明文**（迁移成功即置空）；日志只允许 `kind` / `playerName` / `profileUUID` / 阶段名。`AuthService.amethystPayload` 仍是唯一令牌注入通道（0600 账户文件 + 启动参数），本版不改这条路径。
7. **持久化**：一律 `AtomicFile.write`；JSON 编码用 ISO 8601 日期；清单缓存落 `Paths.cacheRoot`，皮肤落 `Paths.skinsRoot`，版本 JSON 落 `MinecraftDirectoryLayout` 对应位置（见下）——**不在其它文件硬编码应用数据目录**（`Paths` 是唯一入口）。
8. **目录语义（两套根，别混）**：`Paths.versionsRoot` = 启动器缓存（`VersionRepository.cache/resolveChain` 用，`<id>.json`）；`MinecraftDirectoryLayout.defaultLayout` = `.minecraft` 游戏目录（`versions/<id>/<id>.json` + `<id>.jar`、`libraries/<path>`），安装产物必须落到后者，PRD 的「实存」验收按后者。
9. **诚实边界文案**：任何「未验证」的地方保留明确标注（本版仍不能进游戏）；加载器除「原版」外标「仅合成元数据」；缓存来源标「缓存」；皮肤缺失标「占位」。禁止写成「已验证」。
10. **合规**：不改许可证、不删 FCL-Team 署名与官方地址、不改 `FCLCEBuildChannel`；不内嵌任何 Client ID（源码里只允许出现「字段名」与「引导文案」，不允许出现形如 GUID 的凭据常量）。

---

## 8. 风险与待明确事项

| # | 风险 / 待明确 | 影响 | 处置（本设计的默认做法） |
|---|---|---|---|
| R-01 | **微软 OAuth 端点与 Client ID 配置未经真机验证**：设备码端点在 `login.microsoftonline.com/consumers/oauth2/v2.0/*`，用户自备的 Azure 应用必须开启「允许公共客户端流（device code）」；未开启会返回 `unauthorized_client` | 微软登录可能在某一步直接失败 | 错误码逐条映射人话（`unauthorized_client` → 「请在 Azure 应用里开启公共客户端/设备码流」）；交付说明如实写「未真机验证」；不接受把 Client ID 内嵌进包 |
| R-02 | **`AuthProtocol` 里 XSTS 错误码与 `entitlements` 语义来自公开文档/安卓行为对照**，具体响应字段大小写（`DisplayClaims.xui` 等）未实测 | 解析可能字段名不匹配导致误报 | 解析用 `CodingKeys` 兼容大小写两形（`Token/DisplayClaims/xui/uhs`）；解析失败统一走 `XSTS_RESPONSE_MALFORMED` 并保留 `underlying`；不基于未验证结果声称成功 |
| R-03 | **BMCL 版本 JSON 路径口径冲突**：PRD §4.3 说 `piston-meta …/v1/packages/<sha>/<id>.json` 在 BMCL 侧是 `/mc/game/<id>.json`，而 `DownloadMirrorService` 现按「同路径换主机」生成候选 | 任一单选可能 404 | `versionJSONURLCandidates` 按「官方原 URL → BMCL 同路径 → BMCL `/mc/game/<id>.json`」三候选顺序尝试，任一成功即用；失败给三条 URL 的实际状态码，便于一次性定位 |
| R-04 | **BMCL / 官方清单可达性受网络与地区限制**；BMCL 清单文件名是 `version_manifest.json`（无 `_v2`），字段可能缺 `sha1` | 冷启动可能两源皆败 | 三级回退 + 磁盘缓存（`source = .cache` 明确标注「缓存」）；UI 不显示空列表而显示原因与「重试」 |
| R-05 | **iOS 15 无 `NavigationSplitView`**，自绘三栏需自己处理安全区、键盘、旋转 | 布局细节可能在小屏/横屏溢出 | 用 `GeometryReader` 取宽并 clamp；内容区加 `minWidth: 0` + `.clipped()`；横竖屏切换后重新计算 `ShellLayoutMode`；不做 iOS 16+ API。真机布局需实测，本地只能静态自查 |
| R-06 | **CI 编译与断言的验证方式有限**：Linux 无 Xcode，只能靠 workflow 的 `swiftc`（4+文件白名单）与云端 macOS 编译；`Protocol loopback self-test` 步骤一旦编译失败会中断整条流水线（早于 xcodegen） | 纯文件误引 UIKit 会直接红灯 | 白名单文件严格只 import Foundation；断言失败用 `expect()` 计数并在末尾 `exit(1)`；**不要**把新断言塞进需要网络的路径 |
| R-07 | **刷新语义**：刷新要重跑全部 5 段（不只是换 access token），因此刷新期间会访问微软/Xbox/MC 三个域 | 弱网下刷新耗时、半途失败会让账户暂时不可用 | 保持旧令牌直到新链全部成功再回写（原子替换）；失败不回写、不清旧令牌，提示「请重新登录」；刷新期间 UI 显示进度且可取消 |
| R-08 | **`Account` 旧 JSON 兼容**：老版本 `accounts.json` 可能没有 `refreshToken`；同时老账户的 `accessToken` 若在 JSON 明文里 | 升级后旧账户可能无法刷新 | 新字段全部 Optional（`decodeIfPresent`）；旧微软账户 `refreshToken == nil` 时刷新直接返回 `REFRESH_TOKEN_EXPIRED` + 「请重新登录」；迁移逻辑对两条令牌同时处理 |
| R-09 | **文件归属与 License**：不改 GPL-3.0、不删署名、不新增第三方素材（皮肤文件由用户本地提供，不入包） | 合规 | 新增文件头部沿用工程现有注释风格，不引入外部代码片段；`docs/THIRD_PARTY_NOTICES.md` 不动 |
| R-10 | **P0 范围边界（主理人 Q-06）**：assetIndex 全量资源与真实加载器安装属 P1，UI 上必须如实标注 | 用户可能以为「装完就能进游戏」 | 安装确认页与完成提示保留「本版仍不能进游戏」；加载器非「原版」标「仅合成元数据」 |
| R-11 | **`ManageHomeView` 的「游戏设置」分区依赖选中实例**，无选中实例时的空态与 `ShellRoute` 提示需一致 | 两处提示文案不一致会让验收口径模糊 | 统一文案常量：`ShellRoute.destination` 与页面空态共用同一字符串「尚无选中实例」 |
| R-12 | **版本清单去重与 id 大小写**：清单里可能存在同 id 不同 type 的条目（如 `1.20.1` 与 `1.20.1-rc1`） | 列表重复感 / 安装目录重名 | 以 `id` 为唯一键（`Identifiable` 即 `identifier`）；落盘目录名沿用 `MinecraftDirectoryLayout` 的 `safeID` 转义（替换 `/`、`\`） |

---

### 附：交付后的必做自查清单（工程师用）

1. `grep -rn "OAUTH_EXCHANGE_PENDING\|REFRESH_PENDING\|placeholder\|prefix(100)\|Player\\(count" .` → 无结果。
2. `grep -rn "NavigationSplitView\|scrollContentBackground\|\.page\b" --include=*.swift .` → 无结果（iOS 15 兼容）。
3. `grep -rn "accessToken\|refreshToken\|deviceCode" --include=*.swift . | grep -i "log"` → 仅允许变量名，不允许日志输出。
4. `grep -rn "TabView" App/ Features/` → 根视图无 `TabView`。
5. 新文件是否都在 `Core/`、`Features/`、`Tools/` 下（无需改 `project.yml`）。
6. 版本号 `0.4.0` / `45`。
7. 交付说明如实列出「未真机验证」项：微软设备码真实登录、外置服务器 refresh、任意版本下载、三栏真机布局。
