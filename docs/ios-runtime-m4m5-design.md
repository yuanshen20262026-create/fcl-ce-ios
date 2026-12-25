# FCL-CE iOS 运行时层 M4 + M5 设计（纯原创显示桥 / 图形转译链 / 最小立方体几何自检 / `.minecraft` 加载代码链路）

| 项目 | 内容 |
|---|---|
| 文档版本 | v1.0（M4 + M5 纯原创代码链路设计） |
| 日期 | 2026-12-25 |
| 作者 | 高见远（Gao）· 架构师 |
| 项目 | FCL-CE iOS 版（`/workspace/FCL-iOS`），Swift + SwiftUI，最低 iOS 15，Swift 5.9 |
| 定位 | T03 路线（`docs/ios-runtime-t03-plan.md`）§6 M4/M5、§2.1 B5/B7、§5 图形栈、§7 V7–V11 的代码设计；延续 M2（`docs/ios-runtime-m2-design.md`）与 M3 本体（`docs/ios-runtime-m3-design.md`）的分层、错误模型与「禁止静默成功」不变量 |
| 硬约束来源 | `docs/legal-openjdk-review.md`（产品经理法务复核报告，2026-12-25）§2.6.1 / §2.6.3 / 第三节 Gate 1–3 |
| 范围约束 | **仅设计，不改任何现有 Swift 源码**（除落盘本设计文档）；不打包任何第三方二进制、不 dlopen 真实第三方库；不改 `project.yml` / workflow / 版本号；不提交 git；云端编译由 QA 阶段负责 |
| 上游依据 | `docs/ios-runtime-t03-plan.md` §6 M4/M5（404–434 行）、§2.1 B5/B7、§5 图形栈表、§7 V7–V11；`docs/ios-runtime-m2-design.md`；`docs/ios-runtime-m3-design.md`；`docs/legal-openjdk-review.md`；`Runtime/` 全部 Swift 文件；`Core/Services/LaunchService.swift`、`Core/Services/ManifestParser.swift`、`Core/Models/`（LauncherProfile/LaunchOptions/GameVersionMeta/FclError）、`Core/Utils/Paths.swift`、`Core/Utils/Hashing.swift`、`Core/Utils/Logging.swift`、`Features/Settings/RuntimeSelfCheckView.swift`、`Runtime/README.md`、`docs/THIRD_PARTY_NOTICES.md`、`Runtime/Vendor/**` |
| 许可与署名 | GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创，不读取或拷贝 FCL Android / Pojav / Amethyst 源码 |

> **一句话边界（先读）**：本设计交付的是**纯原创、可在 iOS 15 / Swift 5.9 下云端编译验证的 M4/M5 代码链路与数据结构**——M4 给出「显示桥契约 + 结构化图形转译链 + 基于现有 `MetalSurface` 的最小立方体几何自检渲染代码路径 + 输入注入契约」，M5 给出「版本 JSON 解析 + Classpath 展开 + Asset 索引与资源闭包 + `.minecraft` 沙盒布局 + 与 `assembleJvmArguments` 的纯函数衔接」。**本轮不打包任何第三方二进制、不 dlopen 真实图形库、不伪造「已渲染方块 / 已加载 .minecraft」**：`CubeRenderer` 画的是「M4 几何自检立方体（非 MC 方块、非游戏画面）」，M5 仅做路径规划与纯函数解析。`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 `false`；`RuntimeCapability` 新增 M4/M5 的「代码链路已实现但未真机验证」状态，绝不误报可玩。

---

## Part A：系统设计

### 1. 实现方案与框架选型

#### 1.1 为何本轮不打包任何二进制（合规论证，本轮最高优先级约束）

产品经理的 `docs/legal-openjdk-review.md` 已给出**明确否定结论**（§2.6.1「M4/M5 能否在 IPA 内打包任何第三方二进制？**不可以**」）。本设计全部代码链路必须在此红线内工作，论证如下：

| # | 硬事实（法务复核实测/官方一手资料） | 对本轮设计的直接约束 |
|---|---|---|
| C1 | `jre8-zero-aarch64-ios.tar.xz` 43,884,960 B、132 条目、**33 个 `.dylib`、8 个 Lucida 专有字体、0 个 LICENSE/NOTICE/ASSEMBLY_EXCEPTION/THIRD_PARTY_README/源码要约** | 不引入该 JRE 或任何 `.dylib`；`JreAssetCatalog` / `JvmLauncher` 维持「仅清单与代码链路、真机侧载后按需部署」 |
| C2 | HotSpot `libjvm.dylib` 核心为 **GPL-2.0-only 且不带 CPE**，与本项目 GPL-3.0 严格冲突；CPE 只覆盖头含 Oracle 指定声明的类库文件，**不覆盖 `libjvm`** | 本轮不以 JNI 把任何第三方库链入启动器 Mach-O；M4 显示桥、M5 参数衔接均为**纯 Swift 契约与纯函数**，不涉及进程内链接 |
| C3 | GPLv2 §1/§2/§3 义务随「分发」触发，即使由本项目服务器提供下载也不豁免；第三方构建的分发义务**不能靠指向其 GitHub 免除** | 本轮不新增任何待分发二进制；合规文档只登记「未打包」事实与 Gate 1–3 待办 |
| C4 | Lucida TTF 来自 `jre_override/lib/fonts`（非 OpenJDK 上游），Bigelow & Holmes EULA 禁止未经书面许可再分发或嵌入移动 App | 任何资产清单/合规文本中明确「Lucida 字体禁止引入」红线 |
| C5 | 上游基线矛盾：release notes 指向 `openjdk-multiarch-jdk8u@99f3f8b`，iOS CI 当前克隆 `corretto/corretto-8`；对应源码范围未定 | `JreAssetCatalog.defaultAsset` 的 SHA-256/来源保持「已实测元数据」但**不据此断定可分发**，不改 `VERSION=PENDING` |
| C6 | 下游组件许可证实测更正：MetalANGLE = **BSD-3-Clause**（非 T03 所记 BSD-2.0）、freetype 须选 **FTL** 才兼容 GPL-3.0、OpenAL Soft = LGPL-2.0-or-later（静态链接须可重链接目标文件）、「iOS 禁用动态库」对侧载不准确 | `GraphicsTranslationChain` 的 Vendor 依赖清单按**实测许可证**登记并标「未集成」；合规文档同步修正 T03 三处误述 |

**结论**：M4/M5 只能交付**纯原创、可云端编译验证的代码链路与数据结构**。本轮
① 不 `dlopen` 任何 GL4ES / MetalANGLE / MoltenVK / LWJGL / libjvm 真实库；
② 不添加 `.a` / `.dylib` / `.framework` / `.metal` 产物；
③ 不伪造「已渲染 Minecraft 方块」「已加载 `.minecraft` 进入主菜单」；
④ `Runtime/Vendor/**` 只做合规声明文本更新，不引入任何二进制。

#### 1.2 M4 技术难点与选型结论

| 难点 | 选型 | 理由 |
|---|---|---|
| 表达「JVM 侧 LWJGL 窗口句柄 ↔ `MetalSurface`/`CAMetalLayer`」的绑定契约，但不加载 LWJGL | 原创 `DisplayBridge` 协议 + `DisplaySurfaceHandle`（不透明 token）+ `DisplayBindingContract`（静态契约描述：尺寸同步、surface 句柄、前后台生命周期、所需 native 符号清单） | 不声明任何 `LWJGL`/JNI 显示符号地址、不 `dlsym`、不调用 native；契约只描述「将来真机应绑定什么」，供自检页与 V7 验收对照；`GIL/主线程` 与 `CALayer` 生命周期沿用 `MetalSurface` |
| 把 `RendererPolicy` 从「推荐字符串」升级为结构化转译链 | 新增 `GraphicsTranslationChain` / `GraphicsChainNode` / `VendorComponentRequirement`；`RendererPolicy.chain(for:hint:)` 返回 OpenGL → GL4ES → MetalANGLE/MoltenVK → Metal 的有序节点、Vendor 依赖与 `.notIntegrated` 状态；`note(for:)` 同步诚实文案 | 沿用 `RendererBackend` 枚举与 `recommended(for:hint:)` 既有契约，不破坏 `RendererSettingsView`；节点携带实测许可证与「未集成」标记，把法务结论内建进代码数据结构 |
| 基于 `MetalSurface` 实现最小立方体渲染代码路径（顶点缓冲、MVP、深度测试、一次绘制） | 新增 `BlockScene`（纯数据：24 顶点 + 36 索引 + 纯函数列主序 MVP）+ `CubeRenderer`（Metal 缓冲/深度纹理/深度状态/编码）；`MetalSurface` 增 `renderMode: MetalRenderMode`（`.colorFrame` 默认保持 M2 行为 / `.cubeSelfCheck` M4 几何自检），在 `renderFrame` 按模式编码 | 全部为 Apple 公开 Metal API（`makeBuffer`、`makeTexture(descriptor:)`、`MTLDepthStencilState`、`drawIndexedPrimitives`），沿用 M2 已验证的**内联 shader 字符串 + `makeLibrary(source:options:)`**，不新增 `.metal` 编译阶段、不改 `project.yml`；`CubeRenderer` 只画「M4 几何自检立方体」，所有日志/UI/`accessibilityLabel` 明确「非游戏画面」 |
| 复杂度/风险评估：为何做真立方体而非仅渐变 | 真立方体增量约 200 行纯 Metal 代码，风险可控（M2 已跑通内联 shader 编译与 `CAMetalLayer` 成帧）；深度测试是 V7「立方体背面遮挡」的必要验证点 | 若 `makeLibrary(source:)` 或 `.depth32Float` 在个别设备失败，按 `.pipelineFailed` **保守降级并记 error 日志**，绝不静默成功；保留 `.colorFrame` 作为 M2 基线对照 |
| 输入注入契约 | 新增 `DisplayInputForwardingContract` + `InputBridge.forwardingContract()`：把 `InputEvent` 经 `KeycodeMap` 映射为 `DisplayInputCommand`（纯函数），附 `injectionStatus = .notInjected` 与所需 native 注入接口契约清单 | 复用既有 `InputBridge` / `KeycodeMap`，不假装已注入游戏；为 V8 真机验收提供明确的契约对照 |

#### 1.3 M5 技术难点与选型结论

| 难点 | 选型 | 理由 |
|---|---|---|
| 解析 `.minecraft/versions/<id>/<id>.json` 的完整运行时字段 | 新增 `MinecraftVersionManifest` + `VersionJsonLoader.load(from:)`（纯函数，`JSONDecoder`） | 既有 `Core/Services/ManifestParser.parseVersion` 产出的是启动器安装侧的精简 `GameVersionMeta`，缺 `arguments`（字符串/规则对象混合数组）、`natives`、`rules`、`javaVersion`、`assetIndex` 完整对象；M5 在 `Runtime/` 独立建模，不改 `ManifestParser` 避免影响既有调用方；文档中给出与 `GameVersionMeta` 的字段映射 |
| Mojang `arguments` 数组混合字符串与 `{rules, value}` 对象 | 自定义 `ArgumentEntry: Decodable`（`single(String)` / `conditional(rules:value:)`，`value` 可为 String 或 `[String]`） | 纯函数解码，不引入第三方 JSON 库；未知 `rules.features` 保守不启用并在告警中记录，不臆测 |
| 按 libraries 规则展开 classpath 与 natives、确定性排序 | `ClasspathBuilder.resolve(manifest:layout:platform:)` 纯函数：规则过滤（allow/disallow，`os.name`/`os.arch`）→ 主 artifact + `natives[osName]` classifier → 相对路径拼接 → 去重 + 字典序排序 | 纯函数，不检查文件存在性（存在性校验交给 V9 真机）；输出 `ClasspathResolution` 含 jars、natives、clientJar、warnings；iOS 按 `osx` 近似匹配 natives 并标注「Beta 近似，真机需校验 macos natives 可用性」 |
| assetIndex JSON 与资源闭包/sha1 校验规则 | `AssetIndexLoader.load(from:)` + `closure(from:layout:)` + `verify(entry:dataProvider:)`：本地路径 `assets/objects/<hash前2位>/<hash>`，按 key 排序，注入 `dataProvider` 闭包做 size/sha1 校验 | 复用 `Core/Utils/Hashing.sha1Hex(of:)`；`dataProvider` 注入使校验逻辑可纯单测、不依赖真实文件 I/O；本轮不下载、不读真实 assets |
| `.minecraft` 沙盒目录统一计算 | `MinecraftDirectoryLayout`（基于 `Paths.applicationSupportRoot` 计算 `.minecraft/{versions,libraries,assets,saves,mods}`） | 不改 `Paths.swift`（最小增量，避免破坏既有启动器资源目录）；明确 `.minecraft` 落在 App 容器沙盒，与 V9 的 `-Duser.home/-Duser.dir` 重定向约定一致 |
| 与 `LaunchService.assembleJvmArguments` 衔接但不伪造启动 | `LaunchService.previewGameCommand(...)` 纯函数：在 `assembleJvmArguments` 结果后追加 `-cp <classpath>`、`manifest.mainClass`、`arguments.game`/`minecraftArguments` 占位符展开，返回 `LaunchPreview`（含 `requiresDeviceVerification = true`） | `launch()` 仍返回 `.runtimeNotIntegrated`；`${auth_access_token}` 绝不写明文，用占位串 + warning；主类/认证/真实启动明确标注「需真机 + 已部署合规 JRE」 |

#### 1.4 架构模式与依赖方向

沿用既有分层单向依赖 `Features → Core → Runtime`（`Runtime/Vendor/**` 仅作规范骨架，本轮只更新合规文本）：

- `Features/Settings/RuntimeSelfCheckView.swift` 只读 `Runtime` 公开类型；
- `Core/Services/LaunchService.swift` 依赖 `Runtime` 的 M5 纯函数类型做「命令行预览」，但**不触碰 Vendor、不调用 `start()`**；
- `Runtime/` 内部：M4 契约与转译链、M5 解析与展开链均为**零副作用的纯类型/纯函数**，可与 `MetalSurface`（唯一触碰 Metal 框架的具体视图）解耦；
- `RuntimeBridge` 仍是向上暴露的能力聚合点，新增 M4/M5 的「代码链路状态」字段，但 `start()` / `status()` / `isGameRuntimeReady()` 不变量不变。

#### 1.5 逐文件改动与理由（最小增量）

| 文件 | 改动 | 为什么这样改 |
|---|---|---|
| `Runtime/DisplayBridge.swift` | **新增** | M4 显示桥契约 + 输入转发契约（纯声明与数据结构，不绑定 LWJGL、不注入游戏） |
| `Runtime/BlockScene.swift` | **新增** | M4 立方体顶点/索引数据与列主序 MVP 纯函数（可单测） |
| `Runtime/CubeRenderer.swift` | **新增** | M4 最小立方体 Metal 渲染编码（顶点/索引缓冲、深度纹理、深度状态、一次绘制） |
| `Runtime/MetalSurface.swift` | 修改 | 增 `renderMode`（`.colorFrame` / `.cubeSelfCheck`），按模式委托 `CubeRenderer`；深度纹理随 `drawableSize` 重建；文案如实标注「M4 几何自检，非游戏画面」 |
| `Runtime/GameSurfaceHostingView.swift` | 修改 | 增 `renderMode` 透传，供自检页切换 M2 纯色帧 / M4 几何自检 |
| `Runtime/RendererPolicy.swift` | 修改 | 新增结构化 `GraphicsTranslationChain` / `GraphicsChainNode` / `VendorComponentRequirement` 与 `chain(for:hint:)`；`note(for:)` 同步诚实文案 |
| `Runtime/InputBridge.swift` | 修改 | 新增 `forwardingContract()` 返回 `DisplayInputForwardingContract`（不注入） |
| `Runtime/MinecraftDirectoryLayout.swift` | **新增** | M5 `.minecraft` 沙盒布局统一计算（纯函数） |
| `Runtime/MinecraftVersionManifest.swift` | **新增** | M5 版本 JSON 数据模型 + `VersionJsonLoader`（纯函数）+ `MinecraftDataError` |
| `Runtime/ClasspathBuilder.swift` | **新增** | M5 classpath / natives 规则展开与确定性排序（纯函数） |
| `Runtime/AssetIndexLoader.swift` | **新增** | M5 assetIndex 解析 + 资源闭包路径 + size/sha1 校验规则（纯函数） |
| `Runtime/RuntimeCapability.swift` | 修改 | 新增 `SubsystemChainStatus` 与 `displayChainStatus` / `minecraftChainStatus`、`displayDetail` / `minecraftDetail`；`summary()` 增补；`isGameRuntimeReady()` 恒 false |
| `Runtime/RuntimeBridge.swift` | 修改 | `buildSnapshot()` 聚合 M4/M5 代码链路状态；新增 `probeM4Chain()` / `probeM5Chain()` 静态探测入口；`start()` 仍 `.failure`、`status()` 仍 `.notIntegrated` |
| `Core/Services/LaunchService.swift` | 修改 | 新增 `previewGameCommand(...)` 纯函数衔接 `assembleJvmArguments` + M5 classpath/主类/游戏参数；`launch()` 仍 `.runtimeNotIntegrated` |
| `Features/Settings/RuntimeSelfCheckView.swift` | 修改 | 新增「M4 渲染链路」「M5 .minecraft 加载」卡片与诚实说明 |
| `Runtime/README.md` | 修改 | 同步 M4/M5 状态、几何自检边界与诚实说明 |
| `docs/THIRD_PARTY_NOTICES.md` | 修改 | 按法务复核 §2.6.3：维持「未打包」事实、增「T03 法务复核结论」段、修正预期许可证与红线、记录 Gate 1–3 |
| `Runtime/Vendor/JRE/README.md` / `NOTICE` / `VERSION` | 修改 | 按 §2.6.3 修正 CPE 表述、明确「禁止把 JRE 二进制合入 IPA」；`VERSION` 保持 `PENDING`，不预填未核实信息 |
| `docs/ios-runtime-t03-plan.md` | 修改 | 修正法务复核指出的三处误述（MetalANGLE BSD-3-Clause、CPE 万能论、「iOS 禁用动态库」对侧载不准确） |

> 不变文件：`Runtime/JniAbi.swift`、`Runtime/JvmLauncher.swift`、`Runtime/JreAssetCatalog.swift`、`Runtime/JitManager.swift`、`Runtime/KeycodeMap.swift`、`Core/Utils/Paths.swift`、`Core/Services/ManifestParser.swift`、`project.yml`、`.github/workflows/**`、`Features/Settings/SettingsView.swift`、`Features/Launch/LaunchView.swift`。**全程不引入任何二进制、无新增第三方包、无新增配置文件。**

---

### 2. 文件列表及相对路径

| 相对路径 | 状态 | 层 | 说明 |
|---|---|---|---|
| `Runtime/DisplayBridge.swift` | **新增** | Runtime | 显示桥契约 + 输入转发契约 |
| `Runtime/BlockScene.swift` | **新增** | Runtime | 立方体顶点/索引数据 + MVP 纯函数 |
| `Runtime/CubeRenderer.swift` | **新增** | Runtime | 最小立方体 Metal 渲染编码 |
| `Runtime/MetalSurface.swift` | 修改 | Runtime | `renderMode` + 几何自检模式 + 深度纹理 |
| `Runtime/GameSurfaceHostingView.swift` | 修改 | Runtime | `renderMode` 透传 |
| `Runtime/RendererPolicy.swift` | 修改 | Runtime | 结构化图形转译链 + `note()` 诚实文案 |
| `Runtime/InputBridge.swift` | 修改 | Runtime | `forwardingContract()` |
| `Runtime/MinecraftDirectoryLayout.swift` | **新增** | Runtime | `.minecraft` 沙盒布局 |
| `Runtime/MinecraftVersionManifest.swift` | **新增** | Runtime | 版本 JSON 模型 + `VersionJsonLoader` |
| `Runtime/ClasspathBuilder.swift` | **新增** | Runtime | classpath / natives 展开 |
| `Runtime/AssetIndexLoader.swift` | **新增** | Runtime | assetIndex + 资源闭包与校验规则 |
| `Runtime/RuntimeCapability.swift` | 修改 | Runtime | M4/M5 代码链路状态字段 |
| `Runtime/RuntimeBridge.swift` | 修改 | Runtime | 能力聚合 + 静态探测入口 |
| `Core/Services/LaunchService.swift` | 修改 | Core | `previewGameCommand` 纯函数衔接 |
| `Features/Settings/RuntimeSelfCheckView.swift` | 修改 | Features | M4/M5 卡片 |
| `Runtime/README.md` | 修改 | Runtime | 状态与诚实边界同步 |
| `docs/THIRD_PARTY_NOTICES.md` | 修改 | docs | 合规落地（§2.6.3） |
| `Runtime/Vendor/JRE/README.md` | 修改 | Vendor | 合规落地（§2.6.3） |
| `Runtime/Vendor/JRE/NOTICE` | 修改 | Vendor | 合规落地（§2.6.3） |
| `Runtime/Vendor/JRE/VERSION` | 修改 | Vendor | 保持 `PENDING` + 合规说明 |
| `docs/ios-runtime-t03-plan.md` | 修改 | docs | 三处误述修正 |

---

### 3. 数据结构与接口（类图 Mermaid）

```mermaid
classDiagram
direction LR

%% ===== M4 显示桥契约（新增，纯声明）=====
class DisplaySurfaceHandle {
  <<struct>>
  +UInt64 token
  +String layerClassName
  +Bool isCAMetalLayer
  +String summary() String
}
class DisplayBindingContract {
  <<struct>>
  +DisplaySurfaceHandle surfaceHandle
  +CGSize drawableSize
  +Double contentsScale
  +String pixelFormat
  +Bool sizeSyncRequired
  +Bool foregroundBackgroundLifecycleRequired
  +String[] requiredNativeSymbolNames
  +IntegrationStatus integrationStatus
  +String honestNote() String
}
class DisplayBridgeState {
  <<enumeration>>
  contractDeclared
  awaitingNativeBinding
  boundOnDevice
  failedOnDevice(String)
}
class DisplayInputCommand {
  <<struct>>
  +String symbol
  +Int? glfwCode
  +String eventKind
  +Float x
  +Float y
}
class DisplayInputForwardingContract {
  <<struct>>
  +String[] requiredNativeInputSymbols
  +Bool injectionEnabled
  +String injectionStatus
  +map(InputEvent) DisplayInputCommand?
  +String honestNote() String
}
class DisplayBridge {
  <<protocol>>
  +DisplayBindingContract currentContract() DisplayBindingContract
  +DisplayBridgeState state() DisplayBridgeState
  +DisplayInputForwardingContract inputContract() DisplayInputForwardingContract
  +syncSize(CGSize, Double) Void
  +onForeground() Void
  +onBackground() Void
}
class DisplayBridgeProposal {
  +DisplayBridgeState state
  +DisplayBindingContract contract
  +DisplayInputForwardingContract inputContract
  +String summary() String
}

%% ===== M4 图形转译链策略（RendererPolicy.swift 扩展）=====
class IntegrationStatus {
  <<enumeration>>
  notIntegrated
  codeReadyUnverified
  verifiedOnDevice
}
class VendorComponentRequirement {
  <<struct>>
  +String name
  +String spdxLicense
  +String sourceURL
  +IntegrationStatus status
  +String complianceNote
}
class GraphicsChainNode {
  <<struct>>
  +Int32 order
  +String stageName
  +String apiFrom
  +String apiTo
  +VendorComponentRequirement? vendor
  +IntegrationStatus status
  +String note() String
}
class GraphicsTranslationChain {
  <<struct>>
  +RendererBackend backend
  +[GraphicsChainNode] nodes
  +[VendorComponentRequirement] vendorRequirements
  +IntegrationStatus integrated
  +Bool anyBinaryBundled
  +String honestNote() String
  +String summary() String
}
class RendererBackend {
  <<enumeration>>
  auto
  gl4es
  moltenVK
  zink
  software
}
class RendererPolicy {
  +recommended(RuntimeCapability, String?) RendererBackend
  +note(RendererBackend) String
  +chain(RendererBackend) GraphicsTranslationChain
}

%% ===== M4 最小立方体几何自检 =====
class MetalRenderMode {
  <<enumeration>>
  colorFrame
  cubeSelfCheck
}
class BlockScene {
  <<utility>>
  +[Float] cubeVertices
  +[UInt16] cubeIndices
  +Int vertexStride
  +Int indexCount
  +static [Float] mvpColumnMajor(Double, Float) [Float]
  +static String honestLabel() String
}
class CubeRenderer {
  -MTLDevice device
  -MTLRenderPipelineState pipelineState
  -MTLDepthStencilState depthState
  -MTLBuffer vertexBuffer
  -MTLBuffer indexBuffer
  -MTLTexture? depthTexture
  -Date startedAt
  +init(MTLDevice) throws
  +rebuildDepthTexture(CGSize) Void
  +encode(encoder, drawableSize) Bool
  +static String shaderSource
  +static String honestLabel() String
}
class MetalSurface {
  <<UIView>>
  +MetalRenderMode renderMode
  +attachRenderer(named String) Void
  +start() Void
  +stop() Void
  +snapshot() MetalSurfaceSnapshot
  -CubeRenderer? cubeRenderer
  -buildPipeline() Bool
  -renderFrame(CADisplayLink) Void
  -updateDrawableSize() Void
}
class GameSurfaceHostingView {
  <<UIViewRepresentable>>
  +String rendererName
  +MetalRenderMode renderMode
  +MetalSurfaceTelemetry? telemetry
  +makeUIView(Context) MetalSurface
  +updateUIView(MetalSurface, Context) Void
}

%% ===== M5 目录布局与版本清单 =====
class MinecraftDirectoryLayout {
  <<struct>>
  +URL minecraftRoot
  +static defaultLayout MinecraftDirectoryLayout
  +URL versionsDirectory
  +URL librariesDirectory
  +URL assetsDirectory
  +URL savesDirectory
  +URL modsDirectory
  +URL versionDirectory(String) URL
  +URL versionJsonURL(String) URL
  +URL versionJarURL(String) URL
  +URL libraryJarURL(String) URL
  +URL assetObjectURL(String) URL
  +[String] layoutLines() [String]
}
class MinecraftVersionManifest {
  <<struct>>
  +String id
  +String? type
  +String? mainClass
  +String? minecraftArguments
  +ArgumentsSpec? arguments
  +[LibrarySpec] libraries
  +String? assets
  +AssetIndexRef? assetIndex
  +JavaVersionSpec? javaVersion
  +DownloadsSpec? downloads
  +String? inheritsFrom
}
class ArgumentsSpec {
  <<struct>>
  +[ArgumentEntry] game
  +[ArgumentEntry] jvm
}
class ArgumentEntry {
  <<enumeration>>
  +single(String)
  +conditional([LibraryRule], [String])
}
class LibrarySpec {
  <<struct>>
  +String name
  +LibraryDownloadsSpec? downloads
  +[String: String]? natives
  +[LibraryRule]? rules
}
class LibraryDownloadsSpec {
  <<struct>>
  +ArtifactSpec? artifact
  +[String: ArtifactSpec]? classifiers
}
class ArtifactSpec {
  <<struct>>
  +String path
  +String? url
  +String? sha1
  +Int64? size
}
class LibraryRule {
  <<struct>>
  +String action
  +OSRule? os
  +[String]? features
}
class OSRule {
  <<struct>>
  +String? name
  +String? arch
}
class AssetIndexRef {
  <<struct>>
  +String id
  +String? url
  +String? sha1
  +Int64? size
}
class JavaVersionSpec {
  <<struct>>
  +Int32? majorVersion
  +String? component
}
class DownloadsSpec {
  <<struct>>
  +ArtifactSpec? client
}
class MinecraftDataError {
  <<enumeration>>
  +badJSON(String)
  +missingField(String)
  +invalidHash(String)
  +unsupportedRule(String)
}
class VersionJsonLoader {
  <<utility>>
  +load(Data) Result~MinecraftVersionManifest, MinecraftDataError~
  +versionJsonURL(id, MinecraftDirectoryLayout) URL
}

%% ===== M5 Classpath / Asset 闭包 =====
class PlatformContext {
  <<struct>>
  +String osName
  +String osArch
  +[String: Bool] features
  +static iosBeta PlatformContext
}
class ClasspathEntry {
  <<struct>>
  +String relativePath
  +URL localURL
  +String? sha1
  +String origin
}
class ClasspathResolution {
  <<struct>>
  +[ClasspathEntry] jars
  +[ClasspathEntry] natives
  +URL clientJarURL
  +[String] warnings
  +Int omittedByRules
  +String classpathString(String) String
  +String summary() String
}
class ClasspathBuilder {
  <<utility>>
  +resolve(MinecraftVersionManifest, MinecraftDirectoryLayout, PlatformContext) ClasspathResolution
  +coordinateToPath(String) String
}
class AssetIndex {
  <<struct>>
  +[String: AssetObject] objects
  +Bool? virtual
  +String? mapToResources
}
class AssetObject {
  <<struct>>
  +String hash
  +Int64 size
}
class AssetClosureEntry {
  <<struct>>
  +String name
  +String hash
  +Int64 size
  +URL localURL
}
class AssetClosure {
  <<struct>>
  +[AssetClosureEntry] entries
  +[String] warnings
  +String summary() String
}
class AssetVerificationResult {
  <<struct>>
  +Bool isMatch
  +String reason
  +String? actualSHA1Hex
}
class AssetIndexLoader {
  <<utility>>
  +load(Data) Result~AssetIndex, MinecraftDataError~
  +closure(AssetIndex, MinecraftDirectoryLayout) AssetClosure
  +verify(AssetClosureEntry, (URL) Data?) AssetVerificationResult
}

%% ===== M4/M5 能力状态与桥接（修改）=====
class SubsystemChainStatus {
  <<enumeration>>
  +notImplemented
  +codeReadyUnverified
  +failedOnDevice(String)
  +verifiedOnDevice
  +String displayText
}
class RuntimeCapability {
  +Bool jit
  +Bool graphics
  +Bool input
  +Bool relay
  +Bool jvmIntegrated
  +Bool gameplaySubsystemsReady
  +JniChainStatus jniChainStatus
  +SubsystemChainStatus displayChainStatus
  +SubsystemChainStatus minecraftChainStatus
  +String? displayDetail
  +String? minecraftDetail
  +String summary() String
  +isGameRuntimeReady() Bool
}
class RuntimeBridge {
  +start(command, environment) async Result~Void, FclError~
  +status() RuntimeStatus
  +capability() RuntimeCapability
  +probeM4Chain() DisplayBridgeProposal
  +probeM5Chain() MinecraftDirectoryLayout
  -buildSnapshot() RuntimeCapability
}
class LaunchPreview {
  <<struct>>
  +[String] jvmArguments
  +[String] gameArguments
  +String? mainClass
  +ClasspathResolution? classpath
  +[String] warnings
  +Bool requiresDeviceVerification
  +String summary() String
}
class LaunchService {
  +buildCommand(profile, options, accessToken) [String]
  +static assembleJvmArguments(...) [String]
  +previewGameCommand(manifest, layout, platform, profile, options, accessToken) LaunchPreview
  +launch(profileId, profiles, options) async Result~LaunchOutcome, FclError~
}
class RuntimeSelfCheckView {
  <<View>>
  +m4RenderChainCard some View
  +m5MinecraftCard some View
}

%% ===== 关系 =====
DisplayBridge <|.. DisplayBridgeProposal : 契约实现（仅声明）
DisplayBridgeProposal *-- DisplayBindingContract : 持有
DisplayBridgeProposal *-- DisplayInputForwardingContract : 持有
DisplayBindingContract *-- DisplaySurfaceHandle : 持有
DisplayBindingContract ..> IntegrationStatus : 状态
DisplayInputForwardingContract ..> DisplayInputCommand : 产出

RendererPolicy ..> GraphicsTranslationChain : chain(for:)
GraphicsTranslationChain *-- GraphicsChainNode : 有序节点
GraphicsTranslationChain *-- VendorComponentRequirement : 依赖清单
GraphicsChainNode --> VendorComponentRequirement : 节点依赖
GraphicsChainNode ..> IntegrationStatus : 状态
VendorComponentRequirement ..> IntegrationStatus : 状态

BlockScene <.. CubeRenderer : 顶点/索引/MVP
CubeRenderer --> MetalSurface : 被按需委托
MetalSurface *-- CubeRenderer : 几何自检模式持有
MetalSurface ..> MetalRenderMode : 模式
GameSurfaceHostingView --> MetalSurface : 创建/启停/模式透传
GameSurfaceHostingView ..> MetalRenderMode : 模式

VersionJsonLoader ..> MinecraftVersionManifest : 产出
VersionJsonLoader ..> MinecraftDataError : 失败
MinecraftVersionManifest *-- ArgumentsSpec : 持有
MinecraftVersionManifest *-- LibrarySpec : 持有
MinecraftVersionManifest *-- AssetIndexRef : 持有
MinecraftVersionManifest *-- JavaVersionSpec : 持有
MinecraftVersionManifest *-- DownloadsSpec : 持有
ArgumentsSpec *-- ArgumentEntry : 持有
ArgumentEntry *-- LibraryRule : 条件
LibrarySpec *-- LibraryDownloadsSpec : 持有
LibrarySpec *-- LibraryRule : 规则
LibraryRule *-- OSRule : 平台
LibraryDownloadsSpec *-- ArtifactSpec : 持有
DownloadsSpec *-- ArtifactSpec : 持有

ClasspathBuilder ..> MinecraftVersionManifest : 输入
ClasspathBuilder ..> MinecraftDirectoryLayout : 输入
ClasspathBuilder ..> PlatformContext : 输入
ClasspathBuilder ..> ClasspathResolution : 产出
ClasspathResolution *-- ClasspathEntry : 持有
AssetIndexLoader ..> AssetIndex : 产出
AssetIndex *-- AssetObject : 持有
AssetIndexLoader ..> AssetClosure : 产出
AssetClosure *-- AssetClosureEntry : 持有
AssetIndexLoader ..> AssetVerificationResult : 产出
AssetIndexLoader ..> MinecraftDataError : 失败

RuntimeCapability *-- SubsystemChainStatus : 状态枚举
RuntimeBridge ..> DisplayBridgeProposal : probeM4Chain()
RuntimeBridge ..> GraphicsTranslationChain : chain(for:)
RuntimeBridge ..> MinecraftDirectoryLayout : probeM5Chain()
RuntimeBridge ..> RuntimeCapability : 产出快照
LaunchService ..> MinecraftVersionManifest : 输入
LaunchService ..> ClasspathResolution : 输入
LaunchService ..> LaunchPreview : 产出
LaunchService ..> MinecraftDirectoryLayout : 输入
RuntimeSelfCheckView --> GameSurfaceHostingView : 切换 M4 几何自检
RuntimeSelfCheckView --> RuntimeBridge : probeM4Chain / probeM5Chain
RuntimeSelfCheckView --> LaunchService : previewGameCommand（样例数据）
```

---

### 4. 程序调用流程（时序图 Mermaid）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant SC as RuntimeSelfCheckView
    participant RB as RuntimeBridge
    participant RC as RuntimeCapability
    participant GP as GraphicsTranslationChain
    participant DP as DisplayBridgeProposal
    participant GSH as GameSurfaceHostingView
    participant MS as MetalSurface
    participant BS as BlockScene
    participant CR as CubeRenderer
    participant MT as Metal(MTLDevice/Queue/Depth)
    participant IB as InputBridge
    participant LS as LaunchService
    participant VJL as VersionJsonLoader
    participant CPB as ClasspathBuilder
    participant AIL as AssetIndexLoader
    participant LG as Logging

    %% ===== 1) M4 显示桥 / 转译链静态契约探测 =====
    U->>SC: 打开运行时自检 / 点击「重新探测」
    SC->>RB: capability()
    RB->>DP: probeM4Chain()
    DP-->>RB: DisplayBridgeProposal(state=contractDeclared, requiredNativeSymbolNames, injectionStatus=notInjected)
    RB->>GP: RendererPolicy.shared.chain(for: backend)
    GP-->>RB: GraphicsTranslationChain(nodes, vendorRequirements, integrated=notIntegrated, anyBinaryBundled=false)
    RB->>RC: 组装快照(displayChainStatus=codeReadyUnverified, minecraftChainStatus=codeReadyUnverified, gameplaySubsystemsReady=false)
    RC-->>RB: RuntimeCapability
    RB-->>SC: 能力快照（isGameRuntimeReady()==false）
    SC->>SC: 展示 M4 链路节点 + 「未集成/未打包任何二进制」

    %% ===== 2) M4 最小立方体几何自检（Metal 真实编码，非游戏画面）=====
    U->>SC: 切换「M4 几何自检」模式
    SC->>GSH: GameSurfaceHostingView(rendererName:"M4-CubeSelfCheck", renderMode:.cubeSelfCheck)
    GSH->>MS: makeUIView → renderMode=.cubeSelfCheck + start()
    MS->>MT: setupMetal(): MTLDevice + CAMetalLayer + makeCommandQueue()
    MS->>CR: CubeRenderer(device:) throws
    CR->>MT: makeLibrary(source: fcl_cube_vertex/fcl_cube_fragment) + makeRenderPipelineState(depthAttachmentPixelFormat=.depth32Float)
    CR->>MT: makeDepthStencilState(compare=.less, depthWriteEnabled=true)
    CR->>BS: cubeVertices / cubeIndices
    BS-->>CR: 24 顶点(6 floats stride=24) + 36 uint16 索引
    CR->>MT: makeBuffer(vertices) + makeBuffer(indices)
    alt 任一资源创建失败
        CR-->>MS: throw
        MS->>LG: error("M4 几何自检管线创建失败，保守降级")
        MS->>RC: state=.pipelineFailed
    else 全部就绪
        MS->>MS: layoutSubviews → updateDrawableSize()
        MS->>CR: rebuildDepthTexture(drawableSize) → device.makeTexture(.depth32Float)
        loop 每显示帧
            MT->>MS: CADisplayLink renderFrame(_)
            MS->>MT: nextDrawable() + MTLRenderPassDescriptor(clearColor=固定色, depthAttachment=depthTexture, clearDepth=1.0)
            MS->>CR: encode(encoder, drawableSize)
            CR->>BS: mvpColumnMajor(timeSeconds, aspectRatio)
            BS-->>CR: 列主序 16 Float MVP（透视 + 双轴缓慢自转）
            CR->>MT: setRenderPipelineState + setDepthStencilState + setVertexBuffer + setVertexBytes(mvp,index:1)
            CR->>MT: drawIndexedPrimitives(.triangle, 36, .uint16, indexBuffer, 0)
            CR-->>MS: true
            MS->>MT: endEncoding + present(drawable) + commit()
            MS->>LG: structured("M4 几何自检帧提交（非游戏画面 / 非 MC 方块）", fields: frame/mode)
            MS->>SC: telemetry.update(frameCount, state)
        end
    end

    %% ===== 3) M4 输入转发契约（不注入游戏）=====
    U->>SC: 点击「查看输入转发契约 / 发送测试事件」
    SC->>IB: forwardingContract()
    IB-->>SC: DisplayInputForwardingContract(injectionEnabled=false, requiredNativeInputSymbols)
    SC->>IB: send(.keyDown(symbol:"space"))
    IB->>IB: KeycodeMap.glfwCode("space") → 32
    IB->>LG: note("输入事件分发（未注入游戏）；契约映射 glfwCode=32")
    SC->>SC: 显示「仅契约映射，未调用任何 native 注入接口」

    %% ===== 4) M5 纯函数解析与参数衔接（以内置样例 Data 演示，不读真实 .minecraft）=====
    U->>SC: 查看「M5 .minecraft 加载」卡片
    SC->>RB: probeM5Chain()
    RB-->>SC: MinecraftDirectoryLayout.layoutLines()（.minecraft/versions|libraries|assets|saves|mods）
    SC->>VJL: load(from: 内置最小样例版本 JSON Data)
    VJL-->>SC: Result~MinecraftVersionManifest, MinecraftDataError~
    opt 解析成功
        SC->>CPB: resolve(manifest, layout, .iosBeta)
        CPB-->>SC: ClasspathResolution(jars, natives, clientJarURL, warnings, omittedByRules)
        SC->>AIL: load(from: 内置最小样例 assetIndex Data) + closure(index, layout)
        AIL-->>SC: AssetClosure(entries: assets/objects/ab/hash, warnings)
        SC->>LS: previewGameCommand(manifest, layout, .iosBeta, profile, options, accessToken:"")
        LS->>LS: assembleJvmArguments(...) + "-cp" + classpathString + mainClass + 展开 arguments.game
        LS-->>SC: LaunchPreview(jvmArguments, gameArguments, mainClass, warnings, requiresDeviceVerification=true)
        SC->>LG: structured("M5 纯函数链路自检（样例数据，非真实 .minecraft）", fields: versionId/jarCount/assetCount)
    else 解析失败
        VJL-->>SC: .failure(.badJSON / .missingField)
        SC->>LG: error("M5 样例解析失败（不静默成功）")
    end
    SC->>SC: 展示「代码链路已实现，须真机侧载 + 部署 JRE/图形库后验证；本版仍不能进游戏」

    %% ===== 5) 禁止静默成功：start() 仍如实失败 =====
    U->>SC: 点击「调用 RuntimeBridge.start()（应如实失败）」
    SC->>RB: start(command, environment) async
    RB->>RC: buildSnapshot()
    RB->>LG: structured("运行时未集成，拒绝启动", fields: capability.summary())
    RB-->>SC: .failure(FclError RUNTIME_NOT_INTEGRATED)
    SC-->>U: 显示「M4/M5 代码链路已实现，但未真机验证；本版不能进游戏」
```

---

### 5. Anything UNCLEAR（本轮假设与待明确事项）

1. **M4 几何自检 ≠ MC 方块渲染**：`CubeRenderer` 只绘制一个带深度测试的自转单色立方体，目的是证明「Metal 管线可画带深度的几何体」，**不是** Minecraft 方块、不是游戏画面。UI、日志、`accessibilityLabel` 均须如实标注「M4 几何自检，非游戏画面」。真机 V7 验收的是 GL4ES→MetalANGLE 转译路径下的立方体，与本轮纯 Metal 几何自检是**两条不同链路**，不可混淆。
2. **深度纹理与内联 shader 的设备兼容性**：`.depth32Float` 与 `makeLibrary(source:options:)` 在 iOS 15 真机/模拟器通常可用；若个别设备失败，按 `.pipelineFailed` 保守降级并记 error 日志，绝不静默成功。深度纹理在 `layoutSubviews`（`drawableSize` 变化）时重建，需防止零尺寸创建。
3. **显示桥 native 符号清单为「契约声明」**：`DisplayBindingContract.requiredNativeSymbolNames` 与 `DisplayInputForwardingContract.requiredNativeInputSymbols` 仅记录将来真机需绑定的接口**名称约定**，不解析地址、不调用、不假设已绑定；真机 V7/V8 阶段须与合规 JRE + 图形库一起确定真实符号。
4. **M5 iOS natives 近似匹配**：Mojang 版本 JSON 的 `natives` 键常见 `linux`/`osx`/`windows`，iOS 无官方 natives classifier。`PlatformContext.iosBeta` 以 `osName = "osx"` 近似匹配 `natives` 与 `rules.os.name`，并在 `ClasspathResolution.warnings` 中明确「Beta 近似，macOS natives 在 iOS arm64 上的可用性须 V9 真机校验」，不伪造可用。
5. **`arguments` 的 `rules.features` 处理**：含 `features` 的条件参数在 `iosBeta` 下保守**不启用**（视为不匹配），并记录 warning；不臆测未来 mod 加载器特性开关。
6. **游戏参数占位符**：`${auth_access_token}` / `${auth_session}` / `${auth_uuid}` 等认证占位符在 `LaunchPreview` 中一律以 `<REDACTED_AT_LAUNCH>` 占位并加 warning，**绝不写入令牌明文**；`${game_directory}` / `${assets_root}` / `${assets_index_name}` 按 `MinecraftDirectoryLayout` 与 `manifest.assetIndex?.id` 展开。真实认证与主类入口需真机 + 已部署 JRE 后按启动约定对齐。
7. **M5 与 `Core/Services/ManifestParser` 的关系**：`ManifestParser.parseVersion` 服务启动器安装/版本管理（`GameVersionMeta`），本轮 M5 的 `VersionJsonLoader` 服务运行时加载 `.minecraft`（完整 `arguments`/`natives`/`rules`），两者独立建模、字段语义对齐但**不修改既有解析器**，避免破坏既有调用方。
8. **V7–V11 真机结论未知**：本沙箱（Linux）无 Xcode / 真机；云端 `macos-latest` 仅能验证「编译通过 + 纯函数单测通过」，不能验证图形转译、输入注入、文件系统权限或 `.minecraft` 加载。

---

## Part B：任务分解

### 6. Required Packages

**本轮无新增第三方包**（全部使用 Apple 官方 SDK，不引入任何第三方头文件或二进制，符合洁净室原创、法务硬约束与云端编译约束）：

```
- Metal (系统框架): MTLDevice / CAMetalLayer / MTLCommandQueue / MTLRenderPipelineState / MTLBuffer / MTLDepthStencilState / MTLTexture / drawIndexedPrimitives
- QuartzCore (系统框架): CAMetalLayer、CADisplayLink、CGSize
- Foundation (系统框架): Data / JSONDecoder / URL / FileManager / Date / Result / LocalizedError
- CryptoKit (系统框架): 复用 Core/Utils/Hashing.sha1Hex(of:) 的 Insecure.SHA1（iOS 13+）
- SwiftUI / Combine (系统框架): 自检视图卡片（沿用 M2 的 ObservableObject/@StateObject）
```

> 沿用既有 `project.yml`（`SWIFT_VERSION: 5.9`、`IPHONEOS_DEPLOYMENT_TARGET: 15.0`，**无 bridging header、无新增 build phase、无 `.metal` 文件**）与 `.github/workflows/build-ios.yml`，无需改配置。

---

### 7. Task List（按实现顺序，含依赖关系）

#### T01 · M4/M5 共享契约与能力基础设施（项目基础设施任务）
- **Priority**: P0
- **Dependencies**: 无（本轮「项目基础设施」任务：建立跨文件共享的显示桥契约、M4/M5 能力状态与 `.minecraft` 目录布局；本轮无新增配置文件与依赖声明）
- **Source Files**:
  - `Runtime/DisplayBridge.swift`（新增）
  - `Runtime/MinecraftDirectoryLayout.swift`（新增）
  - `Runtime/RuntimeCapability.swift`（修改）
  - `Runtime/RuntimeBridge.swift`（修改）
- **实现要点**：
  1. `DisplayBridge.swift`：定义 `DisplaySurfaceHandle`（不透明 token + `isCAMetalLayer`）、`DisplayBindingContract`（surface 句柄、drawableSize、contentsScale、pixelFormat、尺寸同步/前后台生命周期标记、`requiredNativeSymbolNames`、`integrationStatus = .notIntegrated`）、`DisplayBridgeState`、`DisplayInputCommand`、`DisplayInputForwardingContract`、`DisplayBridge` 协议与 `DisplayBridgeProposal`；全部为纯声明与纯值类型，**不 dlopen、不 dlsym、不调用 native、不注入**；`honestNote()` 明确「仅契约声明，未绑定 LWJGL / 未打包任何二进制」。
  2. `MinecraftDirectoryLayout.swift`：基于 `Paths.applicationSupportRoot` 计算 `<support>/.minecraft` 及各子目录（`versions`/`libraries`/`assets`/`saves`/`mods`）、`versionJsonURL(id:)` → `versions/<id>/<id>.json`、`versionJarURL(id:)` → `versions/<id>/<id>.jar`、`libraryJarURL(relativePath:)` → `libraries/<relativePath>`、`assetObjectURL(hash:)` → `assets/objects/<hash前2位>/<hash>`；纯函数，不改 `Paths.swift`；`layoutLines()` 供自检页展示。
  3. `RuntimeCapability.swift`：新增 `SubsystemChainStatus`（`.notImplemented`/`.codeReadyUnverified`/`.failedOnDevice(String)`/`.verifiedOnDevice` + `displayText`）、`displayChainStatus`、`minecraftChainStatus`、`displayDetail`、`minecraftDetail`；`summary()` 增补 M4/M5 链路状态；`isGameRuntimeReady()` 保持 `jvmIntegrated && jit && graphics && input && gameplaySubsystemsReady`，因 `gameplaySubsystemsReady=false` 恒 false。
  4. `RuntimeBridge.swift`：新增 `probeM4Chain() -> DisplayBridgeProposal` 与 `probeM5Chain() -> MinecraftDirectoryLayout`；`buildSnapshot()` 聚合 `displayChainStatus = .codeReadyUnverified`、`minecraftChainStatus = .codeReadyUnverified` 与对应 detail（明确「代码链路已实现，须真机侧载 + 部署 JRE/图形库后验证」）；`start()` 仍 `.failure(FclError.make("RUNTIME_NOT_INTEGRATED", ...))`、`status()` 仍 `.notIntegrated`；`RuntimeUnavailability.jvmNotIntegrated.reason` 更新为含 M4/M5 诚实边界。
- **验收**：`macos-latest` iOS 15 / Swift 5.9 编译通过；`capability().isGameRuntimeReady() == false`；`start()` 永不返回 `.success`；`DisplayBindingContract` 与 `MinecraftDirectoryLayout` 全为纯值类型、无 I/O。

#### T02 · M4 图形转译链策略与最小立方体几何自检渲染
- **Priority**: P0
- **Dependencies**: T01（遵循 `SubsystemChainStatus` / `IntegrationStatus` 与日志约定）
- **Source Files**:
  - `Runtime/RendererPolicy.swift`（修改）
  - `Runtime/BlockScene.swift`（新增）
  - `Runtime/CubeRenderer.swift`（新增）
  - `Runtime/MetalSurface.swift`（修改）
  - `Runtime/GameSurfaceHostingView.swift`（修改）
- **实现要点**：
  1. `RendererPolicy.swift`：新增 `IntegrationStatus`、`VendorComponentRequirement`、`GraphicsChainNode`、`GraphicsTranslationChain`；`chain(for backend:)` 按后端返回 OpenGL → GL4ES(MIT) → MetalANGLE(BSD-3-Clause)/MoltenVK(Apache-2.0，已弃用、社区维护) → Metal 的有序节点与 Vendor 依赖清单，每项 `status = .notIntegrated`，`anyBinaryBundled = false`，`integrated = .notIntegrated`；`note(for:)` 同步诚实文案（含「未集成、未打包任何二进制」）；保留 `recommended(for:hint:)` 原行为。
  2. `BlockScene.swift`：纯数据 6 面 24 顶点（`position(3) + color(3)` 展平 `[Float]`、stride 24B）+ 36 个 `UInt16` 索引（逆时针绕序、背面剔除友好）；`static mvpColumnMajor(timeSeconds: Double, aspectRatio: Float) -> [Float]` 纯函数生成列主序透视 × 双轴旋转 MVP；`honestLabel() = "M4 几何自检立方体（非 MC 方块 / 非游戏画面）"`。
  3. `CubeRenderer.swift`：内联 shader `fcl_cube_vertex`（`[[attribute(0)]] position`、`[[attribute(1)]] color`、`constant float4x4 &mvp [[buffer(1)]]`）/ `fcl_cube_fragment`；`init(device:)` 编译 pipeline（`vertexDescriptor` stride 24、attribute 0/1 float3 offset 0/12、`colorAttachments[0].pixelFormat = .bgra8Unorm`、`depthAttachmentPixelFormat = .depth32Float`）、创建 `MTLDepthStencilState`（`.less` + `isDepthWriteEnabled = true`）、创建顶点/索引 `MTLBuffer`；`rebuildDepthTexture(_:)` 在宽高 > 0 时创建 `.depth32Float` renderTarget 纹理；`encode(encoder:drawableSize:)` 设置 pipeline/depthState/vertexBuffer/`setVertexBytes(mvp, length: 64, index: 1)` 后 `drawIndexedPrimitives(.triangle, 36, .uint16, indexBuffer, 0)`；所有失败抛错，不静默成功。
  4. `MetalSurface.swift`：新增 `var renderMode: MetalRenderMode = .colorFrame`；`buildPipeline()` 在 `.cubeSelfCheck` 模式初始化 `CubeRenderer` 并复用深度纹理；`renderFrame` 按模式：`.colorFrame` 完全保持 M2 全屏三角形纯色帧，`.cubeSelfCheck` 设置 `depthAttachment`（clearDepth=1.0）并委托 `CubeRenderer.encode`；更新 `accessibilityLabel` 与日志文案为「M4 几何自检，非游戏画面」；失败一律 `.pipelineFailed` + error 日志。
  5. `GameSurfaceHostingView.swift`：新增 `var renderMode: MetalRenderMode = .colorFrame`，在 `makeUIView`/`updateUIView` 同步到 `MetalSurface`。
- **验收**：`macos-latest` 编译通过；`.colorFrame` 回归 M2 行为不变；`.cubeSelfCheck` 的 Metal 资源创建/深度纹理/编码路径完整且失败显式降级；无第三方库、无 `.metal` 文件；所有文案不宣称游戏画面。

#### T03 · M5 `.minecraft` 纯函数解析、展开与 LaunchService 衔接
- **Priority**: P0
- **Dependencies**: T01（依赖 `MinecraftDirectoryLayout`）
- **Source Files**:
  - `Runtime/MinecraftVersionManifest.swift`（新增）
  - `Runtime/ClasspathBuilder.swift`（新增）
  - `Runtime/AssetIndexLoader.swift`（新增）
  - `Core/Services/LaunchService.swift`（修改）
- **实现要点**：
  1. `MinecraftVersionManifest.swift`：定义 `MinecraftVersionManifest`（`id`/`type`/`mainClass`/`minecraftArguments`/`arguments`/`libraries`/`assets`/`assetIndex`/`javaVersion`/`downloads`/`inheritsFrom`）、`ArgumentsSpec`、`ArgumentEntry`（自定义 `Decodable`：字符串或 `{rules, value: String|[String]}`）、`LibrarySpec`、`LibraryDownloadsSpec`（`artifact` + `classifiers`）、`ArtifactSpec`、`LibraryRule`（`action`/`os`/`features`）、`OSRule`、`AssetIndexRef`、`JavaVersionSpec`、`DownloadsSpec`、`MinecraftDataError`、`VersionJsonLoader.load(from:)`（纯函数 `JSONDecoder`）；`versionJsonURL(id:layout:)` 委托 `MinecraftDirectoryLayout`。
  2. `ClasspathBuilder.swift`：`PlatformContext.iosBeta`（`osName="osx"`、`osArch="aarch64"`、`features=[:]`）；`resolve(manifest:layout:platform:)` 纯函数：按 `rules` 过滤（allow/disallow + `os.name`/`os.arch` 匹配，含 `features` 的规则保守不匹配并记 warning）→ 主 artifact 路径优先取 `downloads.artifact.path`，否则 `coordinateToPath(name)` → natives 按 `natives[platform.osName]` 查 `downloads.classifiers` → 统一拼 `layout.libraryJarURL` → 去重 + 按 `relativePath` 字典序排序；输出 `ClasspathResolution`（`jars`/`natives`/`clientJarURL`/`warnings`/`omittedByRules`/`classpathString(separator:)`）；附 Beta 近似告警。
  3. `AssetIndexLoader.swift`：`AssetIndex`/`AssetObject`/`AssetClosureEntry`/`AssetClosure`/`AssetVerificationResult`；`load(from:)` 纯函数解析 assetIndex JSON；`closure(from:layout:)` 按 key 排序计算 `assets/objects/<hash前2位>/<hash>`（hash 长度 < 2 或非十六进制记 warning 不崩溃）；`verify(entry:dataProvider:)` 注入字节提供闭包，校验 size 与 `Hashing.sha1Hex(of:)`（大小写不敏感），无 I/O 副作用。
  4. `LaunchService.swift`：新增 `LaunchPreview` 与 `previewGameCommand(manifest:layout:platform:profile:options:accessToken:)` 纯函数：调用 `Self.assembleJvmArguments` 后追加 `"-cp"` + `classpath.classpathString(separator: ":")` + `manifest.mainClass`（缺失则 warning 且 `mainClass=nil`）+ 展开 `arguments.game` 或 `minecraftArguments` 的占位符（`${game_directory}` / `${assets_root}` / `${assets_index_name}` / `${version_name}` / `${version_type}` / `${auth_player_name}` 离线默认；认证类占位符一律 `<REDACTED_AT_LAUNCH>` + warning）；`requiresDeviceVerification = true`；`launch()` 保持 `.runtimeNotIntegrated` 不变。
- **验收**：`macos-latest` 编译通过；给定固定样例 JSON `Data` 时 `VersionJsonLoader`/`ClasspathBuilder`/`AssetIndexLoader`/`previewGameCommand` 输出确定性、可单测；无明文令牌；不读真实 `.minecraft`、不下载、不启动进程。

#### T04 · 自检页 M4/M5 卡片、输入转发契约与文档同步
- **Priority**: P0
- **Dependencies**: T01、T02、T03（依赖 `DisplayBridgeProposal` / `GraphicsTranslationChain` / `MetalRenderMode` / `MinecraftDirectoryLayout` / `LaunchPreview`）
- **Source Files**:
  - `Runtime/InputBridge.swift`（修改）
  - `Features/Settings/RuntimeSelfCheckView.swift`（修改）
  - `Runtime/README.md`（修改）
- **实现要点**：
  1. `InputBridge.swift`：新增 `forwardingContract() -> DisplayInputForwardingContract`，由 `KeycodeMap` 支撑 `map(_: InputEvent) -> DisplayInputCommand?` 纯映射；`injectionEnabled = false`、`injectionStatus = "仅契约映射，未注入游戏"`；`send()` 日志维持「未注入游戏」语义。
  2. `RuntimeSelfCheckView.swift`：新增 `@State private var renderMode: MetalRenderMode = .colorFrame`；顶部诚实横幅更新为 M4/M5 边界；新增「M4 渲染链路」卡片——模式切换（`M2 纯色帧` / `M4 几何自检立方体`）驱动 `GameSurfaceHostingView(renderMode:)`，展示 `DisplayBridgeProposal`（契约状态、所需 native 符号清单、未绑定说明）、`GraphicsTranslationChain` 节点树与 Vendor 依赖/许可证/「未集成」标记、`InputBridge.forwardingContract()` 与「未注入游戏」提示，明确「M4 几何自检，非游戏画面 / 非 MC 方块」；新增「M5 .minecraft 加载」卡片——展示 `MinecraftDirectoryLayout.layoutLines()`、用**内置最小样例版本 JSON / assetIndex Data** 调用 `VersionJsonLoader`→`ClasspathBuilder`→`AssetIndexLoader`→`LaunchService.previewGameCommand` 展示解析出的 jar 数、natives 数、asset 闭包数与命令行预览，明确「样例数据，非真实 .minecraft，未启动游戏」；统一诚实说明「代码链路已实现，须真机侧载 + 部署 JRE/图形库后验证；本版仍不能进游戏」；**不提供任何「一键运行游戏」按钮**。
  3. `Runtime/README.md`：把 M4/M5 从「后续里程碑待办」移入「已实现（代码链路）」，写清几何自检边界、结构化转译链、M5 纯函数范围、iOS Beta natives 近似与合规红线；保留 V1–V11 与诚实边界。
- **验收**：`macos-latest` 编译通过；自检页可切换 M2/M4 渲染模式、展示 M4/M5 链路节点与 `.minecraft` 布局；所有文案不宣称游戏可玩；`start()` 必失败、`isGameRuntimeReady()` 恒 false。

#### T05 · 合规落地：法务复核结论与文档修正（不引入任何二进制）
- **Priority**: P0
- **Dependencies**: 无（纯文档任务，可与 T01–T04 并行）
- **Source Files**:
  - `docs/THIRD_PARTY_NOTICES.md`（修改）
  - `Runtime/Vendor/JRE/README.md`（修改）
  - `Runtime/Vendor/JRE/NOTICE`（修改）
  - `Runtime/Vendor/JRE/VERSION`（修改）
  - `docs/ios-runtime-t03-plan.md`（修改）
- **实现要点**（严格执行 `docs/legal-openjdk-review.md` §2.6.3 与 Gate 1.7）：
  1. `docs/THIRD_PARTY_NOTICES.md`：① 维持「本工程未引入任何第三方运行时依赖、未打包任何第三方二进制」事实陈述；② 新增「T03 法务复核结论」段，明确 **JRE 不进 IPA、用户按需独立下载、与启动器保持独立程序/独立分发** 的边界，并记录 §2.2 严格结论与 §3 Gate 1–3 待办；③ 登记表「预期许可证」修正为 `GPL-2.0-only WITH Classpath-exception-2.0` + `OpenJDK Assembly Exception` + `THIRD_PARTY_README`，新增 Lucida 字体「禁止引入」红线、MetalANGLE `BSD-3-Clause`、freetype `FTL`（选 FTL 条款）、OpenAL Soft `LGPL-2.0-or-later`（静态链接须可重链接目标文件）；④ 增补「§3 源码等价访问 / ≥3 年书面要约」登记列与 GPL-2.0-only/GPL-3.0 架构隔离要求；⑤ 保留「社区非官方版、与 FCL-Team 官方无关、保留 FCL-Team 署名」。
  2. `Runtime/Vendor/JRE/README.md`：把「优先选择带 Classpath Exception 的分支，避免许可冲突」改为准确版本——**CPE 只覆盖带指定声明的类库文件、不覆盖 HotSpot `libjvm`；GPL-2.0-only 与 GPL-3.0 冲突须靠架构隔离（独立程序/独立分发）或许可调整解决，而非依赖 CPE**；明确「禁止把 JRE 二进制合入 IPA」；列出引入前必办的 Lucida 剔除、来源基线核实、§3 要约/源码同地点提供。
  3. `Runtime/Vendor/JRE/NOTICE`：保持「未引入、占位」事实，追加「法务复核结论（2026-12-25）摘要与引入时逐条登记要求」，**不得预填未经核实的版权/版本/来源信息**。
  4. `Runtime/Vendor/JRE/VERSION`：保持 `PENDING`，追加「本轮未引入任何二进制；来源基线（openjdk-multiarch-jdk8u vs corretto/corretto-8）尚未核实，不得预填 `jre8-99f3f8b`」说明。
  5. `docs/ios-runtime-t03-plan.md` 修正三处误述：① §5.1 MetalANGLE 由「BSD-2.0」改为 **BSD-3-Clause**；② §5.1「OpenJDK mobile 静态 libjvm.a + CPE ✅ 兼容」改为「⚠️ HotSpot 核心 GPL-2.0-only 不带 CPE，须律师复核/架构隔离后判定」；③ §5.2「iOS 禁用动态库」补充「侧载真机可内嵌动态库，App Store 才受下载/执行代码限制；本项目为社区非官方侧载版，不应以『iOS 禁用动态库』作唯一合规理由」。
- **验收**：五份文档与法务复核结论一致、无「CPE 万能论 / BSD-2.0 / iOS 禁用动态库」误述；**`Runtime/Vendor/**` 内 0 个二进制、0 个未登记资产**；未改 `project.yml` / workflow / 版本号。

---

### 8. Shared Knowledge（跨文件约定）

| 约定 | 内容 |
|---|---|
| 合规红线（最高优先级） | **不打包任何第三方二进制**（JRE/GL4ES/MetalANGLE/MoltenVK/LWJGL/OpenAL 等一个都不打包）；不 `dlopen` 真实第三方库；不引入未验证二进制；`Runtime/Vendor/**` 仅规范与合规文本；依据 `docs/legal-openjdk-review.md` §2.6.1 与 Gate 1–3 |
| 分层依赖 | `Features → Core → Runtime`；`Runtime/Vendor/**` 仅文档骨架；`Features`/`Core` 不触碰 Vendor；`RuntimeBridge` 是向上暴露的能力聚合点；M4/M5 纯函数类型集中在 `Runtime/` |
| 禁止静默成功 | ① `RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`；② `RuntimeCapability.isGameRuntimeReady()` 因 `gameplaySubsystemsReady=false` 恒 `false`；③ `displayChainStatus` / `minecraftChainStatus` 严格区分「代码链路已实现但未真机验证（`.codeReadyUnverified`）」与「真机已验证（`.verifiedOnDevice`）」，本轮恒 `.codeReadyUnverified`；④ Metal 资源创建/深度纹理失败一律 `.pipelineFailed` + error 日志；⑤ JSON 解析/校验失败显式返回 `MinecraftDataError` / `AssetVerificationResult(isMatch:false)` |
| 诚实文案 | M4 一律标注「**M4 几何自检，非游戏画面 / 非 MC 方块**」；M5 一律标注「**样例数据，非真实 .minecraft，未启动游戏**」；所有卡片统一说明「代码链路已实现，须真机侧载 + 部署 JRE/图形库后验证；本版仍不能进游戏」；不提供「一键运行游戏」按钮 |
| Deterministic 纯函数 | `VersionJsonLoader.load`、`ClasspathBuilder.resolve`、`AssetIndexLoader.load/closure/verify`、`BlockScene.mvpColumnMajor`、`MinecraftDirectoryLayout.*`、`LaunchService.previewGameCommand` 均为纯函数：不依赖 `FileManager` 实时状态、不做网络 I/O、相同输入必得相同输出、排序确定性（字典序）、可脱离 UI 单测；`AssetIndexLoader.verify` 通过注入 `dataProvider` 闭包解耦文件读取 |
| Metal API 兼容（iOS 15 / Swift 5.9） | 白名单：`MTLCreateSystemDefaultDevice()`、`CAMetalLayer`、`MTLDevice.makeLibrary(source:options:)`、`makeRenderPipelineState`、`makeBuffer(bytes:length:options:)`、`makeTexture(descriptor:)`、`MTLDepthStencilState`、`setVertexBytes`、`drawIndexedPrimitives`、`CADisplayLink(target:selector:)`、`CGSize`；内联 shader 用 `#include <metal_stdlib>`，避免 `.metal` 编译阶段 |
| iOS 15 / Swift 5.9 黑名单 | ❌ `@Observable`（iOS 17+）、❌ `SwiftData`、❌ Swift 6 严格并发 / `Sendable` 强制检查、❌ iOS 16+ 独有 API、❌ 私有 API、❌ 第三方 `jni.h` / `GL4ES`/`MetalANGLE` 头文件或二进制、❌ 改 `project.yml` / workflow / 版本号 |
| 主线程契约 | `MetalSurface`、`CADisplayLink`、`MetalSurfaceTelemetry`（`@Published`）、`InputBridge`（`PassthroughSubject`）均主线程更新；`publishSnapshot()` 保留主线程兜底；纯函数解析不阻塞主线程 |
| 日志与凭据 | 统一 `Logging.note` / `Logging.structured` / `Logging.error`（`channel: .launcher`），凭据由 `Redaction.sanitize` 脱敏；`LaunchPreview` 中认证占位符一律 `<REDACTED_AT_LAUNCH>`，绝不写入 `accessToken` 明文；帧提交日志首帧必记、后续按 30 帧节流 |
| 沙盒路径约定 | `.minecraft` 根为 `Paths.applicationSupportRoot/.minecraft`；`versions/<id>/<id>.json`、`.jar`、`libraries/<relativePath>`、`assets/objects/<ab>/<hash>`；不改 `Paths.swift`；与 V9 的 `-Duser.home/-Duser.dir` 重定向约定一致 |
| 合规与署名 | GPL-3.0；保留 FCL-Team 署名与「社区非官方版」声明；洁净室原创，不读取或拷贝 FCL Android / Pojav / Amethyst 源码；Vendor 依赖清单按法务复核实测 SPDX 登记 |

---

### 9. Task Dependency Graph

```mermaid
graph LR
    T01["T01 M4/M5 共享契约与能力基础设施<br/>DisplayBridge · MinecraftDirectoryLayout · RuntimeCapability · RuntimeBridge"]
    T02["T02 M4 转译链 + 最小立方体几何自检<br/>RendererPolicy · BlockScene · CubeRenderer · MetalSurface · GameSurfaceHostingView"]
    T03["T03 M5 纯函数解析 / 展开 / LaunchService 衔接<br/>MinecraftVersionManifest · ClasspathBuilder · AssetIndexLoader · LaunchService"]
    T04["T04 自检页 M4/M5 卡片 + 输入契约 + README<br/>InputBridge · RuntimeSelfCheckView · Runtime/README.md"]
    T05["T05 合规落地（文档，不引入二进制）<br/>THIRD_PARTY_NOTICES · Vendor/JRE/* · t03-plan"]

    T01 --> T02
    T01 --> T03
    T01 --> T04
    T02 --> T04
    T03 --> T04

    style T01 fill:#e6f0ff,stroke:#3366aa
    style T02 fill:#e6ffe6,stroke:#339933
    style T03 fill:#e6ffe6,stroke:#339933
    style T04 fill:#fff4e6,stroke:#cc8800
    style T05 fill:#f0e6ff,stroke:#7744aa
```

---

## 待明确事项与诚实边界（V7–V11 真机验证 + M4/M5 真机门槛 + 法务 Gate 1–3）

> 本沙箱（Linux）**无 Xcode、无真机**。云端 `macos-latest` 仅能验证「Swift 5.9 / iOS 15 编译通过、M5 纯函数单测通过」，**不能验证下列运行时行为**。V7–V11 必须在 Mac + 真机 + 侧载环境逐项确认，确认前均为设计假设。

### 真机验证清单（延续 T03 §7 V7–V11）

| # | 验证点 | 验证步骤 | 成功判据 | 关联里程碑 |
|---|---|---|---|---|
| V7 | **图形转译** | 真机部署合规 JRE + 图形库后，GL4ES→MetalANGLE 跑最小 OpenGL 立方体；切换 MoltenVK 后端 | 真机显示立方体、切换后端亦能成帧；与 M4 纯 Metal 几何自检明确区分 | **M4** |
| V8 | **输入注入** | 触摸/外接键鼠/手柄 → `InputBridge` → `DisplayBridge` 契约对应的 native 注入接口 | 角色移动、视角旋转、菜单点击有响应；`KeycodeMap` 映射正确；V8 前本轮 `injectionEnabled=false` | **M4/M5** |
| V9 | **文件系统权限** | `.minecraft` 落在 `Application Support/FCL-CE/.minecraft`，JVM `-Duser.home/-Duser.dir` 重定向 | 版本 jar / libraries / assets / saves 读写成功，重启后存档保留，无沙盒拒绝日志；核实 iOS 上 `osx` natives 近似是否可用 | **M5** |
| V10 | **音频（可选）** | OpenAL-soft CoreAudio 后端初始化 | 游戏音效播放；无音频设备错误 | **M5** |
| V11 | **.minecraft 加载** | 放真实版本（如 1.12.2 + 轻量设置）→ 启动 | `VersionJsonLoader` / `ClasspathBuilder` / `AssetIndexLoader` 解析真实文件成功，G1∧G2∧G3∧G4 全成立，进入主菜单并能新建世界 | **M5** |

### M4/M5 真机门槛（缺一不可）

1. **Mac + Xcode 15+** 与真机（TrollStore 覆盖系统优先；17.0.1+ 备 SideStore + StikDebug / AltJIT）；
2. **合规前置**：法务 Gate 1–3 全部通过（见下），确定 JRE 独立程序/独立分发或许可调整路径；
3. **真机侧载后按需部署**经合规复核的 JRE 与图形库（**不由 IPA 打包**）；
4. **V1–V6 前置通过**（JIT 获取、Metal 纯色帧、dlopen、JVM 最小字节码执行）；
5. **M4/M5 契约落地**：`DisplayBridge` 的 `requiredNativeSymbolNames` 与 `DisplayInputForwardingContract` 的 native 注入接口需与真机实际图形/输入栈对齐后实现。

### 法务 Gate 1–3（来自 `docs/legal-openjdk-review.md` 第三节，未过不得合入二进制或对外分发）

| Gate | 关键动作 | 本轮状态 |
|---|---|---|
| **Gate 1：引入前** | 1.1 律师复核 GPL-2.0-only/HotSpot 与 GPL-3.0 集成形态；1.2 核实 `jre8-99f3f8b` 实际构建基线；1.3 **剔除 8 个 Lucida 专有字体（红线）**；1.4 清理 Android 残留并核实内嵌第三方库版本；1.5 确认 JRE **不进 IPA** 与进程/分发隔离；1.6 落实 LGPL 策略；1.7 修正 T03 与合规文档误述（**本轮 T05 完成 1.7 文档部分**） | ⬜ 除 1.7 文档建议外均待办 |
| **Gate 2：对外分发前** | 2.1 备齐 GPLv2+CPE / Assembly Exception / THIRD_PARTY_README / NOTICE 全文；2.2 满足 GPLv2 §3（同地点完整对应源码或 ≥3 年面向任何第三方的书面要约）；2.3 标明修改点与日期；2.4 更新登记表与 VERSION/SOURCE_URL；2.5 逐项附齐其他 Vendor 许可全文；2.6 保留 FCL-Team 及上游署名 | ⬜ 待办 |
| **Gate 3：持续** | 3.1 上游更新重跑 Gate 1–2，保存历史源码与要约记录 ≥3 年；3.2 商用/上架前取得专业开源律师书面意见 | ⬜ 待办 |

### 诚实边界声明

1. **不宣称游戏可玩**：M4 的 `CubeRenderer` 画的是「M4 几何自检立方体」，不是 MC 方块、不是游戏画面；M5 只做版本/Classpath/Asset 的纯函数解析与命令行预览，不加载真实 `.minecraft`、不进入主菜单。`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`、`isGameRuntimeReady()` 恒 `false`。
2. **代码链路 ≠ 真机已验证**：`displayChainStatus` / `minecraftChainStatus` 恒为 `.codeReadyUnverified`，只有真机 V7–V11 通过后才允许由真机证据驱动为 `.verifiedOnDevice`；绝不把「云端编译通过」包装成「真机跑通」。
3. **零第三方二进制**：不随包塞 44MB 级 JRE、不改 `project.yml` / workflow / 版本号、不添加第三方头文件或 `.a`/`.dylib`/`.framework`/`.metal`；`Runtime/Vendor/**` 仅合规文本更新。
4. **合规不可违背**：按 `docs/legal-openjdk-review.md`，JRE 不进 IPA、用户按需独立下载；Lucida 字体禁止引入；CPE 不覆盖 HotSpot `libjvm`；本轮不涉及任何二进制分发行为，商用/上架前须专业开源律师书面意见。
5. **洁净室原创**：全程未读取或拷贝 FCL Android / Pojav / Amethyst 源码；M4 几何自检、M5 解析与展开链均依据公开格式规范（Mojang version JSON / assetIndex 结构、Metal 公开 API）独立撰写。

> **给主理人的一句话回报**：本设计把 M4+M5 落到 21 个文件（新增 7 个 Runtime 纯原创 Swift 文件、修改 8 个代码/文档文件、合规落地 6 个文档），以 5 个有序任务交付纯原创、iOS 15 / Swift 5.9 可云端编译验证的代码链路——M4 用「显示桥契约 + 结构化转译链 + 基于 `MetalSurface` 的最小立方体几何自检 + 输入转发契约」，M5 用「版本 JSON 解析 + Classpath 展开 + Asset 闭包 + `.minecraft` 沙盒布局 + 与 `assembleJvmArguments` 的纯函数衔接」，全程零第三方二进制、不 dlopen 真实库、不伪造可玩；`start()` 仍如实失败、`isGameRuntimeReady()` 恒 false，V7–V11 与法务 Gate 1–3 仍待真机与律师验收。
