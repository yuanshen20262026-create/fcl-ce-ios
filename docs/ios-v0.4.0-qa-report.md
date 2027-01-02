# FCL-CE iOS v0.4.0（build 45）QA 静态审查 + 云端 CI 验证报告

- 审查人：严过关（Yan）· QA 工程师
- 报告日期：2027-01-02
- 对象：工程师寇豆码交付的 v0.4.0「全量对齐安卓版」，提交 `273592f`（基于 `8d52812`，远端 `yuanshen20262026-create/fcl-ce-ios` 分支 `master`）；Round 1 缺陷修复提交 `cbafa8c` / `7e5fb1f`（Round 2 回归对象，`7e5fb1f` 即 CI 实际 checkout 的 head）
- 云端 CI：`build-ios.yml` / `workflow_dispatch` / Round 1 run `53266931653`（job `164958438102`）｜Round 2 run `53268347661`（job `164962921170`），`macos-15`
- 结论：**Round 3 最终验收通过，最终路由 = NoOne（见 §8）**。Round 1 的断言缺陷（`VersionCatalog.swift:154`）与 Round 2 的编译阻断缺陷（`MicrosoftLoginView.swift:103-104`）均已由工程师修复；云端 CI run `53268909372`（4m54s）16 条主步骤全部通过、断言 `88/88` 失败 0，最终 IPA `/workspace/FCL-CE-0.4.0.ipa` 的大小 / SHA-256 / 包内 `Info.plist` 均已复核。**未做真机验证，本版仍不能进游戏**（`RuntimeBridge.start()` 恒失败）。

> 修订记录：本报告 §1–§7 为 Round 1 / Round 2 的阶段性记录（结论「路由 Engineer」），其中的失败结论已被 §8「最终验收（Round 3 / 通过）」取代。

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

**Round 1 与 Round 2 均无 IPA 产物**：Round 1 在首个 `Protocol loopback self-test` 步骤失败；Round 2 该步骤已通过，但第 12 步 `Build and archive (unsigned)` 编译失败（退出码 65），后续 4 步（`Package unsigned IPA with ldid` / `Verify embedded runtime in IPA payload` / `List export result` / `Upload IPA artifact`）全部 `skipped`。因此以下项目两轮均**不可校验**：

| 项目 | 状态 |
|---|---|
| `/workspace/FCL-CE-0.4.0.ipa` | 未生成（两轮均无 artifact） |
| 文件大小 / SHA-256 | 无法计算 |
| zip 结构（`Payload/FCL-CE.app`） | 待 Round 3 |
| `Info.plist` 0.4.0 / build 45 | 仅核对仓库 `App/Info.plist`（静态），包内未校验 |
| 签名信息（ldid ad-hoc / entitlements） | 待 Round 3 |
| CI 打包后断言（JRE/LWJGL/渲染器/Mach-O arm64/LC_RPATH 等） | 待 Round 3（该步骤本轮未执行） |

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
| Round 2 | 工程师修复 `_a_or_b` → `a_or_b`（`cbafa8c` / `7e5fb1f`）后触发云端 CI `53268347661` 回归 | 88 项断言 **全通过**（20 回环 + 68 parity-selftest）；`Build and archive (unsigned)` **失败**（退出码 65，`MicrosoftLoginView.swift:103` 字符串字面量跨行）；IPA 步骤全部 `skipped`，无产物 | **Engineer**（`MicrosoftLoginView.swift:103-104` 编译阻断 Bug；已达 2 轮上限，不再自动回归） |

> 纪律：QA 未修改任何源码或 CI 脚本，未修改任何安卓工程文件；所有判断基于实际执行的命令与云端日志。

---

## 7. Round 2 回归验证（云端 CI run `53268347661`）

### 7.1 触发与前置核对

- 远端 `master` head：`7e5fb1f`（`fix(iOS): 修正愚人节版本号后缀判定笔误 _a_or_b -> a_or_b`），本地文件与远端树一致（`git diff HEAD origin/master` 无输出）。
- 修复落点复核（静态）：
  - `Core/Models/VersionCatalog.swift:154` → `if lower.hasSuffix("a_or_b") { return true }`（SHA-256 `802e55e0…8236ae82d`）；
  - `docs/ios-android-full-parity-design.md:342` → 规则文字已写为「后缀 `a_or_b`」（SHA-256 `b0a19d8b…cbcbe3af9`）。
- 触发命令：`gh workflow run build-ios.yml --repo yuanshen20262026-create/fcl-ce-ios --ref master` → run **`53268347661`**（job `164962921170`，`macos-15`，2027-01-02T07:49:25Z 创建，07:51:54Z 结束，job 耗时 2m25s），head `7e5fb1f`。

### 7.2 步骤结果（主步骤 16 条：11 通过 / 1 失败 / 4 跳过；另有 3 条 Post/Complete 步骤通过）

| # | 步骤 | 结果 |
|---|---|---|
| 1–3 | Set up job / Checkout / Install XcodeGen | ✅ |
| 4 | **Protocol loopback self-test** | ✅ **`SUMMARY 断言 88 项，失败 0 项` + `PROTOCOL TEST OK`** |
| 5–11 | Fetch embedded runtime assets（12 项固定 SHA-256）/ Fetch Amethyst（commit `f98c4133…`）/ JNI 桥（R2.2）/ Amethyst 原生桥（R2.3）/ Setup JDK 8 / patched Java launchers（R3）/ Generate Xcode project | ✅ |
| 12 | **Build and archive (unsigned)** | ❌ 退出码 65（`** ARCHIVE FAILED **`） |
| 13–16 | Package unsigned IPA with ldid / Verify embedded runtime in IPA payload / List export result / Upload IPA artifact | ⏸ `skipped` |
| 17 | Complete job（含 Post 步骤） | ✅（步骤本身成功） |

### 7.3 断言结果（Round 1 缺陷已确认修复）

- 断言总数 **88** = 协议/隧道/陶瓦回环 20 项 + `ParitySelfTest` 成功路径 68 项；日志 `PASS` 行计数 = 88，`SUMMARY  断言 88 项，失败 0 项`，退出码 0，`PROTOCOL TEST OK`。
- Round 1 唯一失败断言「愚人节识别：规则命中（`a_or_b` 后缀 / oneblockatatime / craftmine / infinite / shareware）」本轮 **PASS**；`23w13a_or_b` 同形态版本号（`26w13a_or_b`）规则命中生效，5 个合取条件全部成立。
- 其余与 v0.4.0 新增代码相关的断言均 PASS，含：设备码流程（`authorization_pending`/`slow_down`/`expired_token`/`access_denied`、间隔 +5s 上限 60s）、XSTS 33/38/35/27 人话映射与 401 无 XErr 兜底、外置登录（多角色 / 403 拒绝 / 204 有效 / `clientToken` 按账户生成）、8 个阶段文案、微软 5 + Minecraft 2 端点常量、侧边栏严格 6 项、8 页壳层、布局阈值 699/700、管理页无实例回退版本页提示。

### 7.4 本轮失败根因（源码 Bug，非测试/CI 脚本）

- 失败命令：`xcodebuild ... clean archive`（第 12 步），错误全部集中在同一文件：

```
Features/Accounts/MicrosoftLoginView.swift:103:18: error: unterminated string literal
    Text("请在手机或电脑浏览器打开下面地址，输入上面的验证码：
Features/Accounts/MicrosoftLoginView.swift:104:19: error: unterminated string literal
\(verificationUri)")
Features/Accounts/MicrosoftLoginView.swift:107:40: error: missing argument for parameter 'verbatim' in call
    .textSelection(.enabled)        ← 由 Text 初始化失败级联产生
```

- 根因：`Text("请在手机或电脑浏览器打开下面地址，输入上面的验证码：` 在字符串字面量内部直接换行，Swift 单行字面量不允许跨行；下一行的 `\(verificationUri)")` 被解析成新语句，第 107 行的 `.textSelection(.enabled)` 随之失去接收者。
- 该文件由 `273592f`（v0.4.0 提交）引入/修改 —— 属产品源码缺陷，**不是测试或 CI 脚本问题**，QA 不代改源码。
- 全仓扫描（自定义 heuristic：逐行统计未转义双引号奇偶且排除 `"""` 与注释行）确认**全仓仅此 1 处**同类问题，其余 `error:` 行均为 0 条；剩余输出均为 warning（`DownloadMirrorService.swift:19` 未使用 `scheme`、`HongshiNodeService.swift:169` / `LocalPortProbe.swift:61` `OneShotGate` 非 Sendable 捕获、`LaunchService.swift:424-425` Swift 6 `async` 属性告警、`MultiplayerService.swift:27/30/33` 捕获变量并发告警），均不阻断编译。
- **建议修复（转工程师）**：`MicrosoftLoginView.swift:103-104` 合并为单行
  `Text("请在手机或电脑浏览器打开下面地址，输入上面的验证码：\(verificationUri)")`，
  或改用 `"""` 多行字面量；第 107 行无需改动（级联错误）。修复后需再跑一轮 CI 才能验证 `xcodebuild` / IPA 打包 / 打包后断言（本轮 4 个 IPA 步骤从未执行）。

### 7.5 Round 2 未验证 / 遗留清单（Known Issues）

1. **编译**：`xcodebuild archive` 未通过，全工程（SwiftUI 视图 / App target）编译状态**仍未被证明**；第 103 行修复后是否还有其它编译错误需下一轮 CI 确认。
2. **打包与包内断言**：`Package unsigned IPA with ldid`（ldid ad-hoc + entitlements、Runtime Mach-O chmod 755 / 签名）与 `Verify embedded runtime in IPA payload`（4 套 JRE `JAVA_VERSION`+`libjvm`/`libjli`、3 套 LWJGL、5 类渲染器、全量 Mach-O arm64/无 x86_64、LC_RPATH、Lucida 剔除等）本轮**未执行**。
3. **IPA 产物**：`/workspace/FCL-CE-0.4.0.ipa` 仍未生成，大小 / SHA-256 / zip 结构 / 包内 `Info.plist`（0.4.0 / build 45）/ 签名均未校验。
4. **非阻断遗留（承 Round 1）**：`docs/ios-parity-checklist.md` A-05「校验 64×64 / 64×32」与 `SkinPreviewService.saveLocalSkin` 实际未限尺寸的文案不一致，仍未统一。
5. **真机验证项**：§5 第 1–8 项全部未验证，本轮无任何真机/模拟器执行。

### 7.6 Round 2 路由判定

- **最终路由：Engineer**（源码编译阻断 Bug）。
- 判定依据：断言侧 88/88 全通过，测试与 CI 脚本自身无误；失败点为产品源码 `Features/Accounts/MicrosoftLoginView.swift:103-104` 的字面量写法，属实现错误而非断言错误，QA 按纪律不代改源码。
- 轮次控制：已用满 2 轮上限（Round 1 → Engineer 修复 → Round 2 回归仍失败），按纪律**不再自动进入 Round 3**；待工程师修复后由主理人重新派发一轮回归（Round 3 需重新验证编译 + 打包 + 打包后断言 + IPA 校验）。

---

## 8. 最终验收（Round 3 / 通过）

> 本节为最终结论，**取代 §7.6 的 Round 2 路由判定（Engineer）**；Round 2 结论仅作为当时的阶段性记录保留。

### 8.1 触发与前置核对

- Round 2 唯一阻断缺陷已修复：`Features/Accounts/MicrosoftLoginView.swift:103-104` 的字面量跨行改为单行 `Text("请在手机或电脑浏览器打开下面地址，输入上面的验证码：\(verificationUri)")`，第 107 行 `.textSelection(.enabled)` 未改动（级联错误随之消失）。
- 远端 `master` head：`8df4f9b`（`fix(iOS): 修复 MicrosoftLoginView 字符串字面量换行导致的编译错误`），主理人与 QA 各自核对一致。
- 云端 CI：`build-ios.yml` / `workflow_dispatch` → run **`53268909372`**（第 68 次运行，`macos-15`，2027-01-02T07:55:09Z 创建、08:00:11Z 更新，**总耗时 4m54s**，`conclusion=success`），head `8df4f9b`。

### 8.2 步骤结果与断言结果

| # | 步骤 | 结果 |
|---|---|---|
| 1–3 | Set up job / Checkout / Install XcodeGen | ✅ |
| 4 | **Protocol loopback self-test** | ✅ `SUMMARY  断言 88 项，失败 0 项` + `PROTOCOL TEST OK` |
| 5–11 | Fetch embedded runtime assets（12 项固定 SHA-256）/ Fetch Amethyst（固定 commit + SHA-256）/ JNI 桥（R2.2）/ Amethyst 原生桥（R2.3）/ Setup JDK 8 / patched Java launchers（R3）/ Generate Xcode project | ✅ |
| 12 | **Build and archive (unsigned)** | ✅（Round 2 在此中断，本轮通过） |
| 13 | **Package unsigned IPA with ldid** | ✅ |
| 14 | **Verify embedded runtime in IPA payload** | ✅ |
| 15 | List export result | ✅ |
| 16 | **Upload IPA artifact** | ✅ |
| 17–19 | Post JDK 8 / Post Checkout / Complete job | ✅ |

- **主步骤 16 条全部 success**（11 → 16 的 4 条 IPA 步骤在 Round 1/2 均为 `skipped`，本轮首次真正执行并通过）。
- **断言结果**：日志 `PASS` 行计数 **88**，`SUMMARY  断言 88 项，失败 0 项`，`PROTOCOL TEST OK`。构成仍为 协议/隧道/陶瓦回环 **20** + `ParitySelfTest` **68**；Round 1 唯一失败项（愚人节规则命中）与 Round 2 修复项（`a_or_b` 后缀判定）本轮持续 PASS，无回归。

### 8.3 IPA 校验值（主理人下载产物 + QA 独立复核）

| 项目 | 值 | 核对 |
|---|---|---|
| 路径 | `/workspace/FCL-CE-0.4.0.ipa` | QA 实测存在 |
| 字节数 | **232,998,245** | QA `ls -l` 一致 |
| SHA-256 | **`a48f9e3ff4b76ad0b86457ac48ffa037f721901c1c8f95d9480bc1731a02f8c4`** | QA `sha256sum` 一致 |
| zip 条目数 | **482** | QA `unzip -Z1` 计数一致 |
| `Payload/FCL-CE.app/Info.plist` | `CFBundleShortVersionString=0.4.0`、`CFBundleVersion=45`、`MinimumOSVersion=15.0`、`CFBundleIdentifier=com.fclce.ios` | QA 从包内解出 plist 用 `plistlib` 逐项读取，四项全部一致 |
| 内置 Runtime 文件数 | **453**（`Payload/FCL-CE.app/Runtime/**`） | QA 独立计数一致 |
| 签名 | **ldid 无签名侧载包**：包内无 `_CodeSignature/CodeResources`（`unzip -Z1 \| grep -i _CodeSignature` 零命中），与历史 IPA 一致 | ✅ |
| CI 打包后校验（步骤 14 日志摘要） | JRE 套数 4、渲染库顶层条目 7、Runtime Mach-O **177** 个、`libfclcebridge.dylib` 69,520 B、`libfclceamethyst.dylib` 95,376 B（`[arm64]`，导出符号 / 无 libglfw 依赖 / rpath / GPL-3.0 全文齐全）、主二进制含 `LC_RPATH @executable_path/Runtime/renderers`、`patchjna_agent.jar` 37,512 B 与 3 个 patched jar 齐全、`runtime-manifest.json` `nativeBridge` 段完整 | ✅ |

### 8.4 仍未真机验证项（如实标注，不作为验收通过项）

以下 8 项**全部未经真机 / 模拟器验证**（承 §5，本轮无任何真机执行）：

1. 微软设备码真实登录（含浏览器确认、`authorization_pending`/`slow_down`/`expired_token`/`access_denied`）与 `refresh_token` 全链路、XSTS `XErr` 33/38/35/27 真实响应与 401 兜底。
2. 外置 authlib-injector 真实服务器的 `authenticate`/`refresh`/`validate` 与多角色选择落库。
3. 版本清单 官方 → BMCL → 磁盘缓存 三级回退的真实网络行为、真实版本 JSON 下载与父版本继承链、jar/库存放落盘校验。
4. Keychain 双令牌（`accessToken` + `refreshToken`）在无签名侧载环境下的降级路径及旧存档迁移。
5. SceneKit 皮肤纹理加载、Steve/Alex 几何与「占位」切换的真机渲染、`.fileImporter` 选图与文件访问权限。
6. 三栏（≥700pt）/ iPhone 竖屏折叠卡片条在 iPad 与 iPhone 各尺寸的实际布局与切页动画。
7. `.minecraft` zip 导入、公告隐藏持久化、控制器布局/分享、红石/陶瓦联机真实公网连通与 Minecraft 客户端加入。
8. **游戏运行时**：`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`isGameRuntimeReady()` 仍恒 `false`；JIT / JNI 桥 / MetalANGLE / 输入注入均未在真机验证 —— **本版仍不能进游戏**。App Store 签名链路与真机 `xcrun devicectl` 安装同样未验证（当前产物为 ldid 无签名侧载包）。

### 8.5 Round 3 最终路由判定

- **最终路由：NoOne（全部测试通过，无需再改源码或测试）**。
- 判定依据：断言 88/88 全通过、`xcodebuild archive` 与 IPA 打包/包内校验/上传全部成功、最终 IPA 的大小 / SHA-256 / 结构 / 包内 `Info.plist` / 签名形态全部经 QA 独立复核一致；Round 1（源码假阳性根因 `VersionCatalog.swift:154`）与 Round 2（源码编译阻断 `MicrosoftLoginView.swift:103-104`）两项缺陷均已修复且无回归。
- 遗留（不阻断发布、不转 Engineer）：
  1. §8.4 的 8 项真机/真服验证待有物理设备时执行；
  2. `docs/ios-parity-checklist.md` A-05「校验 64×64 / 64×32」与 `SkinPreviewService.saveLocalSkin` 实际未限尺寸的**文案不一致**（承 Round 1，非阻断，建议后续统一文案或补尺寸校验）；
  3. `RuntimeBridge.start()` 恒失败属**已知设计边界**，不在本版验收范围。
- 纪律声明：本轮 QA 仅读取源码与校验产物，**未修改任何源码、CI 脚本或安卓工程文件**；所有数据均来自实际命令与云端日志。
