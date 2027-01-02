# FCL-CE iOS v0.4.0（build 45）QA 静态审查 + 云端 CI 验证报告

- 审查人：严过关（Yan）· QA 工程师
- 报告日期：2027-01-02
- 对象：工程师寇豆码交付的 v0.4.0「全量对齐安卓版」，提交 `273592f`（基于 `8d52812`，远端 `yuanshen20262026-create/fcl-ce-ios` 分支 `master`）
- 云端 CI：`build-ios.yml` / `workflow_dispatch` / run `53266931653` / job `164958438102`（`macos-15`）
- 结论：**Round 1 失败，智能路由 = Engineer（源码 Bug）**。未产出 IPA，未做真机验证，**本版仍不能进游戏**。

---

## 1. 审查范围与发现

### 1.1 范围（逐文件核对 `git status` / `git diff`）

提交 `273592f` 共 **43 个文件**：新增 12（其中代码 10 + 设计/PRD 文档 2）、修改 31；+8172 / -860 行。审查覆盖：

- CI 白名单 8 个 `swiftc` 文件：`Core/Models/{VersionCatalog,ShellModels}.swift`、`Core/Services/AuthProtocol.swift`、`Tools/protocol-test/{parity-selftest,main}.swift`、`Core/Services/HongshiWireProtocol.swift`、`Core/Services/HongshiTunnelEngine.swift`、`Core/Services/TerracottaRoomCode.swift`。
- 新增业务代码：`VersionCatalogService.swift`、`MicrosoftAuthService.swift`、`Features/Shell/{ShellContainerView,ShellRightColumn}.swift`、`Features/Accounts/{CreateAccountDialog, SkinEditorView}.swift`。
- 修改的模型 / 服务 / Store / Utils：`Account`、`AppConfiguration`、`KeychainStore`、`AccountStore`、`ConfigStore`、`Paths`、`AuthService`、`YggdrasilAuthService`、`DownloadService`、`VersionInstallService`、`SkinPreviewService`。
- 修改的 18 个 SwiftUI 视图、`.github/workflows/build-ios.yml`、`App/Info.plist`、`README.md`、`docs/ios-parity-checklist.md` 与两份新需求/设计文档。
- 约束核对：不修改任何安卓工程文件；`Runtime/RuntimeBridge.swift` 零改动（`start()` 恒失败、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 `false` 不变）；**无内嵌微软 Client ID / secret**（`AppConfiguration.microsoftClientId` 由用户在设置页自备），**无 token / deviceCode / password 写日志**（`Logging.*` 扫描无命中）；`placeholder` / `.prefix(100)` / `PlayerN` 已全仓消除。

### 1.2 静态审查结论（无确凿编译错误，但需区分「已编译」与「仅静态」）

| 检查项 | 结果 | 证据 / 说明 |
|---|---|---|
| CI `swiftc` 白名单纯 Foundation 约束 | ✅ 云端编译通过 | 3 个新增模型/协议文件与 `parity-selftest.swift` 仅 `import Foundation`；macOS 15 `swiftc` 编译 8 文件零错误零警告中断（见 §2） |
| 重复类型 / 符号 | ✅ 无 | 对全部新增 30+ 顶层 `enum/struct/class` 全仓唯一性检查，无重名 |
| `@EnvironmentObject` 注入 | ✅ 一致 | 声明类型仅 6 种；`ContentView` 注入 `bootstrap/container/themeStore/versionCatalogStore`，`ShellContainerView` 注入 `navigation/launchAction`；sheet/fullScreenCover 处均显式 `.environmentObject(container)`；`GameSurfaceView` 走显式传参 |
| iOS 15 API 兼容 | ✅ 未见违规 | 未使用 `NavigationStack` / `NavigationSplitView` / `.onChange(of:){old,new}` / `LabeledContent` / `scrollContentBackground` / `.refreshable`；`.foregroundStyle`、`textInputAutocapitalization`、`.fileImporter`、`Form` 均为 iOS 15 可用 |
| Swift 5.9 语法 / 可选拆包 / 异步隔离 | ✅ 未见确凿错误 | 全仓无 `!` 强制解包与 `try!`；`MainActor.run` 包裹跨 await 的 `@Published` 写入；`AsyncStream` 与 `Task` 用法合规 |
| 模型 Codable 兼容旧存档 | ✅ 兼容 | `Account` 新增 `refreshToken/clientToken/skinFile` 全为 Optional 带默认值；`AppConfiguration` 新增 `microsoftClientId/hideAnnouncement` 为 Optional；合成 `decodeIfPresent` 可解码旧 `accounts.json` / `config.json` |
| **确凿源码 Bug** | ❌ 1 项 | 见 §3：`VersionFilterEngine.isAprilFools` 的 `_a_or_b` 后缀规则与真实版本号 `23w13a_or_b` 形态不符 |
| 文档轻微不一致 | ⚠️ 非阻断 | `docs/ios-parity-checklist.md` A-05 写「校验 64×64 / 64×32」，但 `SkinPreviewService.saveLocalSkin` 仅校验 `UIImage(data:)` 可解码，未显式限定尺寸；建议后续统一文案或补尺寸校验 |

### 1.3 文档与版本号一致性（`docs/ios-android-full-parity-prd.md` §5.1 裁决核对）

| 裁决项 | 落实核对 |
|---|---|
| Q-01 三栏 / 竖屏折叠 / 最低 iOS 15、不用 `NavigationSplitView` | ✅ `ShellContainerView` 自绘，阈值 `ShellLayoutMode.resolve(width:)` 699/700；`ContentView` 无 `TabView` |
| Q-02 侧边栏严格 6 项 + 返回，账户/版本走右列卡片 | ✅ `ShellPage.sidebarItems` 6 项；`ShellRightColumn` / `ShellFoldedCardStrip` 提供账户卡、版本卡（齿轮进实例设置）、启动按钮 |
| Q-03 用户自备 Client ID，不内嵌凭据 | ✅ 设置页「启动器 → 微软登录 Client ID」输入并写本机 `config.json` |
| Q-04 设备码流程，保留 `fclce://auth` 但不作主流程 | ✅ `MicrosoftAuthService.signIn` 设备码 + 五段交换；`ASWebAuthenticationSession` 仅作验证页兜底 |
| Q-05 四类过滤、默认正式版、不设上限、保留 `manifestURL` | ✅ `VersionFilter` / `VersionFilterEngine` / `VersionCatalogService` 落实（三级回退官方 → BMCL → 缓存） |
| Q-06 P0 到 JSON+jar+库入队+注册，加载器标注仅合成元数据 | ✅ `VersionInstallService.install(entry:)` 与 `VersionInstallView` 如实标注 |
| Q-07 0.4.0 / build 45 | ✅ `App/Info.plist` `CFBundleShortVersionString=0.4.0`、`CFBundleVersion=45`；`README.md` / `docs/ios-parity-checklist.md` 同步 |
| Q-09 本地皮肤编辑提到 P0 | ✅ `SkinEditorView` + `SkinPreviewService.saveLocalSkin` + Steve/Alex 预览；无皮肤标「占位」 |
| Q-10 管理页无选中实例跳版本页并提示 | ✅ `ShellRoute.destination` 返回 `(.version, "尚无选中实例")` |
| Q-11 同步更新清单与 README、断言计数 | ✅ 151 项统计 ✅79/🟡54/⚠️13/❌5；应用内断言 206 不变；CI 新增 68（84 个 `expect(` 调用点含 16 个失败兜底分支） |

---

## 2. 编译 / 断言结果（云端 CI Round 1）

- 触发：`gh workflow run build-ios.yml --repo yuanshen20262026-create/fcl-ce-ios --ref master` → run `53266931653`（排队约 10 分钟，执行 34 秒）。
- 步骤结果：
  - ✅ `Set up job` / `Checkout` / `Install XcodeGen`
  - ❌ `Protocol loopback self-test`：**`swiftc` 编译 8 个文件全部成功**，运行 `./build/protocol-test` 后 **`SUMMARY 断言 88 项，失败 1 项`，退出码 1**
  - ⏸ 后续 12 个步骤（含 `Fetch embedded runtime assets`、`xcodebuild archive`、`Package unsigned IPA with ldid`、`Verify embedded runtime in IPA payload`、`Upload IPA artifact`）**均未执行**
- 断言构成：88 = 原有协议回环 20 项（全 PASS）+ `ParitySelfTest` 成功路径 68 项（67 PASS / 1 FAIL）。应用内断言仍为 206（本轮未执行）。
- **唯一失败断言**：`FAIL  愚人节识别：规则命中（_a_or_b 后缀 / oneblockatatime / craftmine / infinite / shareware）`。
- 因 CI 在首步中止，**`xcodebuild` 对全部 SwiftUI / App target 的编译尚未被验证**；静态审查未发现确凿 UI 编译错误，但该项必须由后续 CI 运行确认。

---

## 3. 智能路由判定：**Engineer（源码 Bug）**

- **失败测试**：`Tools/protocol-test/parity-selftest.swift:96-103`「愚人节识别：规则命中（_a_or_b 后缀 / ...）」。
- **期望行为**（PRD VER-10「愚人节按版本号规则判定」+ VER-03「愚人节版本识别等价安卓 `GameVersionNumber.isAprilFools`」）：与官方愚人节快照 `23w13a_or_b` 同形态的 `26w13a_or_b` 应命中规则，无需预先写入已知集合。
- **实际行为**：返回 `false`，导致 5 个合取条件中第 1 个失败，整条断言失败。
- **根因**：`Core/Models/VersionCatalog.swift:154` 写成 `if lower.hasSuffix("_a_or_b") { return true }`；真实版本号形态为 `23w13a_or_b`（`3a_or_b`，`a_or_b` 前没有下划线），该规则对任何该系列版本都不会命中，目前仅靠 `knownAprilFoolsIDs` 集合碰巧覆盖 `23w13a_or_b`。`docs/ios-android-full-parity-design.md:342` 的规则描述同样误写为后缀 `_a_or_b`。
- **修复建议（转工程师，QA 不直接改源码）**：
  1. `Core/Models/VersionCatalog.swift:154` 改为 `if lower.hasSuffix("a_or_b") { return true }`；
  2. 同步更正 `docs/ios-android-full-parity-design.md:342` 的规则文字（`a_or_b`），并视需要更新 `docs/ios-parity-checklist.md` 中「云端 CI 未跑」等状态描述；
  3. 修复后重跑 `build-ios.yml`，确认 88 项断言全 PASS，并让 `xcodebuild` 与 IPA 打包校验完整跑通。
- **非测试代码 Bug**：断言本身符合 PRD 与真实 Minecraft 版本命名，故不修改 `parity-selftest.swift`；CI 脚本白名单亦已验证可编译，无需改动。

---

## 4. IPA 校验值

**本轮无 IPA 产物**（CI 在首个 `Protocol loopback self-test` 步骤即失败）。因此以下项目在 Round 1 **不可校验**，待工程师修复后 Round 2 补验：

| 项目 | 状态 |
|---|---|
| `/workspace/FCL-CE-0.4.0.ipa` | 未生成 |
| 文件大小 / SHA-256 | 待 Round 2 |
| zip 结构（`Payload/FCL-CE.app`） | 待 Round 2 |
| `Info.plist` 0.4.0 / build 45 | 仅核对仓库 `App/Info.plist`，包内未校验 |
| 签名信息（ldid ad-hoc / entitlements） | 待 Round 2 |
| CI 打包后断言（JRE/LWJGL/渲染器/Mach-O arm64/LC_RPATH 等） | 待 Round 2 |

---

## 5. 未真机验证项清单（如实标注，本版仍不能进游戏）

以下全部**未经真机验证**，不作为验收通过项：

1. 微软设备码真实登录（含浏览器确认、`authorization_pending`/`slow_down`/`expired_token`/`access_denied`）与 `refresh_token` 全链路、XSTS `XErr` 33/38/35/27 真实响应。
2. 外置 authlib-injector 真实服务器 `authenticate`/`refresh`/`validate` 与多角色选择落库。
3. 版本清单官方 → BMCL → 磁盘缓存三级回退的真实网络行为、真实版本 JSON 下载与父版本继承链、jar/库入队落盘校验。
4. Keychain 双令牌（`accessToken` + `refreshToken`）在无签名侧载环境下的降级路径及旧存档迁移。
5. SceneKit 皮肤纹理加载、Steve/Alex 几何与占位切换的真机渲染、`.fileImporter` 选图与文件访问权限。
6. 三栏（≥700pt）/ iPhone 竖屏折叠卡片条在 iPad 与 iPhone 各尺寸的实际布局与切页动画。
7. `.minecraft` zip 导入、公告隐藏持久化、控制器布局/分享、红石/陶瓦联机真实公网连通与 Minecraft 客户端加入。
8. **游戏运行时**：`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`isGameRuntimeReady()` 仍恒 `false`；JIT / JNI 桥 / MetalANGLE / 输入注入均未在真机验证，**本版仍不能进游戏**。

---

## 6. 轮次记录

| 轮次 | 动作 | 结果 | 路由 |
|---|---|---|---|
| Round 1 | 43 文件逐文件静态审查 + 推送 `273592f` + 触发云端 CI `53266931653` | `swiftc` 编译通过；88 项断言失败 1 项；后续 12 步未执行 | **Engineer**（`VersionCatalog.swift:154` 源码 Bug + 设计文档同源笔误） |
| Round 2 | 待工程师修复后回归 | 待执行 | 待定 |

> 纪律：QA 未修改任何源码或 CI 脚本，未修改任何安卓工程文件；所有判断基于实际执行的命令与云端日志。
