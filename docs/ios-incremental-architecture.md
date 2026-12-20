# FCL-CE iOS 增量架构设计 + 任务分解（功能对齐阶段）

## 1. 文档信息与定位

| 项目 | 内容 |
|---|---|
| 文档版本 | v1.0（增量架构 / 功能对齐落地设计） |
| 日期 | 2026-12-20 |
| 作者 | 高见远（Gao）· 架构师 |
| 指派 | 主理人 齐活林；上游输入：产品经理 许清楚 `docs/ios-feature-parity-prd.md` |
| 状态 | 落地设计（供工程师按批次实现） |
| 范围 | PRD §5.1 的启动器层 **105 项 ✅ 可 Swift 实现功能**（P0+P1）+ 运行时层桥接协议与集成方案框架（标注需真机 spike） |
| 编译基线 | iOS 15.0 / Swift 5.9 / Xcode 15+（含 Xcode 26）；`macos-latest` 上 `xcodegen generate` + `xcodebuild archive` 必须通过 |
| 硬约束 | 洁净室原创；只改 `FCL-iOS/`；不打开/复制/翻译 Android 源码；类型/方法名不与 Android 逐字对应；运行时层不伪装已实现 |
| 许可 | GPL-3.0，保留 FCL-Team 署名，社区非官方版 |

### 1.1 与已有方案的关系（本文档是增量，不推翻 v0.2.6）

| 维度 | `ios-adaptation-plan-v0.2.6.md`（已有方案） | 本文档（增量） |
|---|---|---|
| 定位 | 顶层架构 + 原创边界 + Q1–Q4 决策 + T01–T05 路线 | 把 PRD 的 105 项功能**落到具体文件、接口、批次**，可直接排期实现 |
| 粒度 | 任务级（5 个大任务） | 文件级（每批明确文件清单 + 验收点） |
| 系统版本 | 启动器层 iOS 13+、运行时 14+，**多档矩阵** | **统一收口 iOS 15.0**（主理人 Q6 拍板），删去 iOS 13 双入口与多档降级分支 |
| 运行时 | T03 为主风险任务，计入首版工作量 | **降级为框架 + spike 方案**：本阶段只交付协议/探针/承载/输入模型，真机实现明确列为后续 |
| 任务模型 | T01–T05（含运行时实做） | **Batch A–E**（5 批，可独立编译的增量），运行时只在 Batch E 做框架 |
| 冲突处理 | 若与本文冲突，以本文为准（范围收口、版本统一、运行时边界） | 原创边界、双轨叙事、合规义务、分层规则**完全继承 v0.2.6 §1/§9**，不推翻 |

> **不变量（继承 v0.2.6）**：双轨原创（启动器洁净室 Swift 重写 / 运行时隔离依赖）、`Features → Core → Runtime` 单向依赖、Runtime 是唯一可触碰 Vendor 的层、`FclError` 错误模型、`Paths`+`AtomicFile` 路径与落盘约定、GPL-3.0 署名与非官方声明。

### 1.2 已采纳的 6 项拍板决策（不再询问）

| # | 决策 | 对设计的落地影响 |
|---|---|---|
| D1 | 动态壁纸素材未授权用静态渐变占位，不打包侵权视频 | `ThemeSettings.wallpaperKind` 提供 `.gradient` 占位；不引入任何视频资源文件；S-09 只做框架 + 自绘渐变 |
| D2 | 红石联机中继保留框架，spike 失败降级"仅局域网 + 公告" | `MultiplayerService` 用 `RelayNode` 抽象；`relayMode` 由 spike 结果开关；关于页公告降级状态 |
| D3 | 皮肤 3D 预览算启动器层（SceneKit/Metal 原创） | `Features/Accounts/SkinPreviewView.swift` + `SkinPreviewService`（SceneKit），与游戏运行时无依赖，归入 Batch D |
| D4 | 更新方式改"提示 + 跳转侧载文档"，不做应用内一键更新 | `UpdateCheckService` 只产出提示与文档链接；`T-14` 明确不做；关于页说明 |
| D5 | 关于页列出本阶段不支持项，管理预期 | `AboutView` 增加"本阶段不支持"分组（运行时/自更新/插件/系统手势等） |
| D6 | 最低系统统一 iOS 15.0 | `project.yml`/`Info.plist` 已为 15.0；全项目禁用 iOS 16+ API，删除 iOS 13 双入口与多档降级分支 |

---

## 2. 实现方案总览

### 2.1 分层架构（`Features / Core / Runtime / Vendor`）

```
┌──────────────────────────────────────────────────────────────┐
│ Features/  SwiftUI View + ViewModel（13 功能域，105 项落点）     │  ← L1 100% 原创
│  Launch Versions Download Manage Accounts Multiplayer Controls │
│  Settings（含 About/主题/渲染器/文件管理）                       │
├──────────────────────────────────────────────────────────────┤
│ Core/  Models（Codable schema） / Stores（JSON 原子持久化）      │  ← L1 100% 原创
│        Services（版本/下载/依赖/认证/联机/诊断/编解码）           │
│        Utils（Paths/AtomicFile/Hashing/Logging/Archive/...）    │
├──────────────────────────────────────────────────────────────┤
│ Runtime/  协议与框架：RuntimeBridging / JitManager /            │  ← 本阶段只做框架
│           MetalSurface / InputBridge / KeycodeMap /            │     （真机 spike 后续）
│           RendererPolicy / RuntimeCapability                   │
├──────────────────────────────────────────────────────────────┤
│ Runtime/Vendor/  JRE / GL4ES / MoltenVK / SDL / OpenALSoft     │  ← 第三方隔离；本阶段仅规范骨架
│                  （每组件 LICENSE/VERSION/SOURCE_URL/NOTICE）   │    无实际二进制
└──────────────────────────────────────────────────────────────┘
```

**依赖方向（单向、编译期不越界）**：`Features → Core → Runtime → Vendor`。Features/Core 禁止 import Vendor；Runtime 通过 `RuntimeBridging` 协议向上暴露能力，UI 层只认协议不认实现。

### 2.2 技术选型（系统框架优先，零远程依赖）

| 能力 | 选型 | 理由 |
|---|---|---|
| UI | SwiftUI + UIKit 互操作 | iOS 15 一等公民；触控布局编辑器用 UIKit 手势补齐；避免 KMP 污染原创边界 |
| 响应式 | Combine + `async/await` + `AsyncStream` | 现有骨架已用；进度/日志流统一 |
| 持久化 | JSON + `AtomicFile`（`.tmp` 再 rename） | 不用 SwiftData（iOS 17+，违反 D6）；跨 15/26 编译稳定 |
| 摘要校验 | `CryptoKit.Insecure.SHA1` | 已在 `Hashing.swift`；资源完整性校验非安全用途 |
| 网络 | `URLSession`（下载/清单）+ `Network.framework`（节点测速） | 纯系统框架，无 SPM/CocoaPods 依赖 |
| 认证 | `AuthenticationServices.ASWebAuthenticationSession` | 微软 OAuth 设备码/授权码标准路径 |
| 皮肤预览 | `SceneKit`（D3 决策） | 与游戏 Metal 运行时解耦，独立原创渲染 |
| 压缩解包 | `Compression.framework`（zlib/deflate）+ 自研最小 ZIP 目录解析 | iOS 15 自带，**不引入 ZIPFoundation 等远程依赖** |
| 联机探测 | `Network.framework`（NWConnection） | Node TCP 测速；隧道引擎仅框架 |
| 日志 | `os.log` + 落盘双通道 | 现有骨架已用 |

> **为什么这样切分**：① 按 v0.2.6 双轨原创边界，把"可编译验证的启动器"与"需真机的运行时"物理隔离，避免工程师把运行时 TODO 误报为已交付；② 按 PRD 13 域切 Features 子目录，105 项功能有唯一落点，便于验收核对；③ 数据/服务/视图三层分离，每个 Batch 都能独立编译且不依赖后续批次；④ 复用现有 7 个骨架视图与 Core 层 24 个文件，**扩而不推倒**。

### 2.3 本次交付 vs 后续（务实优先级）

| 批次 | 本次交付必须 | 可后续（明确标注） |
|---|---|---|
| A 数据层 | 全部模型/Store/Utils 扩展（105 项的数据底座） | — |
| B 版本与下载 | P0：V-01~V-05/V-07~V-09/V-12、D-01~D-05 | P1：V-13、D-06~D-13（镜像择优/测速/聚合搜索） |
| C 管理域 | P0：M-01/M-04、R-01/R-02、SH-01/SH-02 | P1：M-02~M-09/M-11/M-12、W-02~W-07、B-01~B-04、P-04/P-05、SH-05~SH-08 |
| D 账户联机设置工具启动 | P0：L-05/L-06/L-11/L-12、A-01~A-04/A-08/A-09、N-03/N-04/N-06/N-08/N-10、T-01、S-01/S-16 | P1：L-02~L-04/L-07~L-10、A-05~A-07、N-01、S-02/S-04~S-09/S-11/S-13/S-14/S-21、T-02~T-05/T-11 |
| E 运行时框架与合规 | 全部协议框架 + 合规文档 | 真机 spike（JVM/Metal/JIT/输入/中继）后续；5 项 ❌ 功能不做 |

> 口径：**"本次交付必须"= P0 全集 + 数据底座 + 合规**；P1 项按批次顺延但仍在本阶段框架内，工程师可按 P0 先跑通闭环再补 P1。

---

## 3. 完整文件清单

> 图例：**[改]** = 在现有骨架上扩展（保留现有符号名，增量加字段/方法）；**[新]** = 新增文件。所有路径相对 `FCL-iOS/`。按功能域组织，与 §2.1 分层一致。

### 3.1 App 层（入口与装配）

| 文件 | 状态 | 职责 |
|---|---|---|
| `App/FCLApp.swift` | [改] | `@main` 入口；`AppBootstrap` 增加服务装配（持有 ConfigStore/ProfileStore/AccountStore 共享实例注入环境）；保持 iOS 15 SwiftUI App 生命周期 |
| `App/ContentView.swift` | [改] | 根 TabView 由 6 页扩为 8 页（加"联机""工具"），注入共享 Store；删除 iOS 13 兼容分支 |
| `App/AppContainer.swift` | [新] | 依赖装配容器：集中构造 Store/Service 单例并注入 `.environmentObject`，避免各 View 各自 `StateObject` 造成状态不同步 |
| `App/Info.plist` | [改] | 增加 OAuth callback URL Scheme（`fclce://auth`）、文档类型（`.zip/.jar/.litematic/.schem/.nbt` 导入）、`UIFileSharingEnabled`；MinimumOSVersion 保持 15.0 |

### 3.2 Core/Models（Codable schema，独立设计）

| 文件 | 状态 | 职责 / 覆盖功能 |
|---|---|---|
| `Core/Models/LauncherProfile.swift` | [改] | 实例配置；增 `isFavorite`、`lastLaunchedAt`、`rendererOverride`（V-01/V-11、SH-08） |
| `Core/Models/GameVersionMeta.swift` | [改] | 版本元数据；增 `libraryEntries`（含路径/校验）、`assetIndexUrl`（V-07） |
| `Core/Models/ModInfo.swift` | [改] | 模组元数据；增 `displayNameLocalized`、`emojiTag`、`isFavorite`、`fileSize`（M-02/M-03/M-14） |
| `Core/Models/WorldInfo.swift` | [改] | 世界元数据；增 `backupCount`、`isSnapshotPending`（W-05/W-06） |
| `Core/Models/Blueprint.swift` | [改] | 蓝图元数据；增 `formatTag`（litematic/schematic/schem/nbt）、`isFavorite`（B-02/B-05） |
| `Core/Models/Account.swift` | [改] | 账户；增 `skinModel`(steve/alex)、`capeHash`、`authServerName`（A-03/A-05/A-07） |
| `Core/Models/LaunchOptions.swift` | [改] | 启动参数；增 `resolution`、`fullscreen`、`jvmTuningPreset`（V-12/S-11） |
| `Core/Models/TouchLayout.swift` | [改] | 触控布局 schema；增 `schemaVersion`、`sprintOnSwipe`（T-04/T-05/T-06） |
| `Core/Models/FclError.swift` | [改] | 统一错误模型；增 `isUserCancellable`、`recoverSuggestion`（D-10/N-06） |
| `Core/Models/AppConfiguration.swift` | [新] | 从 ConfigStore.swift 抽出配置模型；扩主题/源/并发/智能托管/语言（S-04~S-14） |
| `Core/Models/DownloadTask.swift` | [新] | 下载任务实体：URL 候选、断点偏移、SHA1、重试数、来源标签（D-02/D-03/D-06/D-10） |
| `Core/Models/DownloadSource.swift` | [新] | 下载源配置与候选解析结果（官方/镜像/BMCL/默认，D-03/D-05/D-14） |
| `Core/Models/ResourcePack.swift` | [新] | 资源包元数据（R-01~R-04） |
| `Core/Models/ShaderPack.swift` | [新] | 光影包元数据（SH-01~SH-03） |
| `Core/Models/ModpackManifest.swift` | [新] | 整合包清单与指纹（CF/Modrinth/MultiMC，P-01~P-06） |
| `Core/Models/ModPreset.swift` | [新] | 模组方案（启用集合 + 还原点，M-08） |
| `Core/Models/AuthServer.swift` | [新] | 外置认证服务器（地址/名称/预设标记，A-03/N-10） |
| `Core/Models/RelayNode.swift` | [新] | 联机节点（官方/种子/自定义、延迟、可用标记，N-03/N-04/N-07） |
| `Core/Models/MultiplayerSession.swift` | [新] | 联机会话（局域网/中继、账户关联、状态，N-02/N-05/N-10） |
| `Core/Models/DiagnosisRule.swift` | [新] | 诊断规则（正则特征 + 人话结论 + 修复建议，L-06/W-07/N-06） |
| `Core/Models/LaunchSnapshot.swift` | [新] | 稳定配置快照（配置 Data + 渲染标签 + 时间，L-08/M-08 还原点） |
| `Core/Models/ThemeSettings.swift` | [新] | 主题色/透明度/动画速度/背景图/壁纸类型/UI 缩放（S-05~S-09） |
| `Core/Models/JavaRuntime.swift` | [新] | Java 运行时档案（主版本/位数/路径，V-13） |

### 3.3 Core/Stores（JSON 原子持久化）

| 文件 | 状态 | 职责 / 覆盖功能 |
|---|---|---|
| `Core/Stores/ProfileStore.swift` | [改] | 增收藏置顶、会话级快照缓存（V-01/V-11/V-15） |
| `Core/Stores/ConfigStore.swift` | [改] | 模型抽到 AppConfiguration；增主题/源/并发/托管开关读写（S-04~S-14） |
| `Core/Stores/ModStore.swift` | [改] | 增物理 `.disabled` 重命名、方案切换、清单导出（M-01/M-08/M-09） |
| `Core/Stores/WorldStore.swift` | [改] | 增 zip 解包落 saves、备份/还原、快照标记（W-02~W-06） |
| `Core/Stores/BlueprintStore.swift` | [改] | 增后缀识别、zip 解包移除容器（B-01~B-04） |
| `Core/Stores/LayoutStore.swift` | [改] | 分享码迁至独立 Codec；增布局 CRUD/排序/组显隐（T-02） |
| `Core/Stores/AccountStore.swift` | [新] | 账户持久化；token 走 Keychain 封装（A-01/A-09） |
| `Core/Stores/AuthServerStore.swift` | [新] | 外置服务器增删（A-03） |
| `Core/Stores/ResourcePackStore.swift` | [新] | 资源包扫描/索引（R-01~R-03） |
| `Core/Stores/ShaderPackStore.swift` | [新] | 光影包扫描/索引（SH-01~SH-03） |
| `Core/Stores/ModpackStore.swift` | [新] | 整合包索引与安装状态（P-01~P-05） |
| `Core/Stores/DownloadTaskStore.swift` | [新] | 下载任务面板持久化与恢复（D-11/T-11） |
| `Core/Stores/ModPresetStore.swift` | [新] | 模组方案持久化（M-08） |
| `Core/Stores/LaunchSnapshotStore.swift` | [新] | 快照保存/回退（L-08） |
| `Core/Stores/ThemeStore.swift` | [新] | 主题设置读写 + 取色算法（S-06/S-08/S-09） |
| `Core/Stores/RelayNodeStore.swift` | [新] | 节点列表（预设 + 自定义，N-03/N-08） |
| `Core/Stores/MultiplayerSessionStore.swift` | [新] | 会话状态持久化（N-02/N-10） |

### 3.4 Core/Services（无 UI 依赖，可单测）

| 文件 | 状态 | 职责 / 覆盖功能 |
|---|---|---|
| `Core/Services/VersionRepository.swift` | [改] | 版本链解析 + 资源就绪 + 安装前预检（V-07/V-08） |
| `Core/Services/DownloadService.swift` | [改] | 下载引擎：断点续传、SHA1、并发队列、取消、实时进度流（D-02/D-10/D-11） |
| `Core/Services/ManifestParser.swift` | [改] | 清单/元数据解析：版本、模组、整合包、资源包字段（V-03/P-01） |
| `Core/Services/LaunchService.swift` | [改] | 命令拼装 + options.txt 生成 + 降级判定；本阶段只预览不执行（L-01/L-12） |
| `Core/Services/DiagnosticsService.swift` | [改] | 日志流式索引 + 行偏移、诊断包导出、规则命中（L-05/L-06/L-09/L-10） |
| `Core/Services/VersionInstallService.swift` | [新] | 版本安装编排（清单→依赖→库→资源→注册，V-03/V-07/V-09） |
| `Core/Services/LoaderInstallService.swift` | [新] | Forge/Fabric/NeoForge/Quilt/LiteLoader/OptiFine 安装协议分支（V-04/V-05/V-06） |
| `Core/Services/JavaRecommendationService.swift` | [新] | 按版本 Java 要求与本机档案算推荐（V-13） |
| `Core/Services/DownloadMirrorService.swift` | [新] | 候选 URL + 回退 + 重试 + 测速缓存 TTL（D-03/D-05/D-06/D-07/D-08） |
| `Core/Services/SourceCatalogService.swift` | [新] | 8 标签目录聚合、搜索、分类、收藏（D-01/D-12/D-13） |
| `Core/Services/UpdateCheckService.swift` | [新] | `version_map` 检查 + 侧载提示/文档跳转（D-04/S-01/T-13） |
| `Core/Services/InstallPreflightService.swift` | [新] | 写入前空间/权限/文件状态预检（V-08） |
| `Core/Services/DependencyResolver.swift` | [新] | 模组依赖图 + 冲突判定 + 自动补全计划（M-04~M-07/M-11/M-12） |
| `Core/Services/ModTranslationService.swift` | [新] | 内置双语词表离线翻译（M-03） |
| `Core/Services/WorldBackupService.swift` | [新] | 世界 zip 备份/保留 N 份/还原/快照（W-02~W-06） |
| `Core/Services/ModpackService.swift` | [新] | 整合包安装/导出/更新指纹/P-06 MultiMC（P-03~P-06） |
| `Core/Services/AuthService.swift` | [新] | 微软 OAuth（ASWebAuthenticationSession）+ 离线账户 + 令牌刷新（A-01/A-02/A-04） |
| `Core/Services/YggdrasilAuthService.swift` | [新] | 外置登录：authlib-injector/Yggdrasil 认证、角色选择、令牌刷新（A-03/A-04/N-10） |
| `Core/Services/MultiplayerService.swift` | [新] | 节点探测/测速排序、局域网开房、隧道启停、人话诊断（N-01~N-09，隧道需 spike） |
| `Core/Services/DiagnosticsRuleService.swift` | [新] | 规则库加载与匹配（崩溃/存档/联机，L-06/W-07/N-06/SH-05） |
| `Core/Services/LayoutShareCodec.swift` | [新] | 分享码 GZIP+URL 安全字符编码、FCLCE1→2 兼容、FCL↔ZL 转换（T-04/T-05） |
| `Core/Services/SkinPreviewService.swift` | [新] | 皮肤/披风纹理加载与 Steve/Alex 模型判定（A-05~A-07，SceneKit） |
| `Core/Services/FeedbackBundleService.swift` | [新] | 反馈包聚合脱敏 + 系统分享（L-09/S-02） |

### 3.5 Core/Utils（横切工具）

| 文件 | 状态 | 职责 |
|---|---|---|
| `Core/Utils/Paths.swift` | [改] | 增资源包/光影/整合包/备份/快照/主题目录常量；禁止硬编码 |
| `Core/Utils/AtomicFile.swift` | [改] | 增原子追加（日志）、目录原子替换（解包落盘） |
| `Core/Utils/Hashing.swift` | [改] | 增 SHA-256（T-13 构建哈希）、文件流式校验 |
| `Core/Utils/Logging.swift` | [改] | 增结构化字段与脱敏钩子（凭据不落盘） |
| `Core/Utils/ArchiveService.swift` | [新] | 基于 Compression.framework 的最小 ZIP 解包/打包（世界/蓝图/整合包） |
| `Core/Utils/DateFormatting.swift` | [新] | 统一 ISO 8601 编解码（落盘）与本地化展示（UI） |
| `Core/Utils/Redaction.swift` | [新] | 令牌/邮箱/设备标识脱敏（L-09/S-02/A-09） |

### 3.6 Features（13 功能域视图）

| 文件 | 状态 | 职责 / 覆盖功能 |
|---|---|---|
| **Launch** | | |
| `Features/Launch/LaunchView.swift` | [改] | 启动卡片、实例/账户校验、引导触发（L-03/L-12） |
| `Features/Launch/RuntimePlaceholderView.swift` | [改] | 仅启动器模式降级页 + JIT 引导链接（L-12/D-04/S-01） |
| `Features/Launch/LaunchProgressOverlay.swift` | [新] | 启动进度遮罩，订阅进度流（L-04） |
| `Features/Launch/FirstRunGuideView.swift` | [新] | 三步首启引导（选版本→渲染器→首启，L-02） |
| `Features/Launch/CrashDiagnosisView.swift` | [新] | 长日志虚拟滚动 + 诊断结论 + 一键修复/回退/导出（L-05~L-10） |
| `Features/Launch/AnnouncementView.swift` | [新] | 固定非官方声明公告（L-11） |
| **Versions** | | |
| `Features/Versions/VersionListView.swift` | [改] | 搜索/筛选/收藏置顶/分类指示 + CRUD（V-01/V-02/V-11） |
| `Features/Versions/VersionInstallView.swift` | [新] | 版本安装器 + 加载器选择（V-03~V-06） |
| `Features/Versions/VersionSettingsView.swift` | [新] | Java/内存/目录/分辨率设置（V-12~V-14） |
| `Features/Versions/VersionDetailView.swift` | [新] | 版本详情 + 快速切换（V-10/V-11） |
| **Download** | | |
| `Features/Download/DownloadHomeView.swift` | [改] | 8 标签容器 + 共享下载页模型（D-01） |
| `Features/Download/SharedCatalogView.swift` | [新] | 各标签复用目录/搜索/收藏（D-12/D-13） |
| `Features/Download/DownloadTaskPanelView.swift` | [新] | 全局任务面板、实时速度、取消（D-10/D-11/T-11） |
| **Manage** | | |
| `Features/Manage/ManageHomeView.swift` | [改] | 管理入口扩为模组/世界/蓝图/资源包/光影/整合包六类 |
| `Features/Manage/ModListView.swift` | [新] | 模组列表/扫描/排序/筛选 + 导入快检（M-01/M-11/M-13） |
| `Features/Manage/ModInfoView.swift` | [新] | 模组详情 + 复选框 + 简介翻译切换（M-02/M-03） |
| `Features/Manage/ModDependencyView.swift` | [新] | 依赖图谱/冲突建议/自动补全/方案切换（M-04~M-09/M-12） |
| `Features/Manage/WorldListView.swift` | [新] | 世界列表/详情/导入导出/备份（W-01~W-07） |
| `Features/Manage/BlueprintListView.swift` | [新] | 蓝图管理/后缀识别/解包/收藏（B-01~B-05） |
| `Features/Manage/ResourcePackListView.swift` | [新] | 资源包管理/多文件导入（R-01~R-04） |
| `Features/Manage/ShaderPackListView.swift` | [新] | 光影包管理（SH-01~SH-03） |
| `Features/Manage/ModpackListView.swift` | [新] | 整合包导入/安装/导出/更新/P-06（P-01~P-07） |
| **Accounts** | | |
| `Features/Accounts/AccountListView.swift` | [改] | 账户列表 + 类型标识 + 选中（A-01~A-04） |
| `Features/Accounts/MicrosoftLoginView.swift` | [新] | 微软 OAuth 登录（进度/取消，A-02） |
| `Features/Accounts/ExternalLoginView.swift` | [新] | 外置登录角色选择/令牌刷新（A-03/A-04） |
| `Features/Accounts/AuthServerListView.swift` | [新] | 外置服务器增删（A-03） |
| `Features/Accounts/SkinPreviewView.swift` | [新] | SceneKit 3D 皮肤预览 + 披风预览（A-05~A-07，D3 决策） |
| `Features/Accounts/OfflineNoticeView.swift` | [新] | 离线账户一次性合规提示（A-08） |
| **Multiplayer** | | |
| `Features/Multiplayer/MultiplayerHomeView.swift` | [新] | 联机教程入口 + 会话选择（N-01/N-02） |
| `Features/Multiplayer/RelayNodeListView.swift` | [新] | 节点列表/测速排序/自定义地址（N-03/N-04/N-07/N-08） |
| `Features/Multiplayer/RoomListView.swift` | [新] | 开房/加入 + 隧道启停 + 地址复制（N-02/N-05/N-09） |
| `Features/Multiplayer/MultiplayerDiagnosisView.swift` | [新] | 失败人话化诊断 + 日志分享（N-06） |
| **Controls** | | |
| `Features/Controls/TouchLayoutEditorView.swift` | [新] | 触控布局编辑器（摇杆/按钮/方向控件，T-01/T-06/T-09） |
| `Features/Controls/ControlPaletteView.swift` | [新] | 控件仓库下载/上传/截图 + 布局管理（T-02/T-03） |
| `Features/Controls/LayoutShareView.swift` | [新] | 分享码复制/长按 + FCL↔ZL 转换 UI（T-04/T-05） |
| **Settings** | | |
| `Features/Settings/SettingsView.swift` | [改] | 设置分组容器，接入全部开关（S-02~S-15/S-21/S-22） |
| `Features/Settings/AboutView.swift` | [改] | 合规面板 + 构建哈希 + 官方地址 + **本阶段不支持项**（S-16/T-13/D5） |
| `Features/Settings/RendererSettingsView.swift` | [新] | 渲染器选择/兼容提示/设备推荐/托管/每版本覆盖（SH-04~SH-11） |
| `Features/Settings/ThemeSettingsView.swift` | [新] | 主题色/透明度/动画/背景/壁纸占位/缩放（S-05~S-09） |
| `Features/Settings/UpdateNoticeView.swift` | [新] | 更新提示 + 侧载文档跳转（S-01/D-04/T-14，D4 决策） |
| `Features/Settings/FileBrowserView.swift` | [新] | 沙盒文件浏览 + 隐藏目录（S-21/S-22） |
| `Features/Settings/DiagnosticsExportView.swift` | [新] | 日志导出/缓存清理（S-02/S-03） |

### 3.7 Runtime（协议框架，本阶段不实做）

| 文件 | 状态 | 职责 / 覆盖功能 |
|---|---|---|
| `Runtime/RuntimeBridge.swift` | [改] | `RuntimeBridging` 协议扩展 `capability()`；占位实现保持 `.notIntegrated`（L-01/L-12） |
| `Runtime/JitManager.swift` | [改] | 探测模型细化；`probe()` 保持降级返回，真机探测标 TODO（L-12） |
| `Runtime/MetalSurface.swift` | [改] | 承载视图 + `attachRenderer` 协议占位；不创建 Metal 资源（SH-04 执行侧） |
| `Runtime/InputBridge.swift` | [改] | `InputEvent` 扩手柄/陀螺仪；`send` 仅记录（T-07/T-08 执行侧） |
| `Runtime/RuntimeCapability.swift` | [新] | 运行时能力快照（jit/graphics/input/relay 四位），供降级判定（L-12/D2） |
| `Runtime/KeycodeMap.swift` | [新] | 自研键码映射表（MC/GLFW 公开规范），仅数据（T-08 框架） |
| `Runtime/RendererPolicy.swift` | [新] | 渲染后端选择策略（原创），按能力/模组给推荐（SH-04~SH-11 策略侧） |
| `Runtime/GameSurfaceHostingView.swift` | [新] | `UIViewRepresentable` 桥接 MetalSurface 到 SwiftUI（框架） |

### 3.8 Resources / Docs / 工程配置

| 文件 | 状态 | 职责 |
|---|---|---|
| `Resources/Assets.xcassets` | [改] | 主题色/图标/占位渐变色板（无侵权素材，D1） |
| `Resources/Localizations/zh-Hans/Localizable.strings` | [新] | 简体中文文案（S-04） |
| `Resources/Localizations/en/Localizable.strings` | [新] | 英文文案（S-04） |
| `Resources/Rules/diagnosis_rules.json` | [新] | 崩溃/存档/联机诊断规则（L-06/W-07/N-06） |
| `Resources/Rules/renderer_compat.json` | [新] | 渲染器兼容提示规则（SH-05） |
| `Resources/Disclaimers/NON_OFFICIAL.md` | [新] | 非官方声明正文（L-11/S-16） |
| `Resources/Disclaimers/OFFICIAL_LINK.txt` | [新] | 官方地址常量（合规） |
| `Runtime/Vendor/{JRE,GL4ES,MoltenVK,SDL,OpenALSoft}/README.md` | [新] | 组件占位说明（选 spike 后补实际二进制） |
| `Runtime/Vendor/{...}/VERSION` / `SOURCE_URL` / `NOTICE` | [新] | 许可证四件套骨架（合规，不含 LICENSE 正文直到选型确定） |
| `docs/THIRD_PARTY_NOTICES.md` | [改] | 登记运行时组件（选型后）；当前声明无第三方依赖 |
| `docs/BUILD_IPA.md` | [改] | 更新支持系统为统一 iOS 15、侧载/JIT 说明 |
| `docs/DISTRIBUTION.md` | [新] | 侧载/重签/更新提示流程（D4） |
| `docs/MIGRATION_FROM_FCLCE.md` | [新] | "参考而非复制"迁移口径（原创边界） |
| `FCL-iOS-CONTRIBUTING.md` | [改] | 收口 iOS 15 基线、删除 iOS 13 分支表述 |
| `project.yml` | [改] | 注册多语言/规则/声明为 resources；工程配置维持 iOS 15 |
| `.github/workflows/build-ios.yml` | [改] | 无需结构变更，仅注释同步（保持编译稳定） |

### 3.9 功能项 → 文件落点速查（105 项覆盖核对）

| 功能域 | 核心落点文件 | 覆盖项数（P0+P1 ✅） |
|---|---|---|
| 启动 Launch | LaunchView / CrashDiagnosisView / LaunchService / DiagnosticsService / AnnouncementView | 11 |
| 版本 Versions | VersionListView / VersionInstallView / LoaderInstallService / VersionRepository | 10（P0+P1） |
| 下载 Download | DownloadHomeView / DownloadService / DownloadMirrorService / DownloadTaskPanelView | 13（P0+P1） |
| 模组 Mods | ModListView / ModDependencyView / DependencyResolver / ModStore | 11（P0+P1） |
| 世界 Worlds | WorldListView / WorldBackupService / ArchiveService / WorldStore | 7（P0+P1） |
| 蓝图 Blueprints | BlueprintListView / BlueprintStore / ArchiveService | 4（P1） |
| 资源包 Resource Packs | ResourcePackListView / ResourcePackStore | 3（P0+P1） |
| 光影 Shaders（启动器侧） | ShaderPackListView / RendererSettingsView / RendererPolicy | 7（P0+P1 ✅ 部分） |
| 整合包 Modpacks | ModpackListView / ModpackService / ManifestParser | 5（P0+P1） |
| 账户 Accounts | AccountListView / AuthService / YggdrasilAuthService / SkinPreviewView | 9 |
| 设置 Settings（启动器侧） | SettingsView / AboutView / ThemeSettingsView / UpdateCheckService | 12（P0+P1 ✅） |
| 联机 Multiplayer（配置侧） | MultiplayerHomeView / RelayNodeListView / MultiplayerService | 6（P0+P1 ✅/⚠️ 配置侧） |
| 工具 Tools（启动器侧） | TouchLayoutEditorView / LayoutShareCodec / DiagnosticsService | 7（P0+P1 ✅） |

> 合计口径以 PRD §4 为准（105 = 131 ✅ 中的 P0+P1 可 Swift 部分，扣除运行时执行项）。上表为落点核对，不重复计数。

---

## 4. 数据结构与接口

### 4.1 核心类图（Mermaid classDiagram）

```mermaid
classDiagram
direction LR

class LauncherProfile {
  +String identifier
  +String title
  +String minecraftVersion
  +LoaderFlavor loader
  +String directoryName
  +Date createdAt
  +Bool isFavorite
  +RendererChoice rendererOverride
  +runDirectory() URL
}
class GameVersionMeta {
  +String identifier
  +String releaseChannel
  +Date publishedAt
  +[LibraryEntry] libraryEntries
  +String entryClassName
  +String assetIndexId
  +String parentVersionId
}
class ModInfo {
  +String identifier
  +String displayName
  +String displayNameLocalized
  +String versionLabel
  +String targetMinecraft
  +[String] requiredBy
  +[String] conflictingWith
  +Bool isActive
  +Bool isFavorite
}
class WorldInfo {
  +String identifier
  +String worldName
  +String folderName
  +Int64 byteSize
  +Int backupCount
  +Bool snapshotPending
}
class Blueprint {
  +String identifier
  +String displayName
  +String formatTag
  +Date importedAt
  +Bool isFavorite
}
class TouchLayout {
  +String identifier
  +String layoutName
  +Int schemaVersion
  +[ButtonSpec] buttons
  +[DirectionPadSpec] directionPads
  +Bool sprintOnSwipe
  +serialized() Data
  +deserialize(Data) TouchLayout
}
class Account {
  +String identifier
  +String playerName
  +AccountKind kind
  +String accessToken
  +Date tokenExpiresAt
  +String authServer
  +String skinModel
  +tokenIsExpired() Bool
}
class LaunchOptions {
  +String runtimeTag
  +[String] extraJvmArguments
  +Int heapMinimumMB
  +Int heapMaximumMB
  +RendererChoice renderer
  +Int resolution
  +Bool wantsJit
}
class AppConfiguration {
  +String activeProfileIdentifier
  +String activeAccountIdentifier
  +LaunchOptions launchOptions
  +ThemeSettings theme
  +String preferredLanguageTag
  +DownloadSource downloadSource
  +Int downloadThreads
  +SmartAssist smartAssist
}
class DownloadTask {
  +String identifier
  +String displayName
  +[URL] candidateLocations
  +URL destination
  +String expectedSha1
  +Int64 resumeOffset
  +Int retryCount
  +DownloadState state
}
class RelayNode {
  +String identifier
  +String host
  +Int port
  +NodeKind kind
  +Int latencyMs
  +Bool isAvailable
}
class MultiplayerSession {
  +String identifier
  +SessionMode mode
  +String serverAddress
  +String accountIdentifier
  +SessionState state
}
class DiagnosisRule {
  +String identifier
  +String pattern
  +String conclusion
  +String remedy
  +RuleCategory category
}
class LaunchSnapshot {
  +String identifier
  +String profileIdentifier
  +Date capturedAt
  +Data configurationBlob
  +String rendererTag
}

class StoreProtocol {
  <<protocol>>
  +list() [Identifiable]
  +save(item) Void
  +remove(id) Void
}
class ProfileStore {
  +list() [LauncherProfile]
  +save(LauncherProfile)
  +toggleFavorite(id)
  +delete(id)
}
class ConfigStore {
  +configuration AppConfiguration
  +save(AppConfiguration)
  +observe() AsyncStream
}
class AccountStore {
  +list() [Account]
  +upsert(Account)
  +tokenFor(id) String
}
class ModStore {
  +list(profileId) [ModInfo]
  +apply(profileId, changes)
  +exportManifest(profileId) String
}
class WorldStore {
  +list(profileId) [WorldInfo]
  +importWorld(URL) Result
  +backup(id) Result
}
class BlueprintStore {
  +list(profileId) [Blueprint]
  +importBlueprint(URL) Result
}
class RelayNodeStore {
  +list() [RelayNode]
  +addCustom(RelayNode)
  +updateLatency(id, value)
}

class VersionInstallService {
  +install(manifestId, progress) Result
  +installLoader(flavor, versionId) Result
}
class LoaderInstallService {
  +apply(flavor, versionId) Result
  +selectEndpoint(versionId) URL
}
class DownloadService {
  +fetchCatalog(filter) Result
  +enqueue(tasks) Void
  +cancel(id) Void
  +progressStream() AsyncStream
}
class DownloadMirrorService {
  +candidates(for) [URL]
  +selectFastest(set) URL
  +cacheResult(host, speed)
}
class DependencyResolver {
  +resolve(modId, profile) ResolutionPlan
  +detectConflicts(mods) [Conflict]
}
class AuthService {
  +addOffline(name) Account
  +microsoftLogin() Result
  +refresh(Account) Result
}
class YggdrasilAuthService {
  +authenticate(server, user, pass) Result
  +selectCharacter(id) Account
  +refresh(Account) Result
}
class MultiplayerService {
  +probeNodes() AsyncStream
  +openLAN(session) Result
  +joinLAN(session) Result
  +startTunnel(node) Result
  +diagnose(logLine) String
}
class LaunchService {
  +buildCommand(profile, options, token) [String]
  +launch(profileId) Result
  +writeOptions(profile) Result
}
class DiagnosticsService {
  +streamIndexedLines(channel) AsyncStream
  +exportCrashBundle() URL
  +matchRules(lines) [DiagnosisRule]
}
class LayoutShareCodec {
  +encode(layout) String
  +decode(code) Result
  +toZL(layout) TouchLayout
  +fromZL(layout) TouchLayout
}
class SkinPreviewService {
  +loadTexture(url) Result
  +modelKind(for) String
}
class ArchiveService {
  +unpack(zip, to) Result
  +pack(directory, to) Result
}
class RuntimeBridging {
  <<protocol>>
  +start(command, environment) Result
  +stop() Void
  +status() RuntimeStatus
  +capability() RuntimeCapability
}
class RuntimeBridge
class JitManager
class RendererPolicy
class RuntimeCapability {
  +Bool jit
  +Bool graphics
  +Bool input
  +Bool relay
  +isLauncherOnly() Bool
}

StoreProtocol <|.. ProfileStore
StoreProtocol <|.. ConfigStore
StoreProtocol <|.. AccountStore
StoreProtocol <|.. ModStore
StoreProtocol <|.. WorldStore
StoreProtocol <|.. BlueprintStore
StoreProtocol <|.. RelayNodeStore

ProfileStore "1" --> "*" LauncherProfile : 管理
ConfigStore "1" --> "1" AppConfiguration : 持久化
AppConfiguration "1" --> "1" LaunchOptions : 包含
AppConfiguration "1" --> "1" ThemeSettings : 包含
AccountStore "1" --> "*" Account : 管理
ModStore "1" --> "*" ModInfo : 管理
WorldStore "1" --> "*" WorldInfo : 管理
BlueprintStore "1" --> "*" Blueprint : 管理
RelayNodeStore "1" --> "*" RelayNode : 管理
LauncherProfile "1" --> "1" LaunchOptions : 使用
LauncherProfile "1" --> "1" TouchLayout : 绑定

VersionInstallService ..> LoaderInstallService : 调用
VersionInstallService ..> DownloadService : 下载
VersionInstallService ..> DownloadMirrorService : 选源
DownloadService "1" --> "*" DownloadTask : 队列
DownloadService ..> ArchiveService : 解包
DependencyResolver ..> ModInfo : 分析
AuthService ..> Account : 产出
YggdrasilAuthService ..> Account : 产出
MultiplayerService "1" --> "*" MultiplayerSession : 管理
MultiplayerService ..> RelayNode : 探测
MultiplayerService ..> Account : 凭据联动
LaunchService ..> VersionInstallService : 解析版本
LaunchService ..> AccountStore : 取令牌
LaunchService ..> RuntimeBridging : 调用
LaunchService ..> DiagnosticsService : 日志
DiagnosticsService "1" --> "*" DiagnosisRule : 匹配
DiagnosticsService ..> LaunchSnapshot : 回退
LayoutShareCodec ..> TouchLayout : 编解码
SkinPreviewService ..> Account : 皮肤
RuntimeBridging <|.. RuntimeBridge
RuntimeBridge *-- JitManager
RuntimeBridge *-- RendererPolicy
RuntimeBridge ..> RuntimeCapability : 产出
```

### 4.2 Store 协议与 Service 接口约定

| 接口 | 关键方法 | 约定 |
|---|---|---|
| `StoreProtocol` | `list() / save(_:) / remove(_:)` | 所有 Store 遵循；返回同步内存态，持久化失败抛 `FclError` |
| `VersionInstallService` | `install(manifestId:progress:) -> Result<LauncherProfile, FclError>` | 进度经 `AsyncStream<InstallProgress>`；原子落盘由 AtomicFile 保证 |
| `DownloadService` | `fetchCatalog / enqueue / cancel / progressStream` | 全 `async`；每个 TaskItem 带候选 URL 与 SHA1；取消即断连 |
| `DownloadMirrorService` | `candidates(for:) -> [URL]` | 候选有序回退；测速结果按 host 集合缓存 TTL 10min |
| `DependencyResolver` | `resolve(modId:profile:) -> ResolutionPlan` | 纯函数式，不触 UI；输出"需补装/需禁用/可保留"三清单 |
| `AuthService` / `YggdrasilAuthService` | `microsoftLogin / authenticate / refresh` | token 仅存本地 Keychain；外置服务器地址来自 AuthServerStore |
| `MultiplayerService` | `probeNodes / openLAN / joinLAN / startTunnel` | 中继相关方法返回"需 spike"占位，UI 展示降级公告 |
| `LaunchService` | `buildCommand / launch` | 本阶段 `launch` 恒返回 `.runtimeNotIntegrated` 或 JIT 引导，不执行命令 |
| `RuntimeBridging` | `start / stop / status / capability` | Features/Core 仅依赖此协议；实现可替换而不改上层 |

---

## 5. 关键流程时序图

### 5.1 版本安装（V-03/V-04/V-07/V-09）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant VI as VersionInstallView
    participant VIS as VersionInstallService
    participant DS as DownloadService
    participant DMS as DownloadMirrorService
    participant MP as ManifestParser
    participant LIS as LoaderInstallService
    participant VR as VersionRepository
    participant AF as AtomicFile
    participant PS as ProfileStore

    U->>VI: 选版本 + 加载器, 确认安装
    VI->>VIS: install(manifestId, progress)
    VIS->>DMS: candidates(for: 官方清单)
    DMS-->>VIS: 有序候选 URL
    VIS->>DS: fetch 清单 (断点/重试)
    DS-->>VIS: manifest JSON
    VIS->>MP: parseVersion(JSON)
    MP-->>VIS: GameVersionMeta
    VIS->>VR: resolveChain(meta.parent)
    VR-->>VIS: 合并后依赖闭包
    opt 选择加载器
        VIS->>LIS: apply(flavor, versionId)
        LIS->>DS: 下载加载器安装脚本
        LIS-->>VIS: 合成后的版本元数据
    end
    loop 每个库/资源
        VIS->>DS: enqueue(TaskItem + SHA1)
        DS->>AF: 校验后原子落盘
        DS-->>VI: 进度流
    end
    VIS->>PS: save(LauncherProfile)
    PS-->>VI: 完成, 版本列表刷新
```

### 5.2 模组下载 + 依赖补全（M-01/M-06/M-11）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant MV as ModListView
    participant SC as SourceCatalogService
    participant DS as DownloadService
    participant DR as DependencyResolver
    participant MS as ModStore
    participant AF as AtomicFile

    U->>MV: 搜索/下载模组
    MV->>SC: fetchCatalog(filter)
    SC-->>MV: 模组目录列表
    U->>MV: 选中并安装
    MV->>DR: preImportCheck(mod, profile)
    DR-->>MV: 加载器/版本匹配结果
    MV->>DS: enqueue(模组 + 前置依赖)
    loop 下载
        DS->>AF: SHA1 校验 + 原子落盘到 mods/
        DS-->>MV: 进度
    end
    MV->>DR: resolve(modId, profile)
    DR-->>MV: ResolutionPlan(补装/禁用/保留)
    alt 有缺失前置
        MV-->>U: 一次确认批量补全
    end
    MV->>MS: apply(profileId, changes)
    MS->>AF: 原子重命名 (.disabled 切换)
    MS-->>MV: 列表刷新
```

### 5.3 世界 / 蓝图导入（W-02/W-03/B-03/B-04）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant LV as WorldListView 或 BlueprintListView
    participant FP as 系统文件面板
    participant ST as WorldStore 或 BlueprintStore
    participant AR as ArchiveService
    participant AF as AtomicFile
    participant DR as DiagnosticsRuleService

    U->>LV: 点击导入
    LV->>FP: 选择 zip / 投影文件
    FP-->>LV: sourceURL
    LV->>ST: import(sourceURL, profileId)
    ST->>AR: unpack(zip, 临时目录)
    alt 解包失败或格式不符
        AR-->>ST: 错误
        ST->>DR: 归类为损坏文件
        DR-->>LV: 明确人话提示, 不留静默失败
    else 解包成功
        AR-->>ST: 目标目录
        ST->>ST: 识别后缀/读取 level.dat 元数据
        ST->>AF: 原子移动到 saves/ 或 schematics/
        AF-->>ST: 完成
        ST-->>LV: 新条目 + 详情
    end
```

### 5.4 外置账户登录（A-03/A-04/N-10）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant AL as AccountListView
    participant ASL as AuthServerListView
    participant AS as YggdrasilAuthService
    participant AStore as AuthServerStore
    participant AStore2 as AccountStore
    participant EXT as 外置认证服务器
    participant MP as MultiplayerService

    U->>ASL: 添加认证服务器地址 (如 LittleSkin)
    ASL->>AStore: addCustom(AuthServer)
    U->>AL: 选择服务器 + 输入账号
    AL->>AS: authenticate(server, user, pass)
    AS->>EXT: POST /api/yggdrasil/authserver/authenticate
    EXT-->>AS: accessToken + 角色列表
    AS-->>AL: 角色选择
    U->>AL: 选角色
    AL->>AS: selectCharacter(id)
    AS->>AStore2: upsert(Account) token 仅本地
    AStore2-->>AL: 登录完成
    opt 联机联动
        AL->>MP: bindCredentials(account)
        MP-->>AL: 会话关联
    end
    Note over AS,EXT: 令牌过期时走 refresh, 失败回登录页
```

### 5.5 启动器模式启动流程（L-01/L-12/D-04）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant LV as LaunchView
    participant LS as LaunchService
    participant CS as ConfigStore
    participant AS as AuthService 或 YggdrasilAuthService
    participant VR as VersionRepository
    participant JIT as JitManager
    participant RB as RuntimeBridging
    participant RC as RuntimeCapability
    participant RD as RuntimePlaceholderView

    U->>LV: 点击启动游戏
    LV->>LS: launch(profileId)
    LS->>CS: 读取 activeProfile / activeAccount
    alt 无账户
        LS-->>LV: 需选账户
        LV-->>U: 弹出账户引导 (L-03)
    end
    LS->>VR: resolveChain(profile.version)
    VR-->>LS: 资源就绪 / 缺失清单
    LS->>AS: 取有效 token (过期先刷新)
    AS-->>LS: accessToken
    LS->>LS: buildCommand(profile, options, token)
    LS->>JIT: probe()
    JIT-->>LS: 能力状态
    LS->>RB: capability()
    RB->>RC: 快照(jit, graphics, input, relay)
    RC-->>RB: 能力位
    alt 运行时未集成 / JIT 不可用
        RB-->>LS: isLauncherOnly = true
        LS-->>LV: runtimeNotIntegrated
        LV->>RD: 显示仅启动器模式 + JIT/侧载引导
        RD-->>U: 提示查阅 DISTRIBUTION.md (D4)
    else 运行时可用 (真机 spike 后)
        LS->>RB: start(command, env)
        Note over RB: 本阶段不执行, 后续真机实现
    end
```

---

## 6. 任务列表（核心交付，按依赖分批）

> **执行方式**：每批是一组可一次性写入的文件集合，且**每批结束工程可独立编译**（`xcodegen generate` + `xcodebuild archive`）。批次内文件先建模型/Store 再建 Service 再建 View，避免编译期引用缺失。
>
> **优先级口径**：`必做` = 本次交付必须（P0 全集 + 数据底座 + 合规）；`顺延` = 本阶段框架内但可后补（P1），不阻塞必做闭环。

### 6.1 批次总览

| 批次 | 主题 | 依赖 | 文件数 | 本次交付 |
|---|---|---|---:|---|
| A | 数据层完善（模型/Store/Utils/装配） | 无（现有骨架） | 51 | 必做 |
| B | 版本与下载 | A | 17 | 部分必做（P0）/ 部分顺延（P1） |
| C | 模组/世界/蓝图/资源包/光影/整合包管理 | A、B | 13 | 部分必做（P0）/ 部分顺延（P1） |
| D | 账户/联机/设置/工具/启动 | A、B、C | 41 | 部分必做（P0）/ 部分顺延（P1） |
| E | 运行时框架与合规 | A（协议依赖） | 28 | 必做（框架+合规），真机 spike 顺延 |

### 6.2 Batch A — 数据层完善（51 文件，必做）

| 项 | 内容 |
|---|---|
| **依赖** | 无 |
| **涉及文件** | §3.2 全部 23 个模型 [改9/新14]、§3.3 全部 17 个 Store [改6/新11]、§3.5 全部 7 个 Utils [改4/新3]、App 层 4 个（`AppContainer.swift` 新） |
| **实施顺序** | ① 模型（先改现有 9 个，再新建 14 个）→ ② Utils（Paths/AtomicFile/ArchiveService）→ ③ Store（先改现有 6 个，再新建 11 个）→ ④ AppContainer + FCLApp/ContentView 装配 |
| **验收点** | 全部模型 `Codable` 往返单测通过；Store CRUD 通过；`ArchiveService` 能解一个标准 zip；无 Android 逐字符号；`xcodebuild archive` 通过 |
| **优先级** | 必做 |

### 6.3 Batch B — 版本与下载（17 文件）

| 项 | 内容 |
|---|---|
| **依赖** | A |
| **涉及文件** | [改] `VersionRepository` / `DownloadService` / `ManifestParser` / `VersionListView` / `DownloadHomeView`；[新] `VersionInstallService` / `LoaderInstallService` / `JavaRecommendationService` / `DownloadMirrorService` / `SourceCatalogService` / `UpdateCheckService` / `InstallPreflightService` / `VersionInstallView` / `VersionSettingsView` / `VersionDetailView` / `SharedCatalogView` / `DownloadTaskPanelView` |
| **实施顺序** | ① 先改 3 个 Service → ② 新建 7 个 Service → ③ 改 2 个 View → ④ 新建 5 个 View |
| **验收点** | 从零安装一个版本（含加载器）到版本列表可见；下载中断可续传且 SHA1 校验通过；取消即时响应；8 标签可切换 |
| **优先级** | 必做：V-01~V-05/V-07~V-09/V-12、D-01~D-05；顺延：V-13、D-06~D-13 |

### 6.4 Batch C — 管理域（13 文件）

| 项 | 内容 |
|---|---|
| **依赖** | A、B（下载能力） |
| **涉及文件** | [新] `DependencyResolver` / `ModTranslationService` / `WorldBackupService` / `ModpackService`；[改] `ManageHomeView`；[新] `ModListView` / `ModInfoView` / `ModDependencyView` / `WorldListView` / `BlueprintListView` / `ResourcePackListView` / `ShaderPackListView` / `ModpackListView` |
| **实施顺序** | ① 4 个 Service（先 DependencyResolver）→ ② 改 ManageHomeView → ③ 8 个管理 View（按模组→世界→蓝图→资源包→光影→整合包） |
| **验收点** | 模组列表扫描 + 冲突检测 + 一键补全；世界/蓝图导入 zip 解包成功且损坏有明确反馈；资源包/光影/整合包 CRUD 可用 |
| **优先级** | 必做：M-01/M-04、R-01/R-02、SH-01/SH-02；顺延：其余 P1 |

### 6.5 Batch D — 账户/联机/设置/工具/启动（41 文件）

| 项 | 内容 |
|---|---|
| **依赖** | A、B、C |
| **涉及文件** | [新] 7 个 Service（Auth / Yggdrasil / Multiplayer / DiagnosticsRule / LayoutShareCodec / SkinPreview / FeedbackBundle）；[改] `LaunchView` / `RuntimePlaceholderView` / `AccountListView` / `SettingsView` 4 个骨架 View；[新] Launch 4 View / Accounts 5 View / Multiplayer 4 View / Controls 3 View / Settings 5 View（共 21）；[新] Resources 6 项（多语言 2 / 规则 2 / 声明 2）；[改] `project.yml` + `Assets.xcassets` |
| **实施顺序** | ① 7 个 Service → ② 改 4 个骨架 View → ③ 按 Launch→Accounts→Multiplayer→Controls→Settings 建 21 个 View → ④ Resources + project.yml 注册 |
| **验收点** | 离线/微软/外置三类账户可添加且 token 仅本地；外置服务器可增删；触控布局可编辑+分享码往返；关于页列出不支持项；崩溃日志虚拟滚动 + 诊断结论；联机配置 UI 可用（连通性由 spike 验收） |
| **优先级** | 必做：L-05/L-06/L-11/L-12、A-01~A-04/A-08/A-09、N-03/N-04/N-06/N-08/N-10、T-01、S-01/S-16；顺延：其余 P1 |

### 6.6 Batch E — 运行时框架与合规（28 文件，必做框架/顺延 spike）

| 项 | 内容 |
|---|---|
| **依赖** | A（协议依赖）；与 B/C/D 可并行准备，但建议末批收口 |
| **涉及文件** | [改] `RuntimeBridge` / `JitManager` / `MetalSurface` / `InputBridge`；[新] `RuntimeCapability` / `KeycodeMap` / `RendererPolicy` / `GameSurfaceHostingView`；[新] Vendor 5 组件骨架（每组件 README/VERSION/NOTICE，共 15 文件）；[改] `THIRD_PARTY_NOTICES.md` / `BUILD_IPA.md` / `CONTRIBUTING.md`；[新] `DISTRIBUTION.md` / `MIGRATION_FROM_FCLCE.md` |
| **实施顺序** | ① 4 个 Runtime 协议扩展 → ② 4 个新框架文件 → ③ Vendor 骨架 → ④ 合规文档 |
| **验收点** | `RuntimeBridging` 协议完整、`RuntimeCapability.isLauncherOnly()` 判定正确；所有占位方法明确返回降级态而非静默成功；合规文档齐全；CI 静态检查无跨层 import |
| **优先级** | 必做：协议框架 + 合规文档；顺延：JVM/Metal/JIT/输入/中继真机 spike（明确标注未实现） |

### 6.7 任务依赖图（Mermaid）

```mermaid
graph TD
    A[Batch A 数据层完善<br/>51 文件·必做] --> B[Batch B 版本与下载<br/>17 文件]
    A --> C[Batch C 管理域<br/>13 文件]
    A --> D[Batch D 账户/联机/设置/工具/启动<br/>41 文件]
    B --> C
    B --> D
    C --> D
    A --> E[Batch E 运行时框架与合规<br/>28 文件]
    E -.协议供 D 使用.-> D
    style A fill:#e6f0ff,stroke:#0066cc
    style E fill:#fff4e6,stroke:#cc8800
```

> Batch E 的 `RuntimeBridging` 协议在 Batch A 阶段已有雏形（现有骨架），D Batch 可直接依赖现协议，E 只做扩展，故 E→D 为软依赖（虚线）。**关键路径**：A → B → C → D；E 可与 B/C/D 并行准备。

---

## 7. 依赖包列表

### 7.1 系统框架（全部 Apple 内置，随 SDK 提供）

| 框架 | 用途 | iOS 15 可用性 |
|---|---|---|
| Foundation | 数据模型、文件、URLSession、JSON | ✅ |
| SwiftUI | 全部视图 | ✅ |
| Combine | `@Published` / `observe()` | ✅ |
| UIKit | MetalSurface 承载、手势、文件面板桥接 | ✅ |
| CryptoKit | `Insecure.SHA1` / SHA-256 | ✅ |
| Network.framework | 联机节点 TCP 测速 | ✅ |
| SceneKit | 皮肤 3D 预览（D3 决策） | ✅ |
| Compression.framework | ZIP 解包（zlib/deflate） | ✅ |
| AuthenticationServices | 微软 OAuth（ASWebAuthenticationSession） | ✅ |
| WebKit | 内置浏览器缓存（S-22，`WKWebView`） | ✅ |
| os.log | 日志 | ✅ |

### 7.2 第三方远程依赖

**无第三方远程依赖。** 不引入 SPM / CocoaPods 包（不添加 `Package.swift` 远程依赖、不新增 `dependencies` 条目），确保 `macos-latest` 上 `xcodegen generate` + `xcodebuild archive` 不依赖外网拉包、编译稳定。运行时开源基础设施（JRE/GL4ES/MoltenVK/SDL/OpenALSoft）本阶段仅留 `Runtime/Vendor/**` 规范骨架，**不打包实际二进制**；待真机 spike 选型后再按 v0.2.6 §1.4 许可证要求引入并登记 `THIRD_PARTY_NOTICES.md`。

---

## 8. 共享知识（跨文件约定）

| 主题 | 约定 |
|---|---|
| 分层依赖 | `Features → Core → Runtime → Vendor` 单向；Features/Core 禁止 import Vendor；Runtime 是唯一触碰 Vendor 的层 |
| 命名（原创硬约束） | 类型/方法名不与 Android 逐字对应；存储字段用 `identifier`/`displayName`/`minecraftVersion`，`id` 仅作 `Identifiable` 计算属性；枚举后缀 `Flavor/Kind/Choice/State` |
| 错误模型 | 所有 Service 返回 `Result<T, FclError>`；`FclError(code, reason, underlying)`；可恢复场景填 `recoverSuggestion` |
| 异步 | 统一 `async/await`；进度/日志用 `AsyncStream`；不用回调嵌套 |
| 持久化 | 配置与小对象 JSON；大文件走文件系统；所有落盘经 `AtomicFile`（先 `.tmp` 再 `replaceItemAt`/`moveItem`） |
| 路径 | 全部经 `Paths.swift` 计算，禁止硬编码；根目录 `Application Support/FCL-CE/` |
| 日期 | 落盘统一 ISO 8601（`JSONEncoder.dateEncodingStrategy = .iso8601`）；展示经 `DateFormatting` 本地化 |
| 校验 | 下载资源先 SHA1 校验再原子落盘；构建哈希用 SHA-256（T-13） |
| 颜色/主题 | 主题色/透明度/动画速度统一存 `ThemeSettings`，由 `ThemeStore` 读写；动态壁纸用静态渐变占位，不含视频资源 |
| 令牌安全 | token 仅存本地 Keychain（`AccountStore.tokenFor`）；日志/崩溃包经 `Redaction` 脱敏 |
| 分享码 | `FCLCE2` 前缀 + GZIP + URL 安全 Base64；兼容旧 `FCLCE1`；由 `LayoutShareCodec` 统一编解码 |
| 降级语义 | 运行时不可用统一返回 `.notIntegrated` / `RuntimeCapability.isLauncherOnly() == true`，UI 显示"仅启动器模式"，**禁止静默成功** |
| 注释/文档 | 简体中文；标注 TODO 时写明批次（如 `TODO(Batch E)`） |

---

## 9. 云端编译风险点（macos-latest / Xcode 15 与 26）

| # | 风险 | 触发写法 | 规避 |
|---|---|---|---|
| R1 | 用了 iOS 16+ API 导致 Xcode 15 + iOS 15 编译失败 | `NavigationStack`、`SwiftData`、`@Observable`、`ContentUnavailableView`、`Date.FormatStyle` 新 API、`.buttonStyle(.borderedProminent)` 误用 | 全用 iOS 15 等价物：`NavigationView`、`JSON`、`@StateObject`；确需高版本用 `if #available(iOS 16, *)` |
| R2 | `onChange` 签名在 iOS 17 变化 | 零参数 `onChange { }` | 用 iOS 15 版 `onChange(of:perform:)` |
| R3 | Compression.framework 未链接 | `import Compression` 后未确认链接 | 系统框架 import 自动链接；若报符号缺失，在 `project.yml` 的 target 加 `dependencies` 或 link framework |
| R4 | 资源文件未进 bundle | 新增 `.strings`/`.json`/`.md` 但未在 `project.yml` 注册 | Batch D 的 `project.yml` 改动必须把 `Resources` 子目录加入 `resources`；本地化目录用标准 `Localizations/<lang>/Localizable.strings` 结构 |
| R5 | 签名链路被破坏 | 改动 entitlements 或 project.yml 签名设置 | 保持 `CODE_SIGNING_ALLOWED=NO` 命令行覆盖与 `ldid -SFCL-CE.entitlements` 路径无空格；不要引入需要真实 Team ID 的 capability |
| R6 | 跨层 import 导致 Vendor 缺失编译错误 | Features/Core 直接 `import` Vendor 符号 | 严格遵守 §8 分层；CI 静态检查拦截 |
| R7 | 第三方远程依赖拉包失败 | 新增 SPM/CocoaPods | 保持 §7.2 零远程依赖 |
| R8 | `xcodegen generate` 因路径/exclude 配置报错 | 新目录未纳入 `sources` 或误被 `excludes` 排除 | `project.yml` 的 `sources` 已含 App/Core/Features/Runtime；`Runtime/Vendor` 保持被 exclude；新 Swift 文件放这些目录内即可自动纳入 |
| R9 | Info.plist URL Scheme / 文档类型格式错误导致 archive 失败 | 手写 plist 结构错 | 用 XcodeGen `info.properties` 或严格校验 plist XML；本地无 Xcode 时用 `plutil -lint` 校验 |
| R10 | Xcode 26 Swift 6 语言模式严格并发报错 | 默认 Swift 5.9 之外的并发检查 | `project.yml` 保持 `SWIFT_VERSION: "5.9"`；避免跨 actor 移交非 Sendable 状态；`AsyncStream.Continuation` 捕获注意线程安全 |

---

## 10. 待明确事项

| # | 事项 | 影响 | 建议默认（不阻塞开工） |
|---|---|---|---|
| U1 | 105 项的 P1 是否全部纳入同一里程碑，还是仅 P0 先行 | 排期与批次验收口径 | 按 §2.3：P0 必做闭环先行，P1 同批顺延补齐；不新增批次 |
| U2 | 外置登录服务器预置列表（LittleSkin 等）具体域名 | A-03 默认值 | 预置 1–2 个知名地址，其余由用户在 `AuthServerListView` 自行添加 |
| U3 | CurseForge API key 是否提供 | D-05 官方/镜像选路 | 无 key 走免 key 镜像；有 key 时由用户在设置填入（不硬编码） |
| U4 | 红石联机中继 spike 的验收环境（设备/系统/JIT） | D2 降级判定、N-05/N-07 | 仅局域网 + 公告为默认；中继 spike 通过后开关开启 |
| U5 | 运行时 spike 的启动时机 | Batch E 后续排期 | 建议与 Batch B 并行预研（T03 历史风险最大），但不计入本阶段编译验收 |
| U6 | 本地化文案由谁提供（S-04） | Batch D 资源文件 | 先内置简体中文 + 基础英文，后续由 Weblate/社区补齐 |

> 以上均有可执行默认，**不阻塞** Batch A 开工；如需调整在对应批次开始前同步即可。

---

> 本文档为增量架构设计产物，**未写入任何实现代码、未修改任何 iOS 源码、未触碰 Android 工程**。所有运行时层行为在真机 spike 前均视为"设计假设"，以 v0.2.6 的原创边界与合规决策为准。
