# 云端编译并安装 IPA（FCL-CE iOS 骨架）

本工程不含 Xcode 工程文件，由 **XcodeGen** 依据 `project.yml` 在云端生成，因此可直接在 Linux 上维护源码，编译交给 GitHub 的免费 macOS runner。

## 一、把工程推到自己的 GitHub 仓库

1. 在 GitHub 新建一个仓库（例如 `fcl-ce-ios`）。
2. 将本目录 `FCL-iOS/` 的内容推到仓库根目录（**根目录需能看到 `project.yml`**）：

```bash
cd /path/to/FCL-iOS
git init
git add .
git commit -m "feat: FCL-CE iOS 启动器骨架（T01/T02）"
git remote add origin https://github.com/<你的用户名>/fcl-ce-ios.git
git branch -M main
git push -u origin main
```

> 仓库需为公开或私有均可；Actions 对私有仓库也提供每月免费额度，个人用量足够。

## 二、在 Actions 页触发构建

两种触发方式任选其一：

- **手动触发**：打开仓库 → `Actions` 标签 → 左侧选择 `Build FCL-CE iOS IPA` → 点击 `Run workflow` → 选择分支 → 再次点击 `Run workflow`。
- **打标签触发**：

```bash
git tag ios-0.2.6
git push origin ios-0.2.6
```

流水线步骤：`checkout` → `brew install xcodegen` → `Protocol loopback self-test`（协议回环自测）→ `Fetch embedded runtime assets (pinned SHA-256)`（**v0.3.4 R1 新增**：按固定 SHA-256 下载 12 项运行时资产并解压到 `runtime-build/runtime/`）→ `Build first-party JNI bridge dylib (R2.2)`（**v0.3.6 R2.2 新增**：用 `xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -dynamiclib -fobjc-arc -install_name @rpath/libfclcebridge.dylib` 编译 `Tools/graphics-bridge/src/*.m` 到 `runtime-build/runtime/bridge/libfclcebridge.dylib`，并 `nm -gU` 校验 10 个导出符号）→ `xcodegen generate --spec project.yml` → `xcodebuild archive`（彻底禁签名）→ `brew install ldid` + 手动打包 `Payload/` + `ldid` 注入 entitlement + 把 `runtime-build/runtime` 拷成 `FCL-CE.app/Runtime` + 对 `Runtime/**` 逐个 `ldid -S` + `zip` 成 IPA → `Verify embedded runtime in IPA payload`（R1 新增：校验 JRE 版本/关键库、LWJGL jar 与 natives、渲染器文件、arm64、无 Lucida；R2.1 新增：校验 `$APP/JliSelfCheck/fclce/Bootstrap.class` 存在且非空并打印字节数；R2.2 新增：校验 `Runtime/bridge/libfclcebridge.dylib` 存在/非空/架构与 10 个导出符号、`JliSelfCheck/fclce/bridge/{NativeBridge,InputSink,GraphicsBridgeProbe}.class` 非空、App 主二进制 `otool -l` 含 `LC_RPATH Runtime/renderers`）→ 上传 IPA。

> **R1 运行时资产是什么**：4 套 JRE（8/17/21/25）+ 3 套 LWJGL（3.3.3/3.3.6/3.4.1）+ 5 类渲染库（GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virglrenderer）= 12 项，由 CI 从 `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108` 与 Amethyst-iOS 固定 commit `f98c413` 拉取，逐项固定 SHA-256 校验（不匹配即中止构建）。仓库不含任何二进制。逐项清单、落点与校验值见 **`docs/RUNTIME_ASSETS.md`**。
>
> **R1 的诚实边界（历史）**：内置 ≠ 可运行。R1 只完成打包；自 v0.3.5 R2.1 起内置 JRE 已进入 JNI/JLI 自检链路（未真机验证）；v0.3.6 R2.2 起图形桥接入第一方 JNI 桥的 7 库 dlopen/符号探测、MetalANGLE EGL 初始化探测与 JVM 内 native→Java 输入回环自检（Swift 侧推送接口已导出但本轮未启用——JLI 返回前 JVM 已销毁；同样未真机验证，**不创建表面/GL 上下文、不注入游戏**），但图形表面与转译渲染、输入注入、游戏启动仍未接通、真实 `.minecraft` 安装也未接通；**本版依旧不能进游戏，也未在任何真机验证**。上传的 IPA 解压后约 +500MB 量级（`Runtime/` 体积以 CI「汇总」步骤打印为准），产物名不变：artifact `FCL-CE-IPA`，包内 `FCL-CE.ipa`。

> **构建原理**：不走 `xcodebuild -exportArchive`（该流程会去找真实 Team ID 的 Distribution 证书与描述文件，无 Apple 账号时必然失败）。改为 archive 阶段 `CODE_SIGNING_ALLOWED=NO` 产出未签名 `.app`，手动装入标准 IPA 结构 `Payload/`，再用 `ldid -SFCL-CE.entitlements`（`-S` 与路径间不能有空格）为二进制注入 `get-task-allow` 并做 ad-hoc 签名。全程无需 Apple 账号、证书或描述文件。

## 三、下载 IPA

构建完成后，进入该次 run 页面，在页面底部 `Artifacts` 区域下载 `FCL-CE-IPA`（是一个 zip），解压得到 `FCL-CE.ipa`。

> 该 IPA 已由 `ldid` 注入 JIT entitlement 并完成 ad-hoc 签名，可直接用 TrollStore 安装。v0.3.4 R1 起包内另含 `Runtime/`（JRE + LWJGL + 渲染库 + 许可文本 + `runtime-manifest.json`，解压约 500MB 量级），首次安装与覆盖安装的耗时/占用都会明显上升。

## 四、用 TrollStore 安装

1. 先在你的设备上安装 TrollStore（请用与系统版本匹配的官方安装方式）。
2. 把 IPA 通过 AirDrop / 文件 App / 本地服务器传到设备。
3. 在「文件」App 中长按 IPA → 分享 → 选择「用 TrollStore 打开」→ 点击安装。
4. 安装后在桌面打开 FCL-CE，应能看到启动/版本/下载/管理/账户/联机/工具/设置 8 个 Tab 与「仅启动器模式」提示。

### 支持系统与替代方案

| 系统版本 | 方案 |
|---|---|
| iOS 14.0β2 – 16.6.1、16.7 RC（20H18）、17.0 | TrollStore 永久签，自动 JIT，体验最佳 |
| iOS 16.7.x（不含 RC）、17.0.1+（含 18/26 系列） | **TrollStore 永不支持**；需用 AltStore / SideStore 每 7 天重签，并配合外接电脑开启 JIT（AltJIT / SideJITServer + pymobiledevice3） |

> iOS 17.0.1+ 的 JIT 需外接电脑：17.0–17.3 走 legacy RSD 隧道，17.4+ 走 lockdown 隧道，且需在「设置 → 隐私与安全性 → 开发者模式」开启开发者模式。

## 五、已知限制（诚实声明）

- 本交付为**功能完整的启动器 + 运行时框架**：UI、数据层、版本/下载、管理域、账户/联机/设置/工具均已实现（Batch A–D）。
- **运行时资产已随包内置（v0.3.4 R1），但运行时未接通**：`Runtime/` 内有 4 套 JRE（8/17/21/25）、3 套 LWJGL（3.3.3/3.3.6/3.4.1）、5 类渲染库（GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virglrenderer）与许可文本、`runtime-manifest.json`；**v0.3.5 R2.1 起内置 JRE 已进入 JNI/JLI 自检链路**（`Runtime/BundledJavaRuntime.swift` + `Runtime/JliLauncher.swift`，`JliSelfCheck/fclce/Bootstrap.class` 随包），**v0.3.6 R2.2 起图形桥接入第一方 JNI 桥**（`Runtime/bridge/libfclcebridge.dylib` + `JliSelfCheck/fclce/bridge/*.class` + `Runtime/GraphicsBridge.swift` + `Runtime/JniBridge.swift`，只做 7 库 dlopen/符号探测、MetalANGLE EGL 初始化探测与 JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用），**不创建表面/GL 上下文、不注入游戏**），但**均未真机验证**（模拟器/无 JIT 会失败，真机需侧载并开启 JIT/TX）；**游戏启动/图形表面与转译渲染（`GraphicsTranslationChain.integrated` 仍 `.notIntegrated`）/输入注入（`injectionEnabled=false`）仍未接通**，M4/M5 仍只是纯原创代码链路（`RuntimeBridging` / `RuntimeCapability` / `JitManager` / `MetalSurface` / `InputBridge` / `KeycodeMap` / `RendererPolicy` / `GameSurfaceHostingView` / `MinecraftDirectoryLayout` 等）。点击启动只会显示「仅启动器模式」提示，不会运行 Minecraft。
- `Runtime/Vendor/**` 仍只是五类开源运行时组件的规范骨架（`README.md` / `VERSION` / `NOTICE`），**仓库内不含任何二进制或源码**；二进制由 CI 注入 IPA 的 `Runtime/`，不入库。
- 令牌交换 / 刷新（微软、外置）与 classpath 展开 / 主类确定标注为 `TODO(runtime spike)`，需真机联调。
- 当前沙箱为 Linux，无 macOS/Xcode，**IPA 未在本地编译验证**；所有 iOS 行为以云端构建与真机结果为准。R1 新增的两项内核 entitlement（`extended-virtual-addressing` / `increased-memory-limit`）是否被侧载环境接受同样未经真机确认。
- 侧载、JIT 引导与更新提示的完整说明见 `docs/DISTRIBUTION.md`；内置资产清单、第一方 JNI 桥导出符号与 LWJGL natives 平台事实表（`libglfw` 等为 macOS 构建、iOS 不可加载）见 `docs/RUNTIME_ASSETS.md` §2.4。
- **v0.3.6 R2.2 新增限制**：`Tools/graphics-bridge/include/{jni.h,jni_md.h}` 为构建期 OpenJDK 8u 头文件（`GPL-2.0-only WITH Classpath-exception-2.0`，**不进 IPA**）；第一方 JNI 桥 dylib 只在 CI 编译，本地 Linux 沙箱无法编译 `.m`，仅做过 `clang -fsyntax-only -x objective-c` 语法校验。
- **法务**：R1 起 IPA 内含第三方二进制，用户 2026-12-26 明确选择「JRE 与渲染器全部内置」并覆盖既有 Gate 1.5「JRE 不进 IPA」；OpenJDK GPL-2.0-only 与 GPL-3.0 兼容风险、GPLv2 §3 源码/要约义务**均未消除**，**仅侧载、不进 App Store**，对外分发前须律师书面复核（见 `docs/legal-openjdk-review.md` 第六节）。

## 六、合规与署名

GPL-3.0；社区非官方版，与 FCL-Team 官方无关。原项目署名 FCL-Team。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5

> v0.3.4 R1 起 IPA 内已内置 12 项第三方运行时资产（JRE / LWJGL / 渲染库），许可文本随包落盘于 `Runtime/licenses/`；法务状态与待办（GPL-2.0-only 与 GPL-3.0 兼容风险、GPLv2 §3 源码/要约义务、Gate 1–3 其余项）见 `docs/THIRD_PARTY_NOTICES.md`、`docs/legal-openjdk-review.md` 第六节。仅侧载分发，不进 App Store。
