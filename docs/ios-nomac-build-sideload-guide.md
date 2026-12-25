# FCL-CE iOS 无 Mac 全链路指南（编译 → 侧载 → JIT → 真机验证）

> 社区开发非官方版，与 FCL-Team 官方无关；GPL-3.0，保留 FCL-Team 署名。洁净室原创 Swift。
> 核实日期：2026-12-25。

## 结论先行

**开发、编译、签名、侧载、开启 JIT 全链路都不需要 Mac。** 唯一需要的 Apple 硬件是**一台 iPhone（真机）**——这与是否有 Mac 无关。

| 环节 | 是否需要本地 Mac | 我们现状 |
|---|---|---|
| 写 Swift / SwiftUI 代码 | 否 | Linux 沙箱编辑，代码在 `yuanshen20262026-create/fcl-ce-ios` |
| 编译 arm64 IPA | 否 | GitHub Actions `macos-latest` 云端编译，已多轮 `ARCHIVE SUCCEEDED` |
| 签名 + 注入 JIT 权限 | 否 | `ldid -SFCL-CE.entitlements` 注入 `get-task-allow`，ad-hoc 签名 |
| 侧载到 iPhone | 否 | TrollStore / SideStore / AltStore / Sideloadly 均支持 Windows 或纯 iPhone |
| 开启 JIT | 否 | TrollStore 自动；或 SideStore + StikDebug |
| 真机运行验证 | 需要一台 iPhone | 属外部实物条件，暂无 |

## 一、编译：早就在云端，无需本地 Mac

Xcode / `xcodebuild` / `codesign` 只能在 macOS 运行，所以"无 Mac"方案本质是**借云端 Mac**。我们已用 GitHub Actions 的 `macos-latest`（免费、无需 Apple 账号），`.github/workflows/build-ios.yml` 已完成：

- `xcodegen generate --spec project.yml` 生成工程
- `CODE_SIGNING_ALLOWED=NO clean archive` 免账号编译
- 手动组装 `Payload/FCL-CE.app` + `ldid -SFCL-CE.entitlements` 注入 `get-task-allow` 并 ad-hoc 签名 → `FCL-CE.ipa`

触发方式（无需本地 Mac，任意能联网的设备即可）：

```bash
POST https://api.github.com/repos/yuanshen20262026-create/fcl-ce-ios/actions/workflows/build-ios.yml/dispatches
{"ref":"main"}
```

备选：若将来需要交互式 Xcode / 真机调试，可按小时租云端 Mac，例如 NoMac.app（Apple M 系列、预装 Xcode 27、$0.90/小时按分钟计费，[nomac.app](https://nomac.app/)，2026-12 核实）；或 Xcode Cloud（2026-06 起无需加入 Apple Developer Program 即可配置构建测试，[Apple Xcode 更新文档](https://developer.apple.com/cn/documentation/updates/xcode)）。当前免费 GitHub Actions 已够用，无需额外付费。

## 二、侧载 + JIT：Windows 电脑或纯 iPhone 即可，不需要 Mac

**关键前提**：Amethyst / Air / PojavLauncher_iOS 等 Java 版启动器都明确要求 `com.apple.security.get-task-allow` 权限（JIT 前置），因此**不支持共享分发证书签名服务**（如 Scarlet iOS）——必须用 TrollStore、SideStore、AltStore 或 Sideloadly（开发证书/漏洞签名）。我们的 IPA 已用 `ldid` 注入 `get-task-allow`，满足该前提。

| 方案 | 支持 iOS | 需要电脑 | 需要 Mac | JIT | 签名有效期 |
|---|---|---|---|---|---|
| **TrollStore（首选）** | 14.0–16.6.1、16.7 RC、17.0 | 否（装好后） | 否 | 自动启用、放宽内存 | 永久 |
| **SideStore + StikDebug** | 14+（StikDebug 用于 17.4+） | 仅首次（Windows 装 iTunes + iloader） | 否 | StikDebug 自动启用 | 7 天，iPhone 上自刷新 |
| **AltStore + AltServer** | 14+ | 需要（Windows 或 Mac） | 否 | AltServer 启用 | 7 天，Wi-Fi 刷新 |
| **Sideloadly** | 14+ | 需要（Windows 或 Mac） | 否 | 需配合 JIT 工具 | 7 天，手动重签 |

来源：[免费 iOS 侧载工具对比 2026 版](https://scarletios.com/zh-cn/free-sideloading-tools-compared-2026-edition-zh-cn/)、[Amethyst iOS 安装指南（2026-10-27 核实）](https://scarletios.com/zh-cn/minecraft-java-edition-on-iphone-amethyst-zh-cn)、[PojavLauncher iOS 安装页](https://pojav.skycraft.cn/INSTALL)、[Geode iOS 5 大侧载方案对比](https://blog.gitcode.com/5946704057ece1369b141ac3a825046d.html)。

### 路线 A：TrollStore（最省事，无需电脑与 Mac）

1. 确认 iPhone 系统版本在 14.0–16.6.1 / 16.7 RC / 17.0（设置 → 通用 → 关于本机）；**不要升级系统**，苹果已在 16.7 / 17.0.1 修复 CoreTrust 漏洞。
2. 按官方项目安装 TrollStore（[github.com/opa334/TrollStore](https://github.com/opa334/TrollStore)）。
3. 下载 `FCL-CE-0.2.9.ipa`，在系统分享菜单选「用 TrollStore 打开」安装。
4. TrollStore 自动启用 JIT 并放宽内存上限，无需开发者账号、无需电脑、永不吊销。

### 路线 B：新系统（iOS 17.4+ / 18 / 26）走 SideStore + StikDebug

1. 在 **Windows 电脑**（装 iTunes）+ iPhone 上，用 iloader 首次安装 SideStore 并放置配对文件（LocalDevVPN）；全程不需要 Mac。
2. 用 SideStore 安装 `FCL-CE-0.2.9.ipa`。注意必须是开发证书签名（含 `get-task-allow`），SideStore 满足。
3. 安装 StikDebug 并放置配对文件；连接 LocalDevVPN 后，StikDebug 选「按应用连接」→ FCL-CE，以启用 JIT 启动。
4. 免费 Apple ID 证书 7 天过期，每周连 LocalDevVPN 后在 SideStore 点「Refresh All」；建议注册一个专用新 Apple ID 用于侧载，避免影响主账号。
5. 若遇内存上限不足，Amethyst 社区用 GetMoreRam 提高侧载应用内存限制（需登录 Apple ID 修改 App ID 权限）。

## 三、当前 IPA 的真实状态与边界

- 产物：`FCL-CE-0.2.9.ipa`，686,203 字节，SHA-256 `58b2fedde5b96da528150810e85f9250186c434280494eb76e2c4ba9296bb0df`，bundle id `com.fclce.ios`，已注入 `get-task-allow`。
- **已实现**：启动器层 105 项 + T03 M2（Metal 真实成帧、JIT 真探测、输入事件管线、运行时自检）+ M3 前置（JRE 资产清单/校验、真实 JVM 参数拼装、自检资产卡片）。
- **未实现（M3–M5）**：JNI 拉起 `libjvm.dylib`、LWJGL→Metal 显示桥、图形转译、输入注入、加载 `.minecraft`。因此即便完成无 Mac 侧载并开启 JIT，当前版本仍是「启动器 + Metal 自检」，**不能进游戏**。
- 同类开源项目（Amethyst / Air / PojavLauncher_iOS，均 GPL-3.0）已跑通完整链路，可作为架构参考与隔离 Vendor 运行时依赖的来源；本工程启动器层保持洁净室原创，不拷贝其源码。

## 四、一句话路线

无 Mac 不是障碍：编译走 GitHub Actions（已在用），侧载与 JIT 走 TrollStore 或 SideStore+StikDebug（Windows 电脑或纯 iPhone 即可），唯一的物理前提是**一台 iPhone**。拿到真机后可先用本 IPA 验证 M2 的 Metal 纯色帧与 JIT 探测，再按 `ios-runtime-t03-plan.md` 逐级推进 M3–M5。
