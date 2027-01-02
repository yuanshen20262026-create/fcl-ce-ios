# FCL-CE（iOS 社区非官方版）

> **社区开发非官方版，与 FCL-Team 官方无关。** 本项目为独立洁净室实现的启动器，遵循 GPL-3.0，保留 FCL-Team 署名。
>
> 官方地址：<https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5>

## 最新版本状态（v0.4.0「全量对齐安卓版」，IPA 0.4.0 / 构建 45）

> 本节为最新状态的追加记录，下方既有章节（含 v0.3.6 R2.2 的历史描述）**保留不改**。

- **版本清单与安装器打通**：新增 `Core/Models/VersionCatalog.swift`（四类过滤器 / 渠道归一 / 愚人节识别 / `publishedAt` 倒序，**不设条数上限**，每版保留真实 `url`）与 `Core/Services/VersionCatalogService.swift`（**官方 `piston-meta` → BMCL 镜像 → 磁盘缓存** 三级回退）；安装器（下载页「游戏」标签 / `VersionInstallView`）给出真实版本列表并可用真实版本 JSON 安装（JSON + 父版本 JSON + jar + 库入队并校验落盘 + 注册实例）。`placeholder`、`.prefix(100)`、`PlayerN` 默认名等遗留占位已全仓消除。
- **UI 与安卓版逐页对齐**：新增自绘三栏壳 `Features/Shell/ShellContainerView.swift` / `ShellRightColumn.swift`（根视图**无 `TabView`**，也不用 iOS 16+ 的 `NavigationSplitView`）；宽 ≥ 700pt（iPad / 横屏）为「侧边栏 + 内容 + 右列（约 25%）」三栏，iPhone 竖屏为「侧边栏 + 内容区」并把右列卡片折叠进启动页顶部。侧边栏严格 **6 项 + 返回**（启动 / 管理 / 下载 / 控制器 / 联机 / 设置 + 返回），**账户与版本入口走右列卡片**（点击进账户页 / 版本页，版本卡齿轮进实例设置）；「管理」在无选中实例时按安卓行为跳版本页并提示「尚无选中实例」。启动 / 管理 / 下载 / 控制器 / 联机 / 设置 / 账户 / 版本 8 页逐页按安卓分区重做（管理 8 分区、下载 8 等宽标签、设置 4 分区、联机左列三入口）。
- **三类账户登录全部打通**：微软正版走设备码 OAuth（`Core/Services/AuthProtocol.swift` 纯协议层 + `MicrosoftAuthService.swift` 五段交换 `xbox/xsts/minecraft/ownership/profile` + 轮询可取消 + `refreshToken` 入 Keychain），`AuthService.refresh` 按账户类型分派；外置 authlib-injector（服务器管理、令牌写入账户数据、2+ 角色单选、`refresh` 真实请求）；离线账户（命名 + 本地皮肤编辑 Steve / Alex + 预览，无皮肤时标注「占位」不伪造纹理）。
- **凭据边界不变**：包内**不内嵌**任何微软 Client ID / secret，设置页「启动器」分区提供 Client ID 填写入口；token / refreshToken 只落本地 `AccountStore` / Keychain，**不写入任何日志、断言或崩溃报告**。
- **诚实边界不变**：`RuntimeBridge.start()` 仍恒失败、`status()` 仍 `.notIntegrated`、`isGameRuntimeReady()` 仍 `false`，**本版仍不能进游戏**。GPL-3.0 与 FCL-Team 署名、官方地址保留（「社区非官方版」声明不变）。
- **未验证**：本地 Linux 沙箱无 Xcode / `swiftc`，本轮**只做静态审查**（云端 GitHub Actions 未跑），微软 / 外置服务器真实登录、真实版本清单与下载、Keychain 双令牌降级、三栏与竖屏折叠的实际布局**均未真机验证**。
- **CI 改动极简**：`.github/workflows/build-ios.yml` 只在现有 `Protocol loopback self-test` 步骤的 `swiftc` 白名单追加 3 个纯 Foundation 文件（`VersionCatalog.swift` / `AuthProtocol.swift` / `ShellModels.swift`）与 `Tools/protocol-test/parity-selftest.swift`（不新增 step），新增 68 项 CI 断言，既有 206 项应用内断言未改。
- 详单与逐项状态见 `docs/ios-parity-checklist.md`（§20），需求与裁决见 `docs/ios-android-full-parity-prd.md`，设计与任务见 `docs/ios-android-full-parity-design.md`。

## 一、这是什么

FCL-CE 的 iOS 适配工程：启动器层已实现全部 8 个功能页与数据层（Batch A–D），运行时层已实现 M2–M5 的纯原创代码链路，**v0.3.4 R1 起运行时二进制随 IPA 内置**，**v0.3.5 R2.1 起内置 JRE 进入 JNI/JLI 自检链路**，**v0.3.6 R2.2 起图形桥接入第一方 JNI 桥（7 库 dlopen/符号探测 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检，Swift 侧推送本轮未启用）**，云端可编译出 IPA：

- Swift + SwiftUI，MVVM + 分层（`Features / Core / Runtime / Vendor`）。
- 最低 iOS 15（TrollStore 主力区间），不使用 SwiftData（避免 iOS 17+ 依赖）。
- 持久化用 Codable + JSON 原子写入（先写 `.tmp` 再 rename）。
- 由 XcodeGen 生成工程，云端 GitHub Actions 编译并导出 IPA。

**当前状态（v0.3.6 R2.2，历史记录；最新状态见上方「最新版本状态（v0.4.0）」）**：启动器层功能完整（启动/版本/下载/管理/账户/联机/工具/设置 8 个 Tab，其中联机已在 v0.3.3.1 做到真实可用）；运行时资产已随 IPA 内置——4 套 JRE（8/17/21/25）、3 套 LWJGL、5 类渲染库共 12 项由 CI 按固定 SHA-256 下载校验后注入 `Runtime/`。**R2.1 把内置 JRE 真正接入可执行的自检链路**：JNI 自检改用 `Runtime/java_runtimes/java-*-openjdk` 部署计划并追加 `-Djava.home`；新增 `JliLauncher` 通过 `dlopen(libjli) → JLI_Launch` 启动随包最小主类 `fclce.Bootstrap`（单进程仅一次）。**R2.2 把图形桥接到「第一方 JNI 桥 + 库加载/符号解析 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用）」这一层**：CI 编译 `Runtime/bridge/libfclcebridge.dylib`（`Tools/graphics-bridge/**` 原创源码），JLI 以 `fclce.bridge.GraphicsBridgeProbe` 为最小主类在 JVM 内对 7 个内置渲染库做 `dlopen`/`dlsym`、对 MetalANGLE 做 EGL 初始化探测，并在 JVM 内用 `nativeInputSelfTest` 把输入事件回环进 Java `fclce.bridge.InputSink`（Swift 侧推送接口已导出但本轮未启用：JLI 同步返回前 JVM 已 `DestroyJavaVM`，探针 `main` 返回前调 `NativeBridge.nativeShutdown()` 清空 C 状态；R2.3 常驻 JVM 后接通）。**R2.2 明确不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer、不注入游戏、不启动游戏**；**游戏启动、图形表面与转译渲染、输入注入、真实 `.minecraft` 安装仍未接通，且全部未真机验证**（LWJGL 自带 `libglfw` 等为 macOS 构建、iOS 不可加载）；点击启动仍只会显示「仅启动器模式」提示页。**本版仍不能进游戏**，不假装已实现游戏运行。

> R1（v0.3.4）把运行时资产按固定校验值打进 IPA（解压后约 +500MB 量级，产物名不变）；R2.1（v0.3.5）让内置 JRE 进入 JNI/JLI 自检代码路径（尚未真机验证）；R2.2（v0.3.6）让图形库/EGL/JVM 内 native→Java 输入回环自检进入 JVM 内自检代码路径（Swift 侧推送本轮未启用）（同样尚未真机验证，且不建表面/上下文、不注入）。清单、落点、校验值、桥导出符号与 CI 校验项见 **`docs/RUNTIME_ASSETS.md`**（含 §2.4 第一方 JNI 桥与 LWJGL natives 平台事实表）；对应的法务变化见 `docs/THIRD_PARTY_NOTICES.md` 与 `docs/legal-openjdk-review.md`。

## 二、原创边界声明

- 启动器层（本工程全部 Swift 代码）为**洁净室原创**：从需求与公开数据格式反推设计，不打开、不拷贝、不翻译 FCL Android 侧源码。
- 类型 / 方法名均独立设计，不与 Android 源码逐字对应。
- 运行时层作为未来隔离的开源基础设施依赖放在 `Runtime/Vendor/**`（仅规范骨架，仓库内不含二进制）；**v0.3.4 R1 起，第三方运行时二进制由 CI 按固定 SHA-256 下载并注入 IPA 的 `Runtime/` 目录（仓库不存二进制）**，清单见 `docs/RUNTIME_ASSETS.md`。
- 详见 `FCL-iOS-CONTRIBUTING.md` 与 `docs/THIRD_PARTY_NOTICES.md`。

## 三、目录结构

```
FCL-iOS/
├── project.yml                     # XcodeGen 配置（含 scheme FCL-CE）
├── FCL-CE.entitlements             # get-task-allow + JVM 内存/地址空间 entitlement（需侧载环境）
├── App/                            # @main 入口、根视图、Info.plist
├── Core/
│   ├── Models/                     # Codable 领域模型（9 个）
│   ├── Stores/                     # JSON 原子写入 CRUD（6 个）
│   ├── Services/                   # 版本/下载/解析/启动/诊断/联机隧道
│   └── Utils/                      # Paths / AtomicFile / Logging / Hashing / 自检断言
├── Features/                       # 八个功能页 SwiftUI 视图 + 运行时自检页
├── Runtime/                        # 运行时封装层 + EmbeddedRuntimeInventory（12 项内置资产清单）
│   └── Vendor/                     # 第三方依赖隔离目录（仅规范骨架，无二进制）
├── Resources/Assets.xcassets/      # 图标资源
├── Tools/protocol-test/            # CI 协议回环自测（不进入 App target）
├── Tools/graphics-bridge/          # 第一方 JNI 桥源码（.m/.h/java）+ 构建期 OpenJDK jni.h（不进 App target / 不进 IPA）
├── Tools/jli-selfcheck/            # JLI 最小自检主类源码（不进 App target）
├── docs/                           # BUILD_IPA.md / DISTRIBUTION.md / RUNTIME_ASSETS.md /
│                                   # THIRD_PARTY_NOTICES.md / legal-openjdk-review.md / 清单等
└── .github/workflows/build-ios.yml # 云端编译导出 IPA（含资产固定 SHA-256 下载与打包后校验）
```

## 四、编译方式

### 本地 macOS

```bash
brew install xcodegen
cd FCL-iOS
xcodegen generate --spec project.yml
open FCL-CE.xcodeproj
```

Xcode 中选择 scheme `FCL-CE`，Target 选任意 iOS 15+ 模拟器或真机即可编译运行。

### 云端（无 Mac 环境推荐）

把本目录内容推到自己的 GitHub 仓库，在 Actions 页手动触发 `build-ios`，或推送 `ios-*` 标签触发，run 完成后下载 `FCL-CE-IPA` artifact。完整步骤见 `docs/BUILD_IPA.md`。

> 注意：v0.3.4 R1 起，构建流程会按固定 SHA-256 从上游下载运行时资产（约 500MB 级解压体积），因此单次构建耗时与产物体积都明显上升；**网络必须能访问 GitHub Releases / raw.githubusercontent.com**，校验值不匹配会直接失败中止。

## 五、验证状态（如实标注）

- 当前开发沙箱为 Linux，**无 macOS / Xcode / iOS SDK**，因此**未在本地编译、未签名、未真机验证 IPA**。
- Swift 语法按 iOS 15 + Xcode 15（Swift 5.9）约束编写，需以云端构建与真机结果为准。
- v0.3.2 边界：`Compression` 的 `COMPRESSION_ZLIB` inflate/deflate 真机兼容性待确认（游戏规则写盘前有压缩自检兜底）；
  `KeychainStore` 在无签名/ad-hoc 环境下可能失败，`AccountStore` 会自动回退 JSON 明文（保留令牌不丢）并在日志标注；
  资源包/光影扫描只读清单与语言文件，不解析图像/GLSL；本轮仍为启动器层，不能进游戏。
  详见 `docs/ios-parity-checklist.md`。
- v0.3.3.1 边界：多人联机（红石 + 陶瓦 iOS 特供兼容模式）**真实可用**——红石主机侧隧道由纯 Swift
  实现（`HongshiTunnelEngine`：节点主机 8080 控制 / 8000 数据 → 本机 `127.0.0.1:游戏端口`），
  陶瓦「iOS 特供兼容模式」复用该隧道实现开房/加入（`FCLI1-…` 邀请码），仅 FCL-CE iOS 之间互通，
  **非官方 Terracotta / EasyTier 协议、官方陶瓦网络不互通**；不打包 hongshic / Terracotta / EasyTier
  第三方二进制。协议已用本地模拟中继回环端到端验证（CI 每轮运行），公网节点现场连通与真实
  Minecraft 客户端加入仍待真机；游戏本体运行仍需运行时（真机）。详见 `docs/ios-parity-checklist.md` §17.4。
  （历史：v0.3.3 的启动器层降级状态见 §17.3。）
- v0.3.4 R1 边界：**JRE 与渲染器已随 IPA 内置**（4 套 JRE 8/17/21/25 + 3 套 LWJGL 3.3.3/3.3.6/3.4.1 +
  5 类渲染库 GL4ES/MetalANGLE/MoltenVK/OSMesa·Zink/virgl = 12 项，CI 按固定 SHA-256 下载校验后注入
  `Runtime/`，解压后约 +500MB 量级，产物名不变）。但 **图形转译桥、输入注入桥均未接通**（R2.1 起 JLI
  最小启动链路已实现，见下条），真实 `.minecraft` 安装也未接通：`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、
  `isGameRuntimeReady()` 仍恒 `false`，**本版仍不能进游戏、未真机验证**（`FCL-CE.entitlements` 新增的两项
  内核 entitlement 是否被侧载环境接受也未经真机确认）。法务上：用户 2026-12-26 明确选择「JRE 与渲染器
  全部内置」，**覆盖了既有 Gate 1.5「JRE 不进 IPA」**；OpenJDK GPL-2.0-only 与 GPL-3.0 的兼容风险、
  GPLv2 §3 源码/要约义务**均未消除**，仅侧载、不进 App Store。
  详见 `docs/RUNTIME_ASSETS.md`、`docs/THIRD_PARTY_NOTICES.md`、`docs/legal-openjdk-review.md` 第六节、
  `docs/ios-parity-checklist.md` §17.5。
- v0.3.5 R2.1 边界：**内置 JRE 已进入可执行的 JNI/JLI 自检链路**——新增 `Runtime/BundledJavaRuntime.swift`
  （8/17/21/25 元数据、内置部署计划、JVM/JLI 纯函数参数）+ `Runtime/JliLauncher.swift`（`dlopen(libjli, RTLD_GLOBAL)`
  → `JLI_Launch` → 最小主类 `fclce.Bootstrap`，stdout/stderr 重定向捕获、单进程仅允许一次）+
  源码 `Tools/jli-selfcheck/Bootstrap.java`（不进 app）+ `Resources/JliSelfCheck/fclce/Bootstrap.class`（Java 8 字节码，
  major 52，随 IPA 拷入 `FCL-CE.app/JliSelfCheck/`）；`RuntimeBridge` 的 JNI 自检与静态探测改用内置部署计划，自检页新增
  「内置 JRE 启动自检（R2.1）」卡片。**真机需侧载并开启 JIT/TX 才可能加载 `libjvm`/`libjli`，模拟器与无 JIT
  环境会失败；本版仍不能进游戏、未真机验证**：`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、
  `isGameRuntimeReady()` 仍恒 `false`，游戏启动/图形转译桥/输入注入桥均未接通。详见 `docs/ios-parity-checklist.md` §17.6。
- v0.3.6 R2.2 边界：**图形桥接通到 JNI 桥 + 库加载/符号解析 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检**——
  新增 `Tools/graphics-bridge/**`（`fclce_bridge.m`/`fclce_graphics.m`、编译期 OpenJDK 8u `jni.h`/`jni_md.h`、Java 8 自检类
  `NativeBridge`/`InputSink`/`GraphicsBridgeProbe`）、CI 步骤 `Build first-party JNI bridge dylib (R2.2)` 编译
  `Runtime/bridge/libfclcebridge.dylib`、`project.yml` 在 Debug/Release 都加 `OTHER_LDFLAGS: -Wl,-rpath,@executable_path/Runtime/renderers`
  （gl4es 依赖 `@rpath/libEGL`/`libGLESv2`、OSMesa 依赖 `@rpath/libglapi`，而 IPA 里库在 `Runtime/renderers/`，CI 用 `otool -l` 校验）、
  新增 `Runtime/GraphicsBridge.swift`（7 库 dlopen/dlsym 探测 + LWJGL natives Mach-O 平台解析）与 `Runtime/JniBridge.swift`
  （只读探测 `fclce_bridge_api_version`/`fclce_bridge_input_ready` + `InputEvent` 编码；`push`/`snapshot`/`pushDemoEvents` 已移除——
  `JLI_Launch` 同步返回前 JVM 已 `DestroyJavaVM`，探针 `main` 返回前调 `NativeBridge.nativeShutdown()` 清空 C 状态，
  Swift 侧推送本轮不可达；C 接口保留为 R2.3 常驻 JVM 契约）、`JliLauncher` 新增 `JliLaunchMode` 与 `runGraphicsBridgeSelfCheck`（共享单 JVM 门闩）、
  自检页第三段不再提供 Swift 推送按钮，改为固定说明；
  自检页新增「图形桥自检（R2.2：LWJGL / GL4ES / MetalANGLE）」卡片。**明确不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer、
  不注入游戏、不调用任何 `gl*` 渲染入口；全部未真机验证；LWJGL 自带 `libglfw`/`libopenal`/`libfreetype` 等为 macOS 构建、iOS 不可加载
  （GLFW 窗口路径待后续）**。`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`isGameRuntimeReady()` 仍恒 `false`，
  **本版仍不能进游戏**。详见 `docs/ios-parity-checklist.md` §17.7 与 `docs/RUNTIME_ASSETS.md` §2.4。
