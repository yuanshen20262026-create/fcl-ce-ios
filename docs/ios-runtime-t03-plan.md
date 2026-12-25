# FCL-CE iOS 运行时层（T03）技术攻坚方案

## 0. 文档信息表

| 项目 | 内容 |
|---|---|
| 文档版本 | v0.1（T03 攻坚方案 / 决策建议稿） |
| 日期 | 2026-12-21 |
| 作者 | 高见远（Gao）· 架构师 |
| 指派 | 主理人 齐活林；背景：用户要求「继续升级 v0.2.8」，把 iOS 版 FCL-CE 从「仅启动器模式」推进到「能真正进游戏玩 Minecraft Java 版」 |
| 对应任务 | v0.2.6 适配方案 §7 **T03 运行时内核与桥接**（原估 4–8 人月、最大风险任务）；增量架构 **Batch E** 之后的真机 spike |
| 范围 | **仅方案设计**：不改任何 Swift 源码、不提交、不承诺真机可玩 |
| 上游依据 | `ios-adaptation-plan-v0.2.6.md` §1 双轨原创 / §4 类图 L2 / §7 T03；`ios-incremental-architecture.md` §6.6 Batch E / §9 云端编译风险；`ios-feature-parity-prd.md` §5.2 运行时边界；`FCL-iOS/Runtime/` 现有 8 个框架文件（均为协议/占位，无真实 JVM） |
| 事实核实 | 2026-12-21 通过 WebSearch/WebFetch 核实 iOS JIT、开源 JVM、图形栈、许可证与移植先例；**每条结论附来源链接** |
| 环境声明 | 当前为 Linux 沙箱，无 Xcode / 真机；可经 GitHub `macos-latest` runner 云端编译；**无法真机验证「能否真跑」** |
| 许可 | 本文档按 GPL-3.0 项目惯例随项目发布 |

> **一句话结论（先读）**：真正跑 Minecraft Java 版在 iOS 上**技术上可行**（PojavLauncher → Amethyst-iOS 已证实），但代价是——**必须引入开源 JVM + 图形转译栈作为 Vendor 依赖**（符合用户 Q1 已确认的「双轨原创」边界），且**必须侧载 + 开 JIT** 才有可玩性能。**路线 B（GraalVM native-image）客观不可行**；**路线 C（Swift 精简运行时）不是真 MC**。推荐 **路线 A**，并采用「Zero 解释器打底（合法、无 JIT）+ JIT 加速可选（侧载环境）」的双模策略。

---

## 1. 目标定义：T03 要达成什么

### 1.1 「可玩 MC Java 版」的最低验收标准

T03 不是「再做一个启动器页面」，而是把启动器的 `RuntimeBridge.start()` 从「返回降级失败」变成「真的把游戏跑起来」。定义四项**缺一不可**的最低标准：

| # | 最低标准 | 可验证判据（真机） | 当前状态 |
|---|---|---|---|
| G1 | **能启动** | 点击启动 → `RuntimeBridge.start()` 返回成功，JVM 进程/线程起来，日志出现 MC 主类入口 | ❌ 占位返回 `.notIntegrated` |
| G2 | **能渲染** | MC 主菜单 / 世界画面在 `MetalSurface`（CAMetalLayer）上持续成帧，非黑屏 | ❌ 不创建 MTLDevice / 不提交帧 |
| G3 | **能输入** | 触摸/键鼠事件经 `InputBridge` 注入后，角色能移动、视角能转、能点菜单 | ❌ 仅日志占位 |
| G4 | **能加载 .minecraft** | 读取版本 JSON、展开 jar classpath、加载 assets、进入/创建一个世界 | ❌ 未实现 |

> 「可玩」= G1∧G2∧G3∧G4 全部在真机成立。缺任一项都只能叫「部分可用」，不得对外宣称「能玩」。

### 1.2 本方案与既有边界的关系（不变量）

- ✅ **双轨原创**（用户 Q1 已确认）：启动器层 Swift 100% 洁净室原创；运行时层作为**隔离的开源基础设施依赖**置于 `Runtime/Vendor/**`，附 `LICENSE/VERSION/SOURCE_URL/NOTICE`，不进入 `Features/**`、`Core/**`。
- ✅ **分层单向依赖**：`Features → Core → Runtime → Vendor`；Runtime 是唯一触碰 Vendor 的层；上层只认 `RuntimeBridging` 协议。
- ✅ **禁止静默成功**：运行时不可用统一返回 `.notIntegrated` / `RuntimeCapability.isLauncherOnly()==true`。
- ✅ **GPL-3.0 + FCL-Team 署名 + 社区非官方声明**。

---

## 2. 技术障碍清单（逐条 + 绕行方案 / 确认不可行）

> 以下每条都基于 2026-12-21 核实的技术事实，给出**绕行方案**或**确认不可行**，不回避 iOS 的根本限制。

### 2.1 障碍总表

| # | 硬障碍 | 技术事实（来源） | 绕行方案 / 判定 |
|---|---|---|---|
| B1 | **iOS 默认禁止 JIT** | Apple 不允许 iOS ARM 动态代码生成；App Store 审核指南 2.5.2 禁止下载/执行引入新代码的代码（[iisidc 技术分析](https://www.iisidc.cn/archives/79268)、[OpenJDK iOS 官方说明](https://openjdk.org/projects/mobile/ios.html)） | **绕行**：① 侧载 + JIT（TrollStore / StikDebug / AltJIT）；② 或改用 **Zero 解释器**（纯 C 解释，不生成运行时汇编，合法但慢）。上架 App Store ❌ 不可行 |
| B2 | **W^X / 不可 mmap 可执行内存** | iOS 禁止同一内存页同时可写可执行；HotSpot 动态生成的模板解释器被禁（[OpenJDK iOS 说明](https://openjdk.org/projects/mobile/ios.html)） | **绕行**：Zero 解释器路径**明确不违反 W^X**（[JDK-8346233 公告](https://mail.openjdk.org/archives/list/mobile-dev@openjdk.org/message/HCUOXAZZI3HCUGLZR7M4ILZ6UOOEGZSE/)）；JIT 路径依赖侧载工具在进程内取得可执行内存能力 |
| B3 | **JIT 强依赖侧载环境** | 所有 JIT 方案均要求 app 带 `get-task-allow` entitlement；App Store 分发不可用（[iOS-JIT-Enablers](https://github.com/stossy11/iOS-JIT-Enablers)、[Amethyst-iOS README](https://github.com/arska540-sketch/Amethyst-iOS)） | **绕行**：TrollStore（14.0β2–16.7RC / 17.0，自动 JIT，无需电脑）；17.0.1+ 走 StikDebug/StikJIT（设备本地）或 AltJIT/SideStore（需电脑）。⚠️ 无 JIT 则只能 Zero 解释器，MC 基本不可玩 |
| B4 | **不允许加载动态库执行任意代码** | iOS 不允许随意 `dlopen` 外部动态库；JVM 本地库依赖链难满足（[iisidc](https://www.iisidc.cn/archives/79268)） | **绕行**：全部 Vendor 组件**静态链接进 IPA**（`.a` + 静态 framework）；OpenJDK mobile 已能构建静态 `libjvm.a`（[JDK-8346233](https://mail.openjdk.org/archives/list/mobile-dev@openjdk.org/message/HCUOXAZZI3HCUGLZR7M4ILZ6UOOEGZSE/)） |
| B5 | **无 OpenGL 系统驱动** | iOS 只有 Metal，无 OpenGL/OpenGL ES 系统驱动；MC Java 依赖 LWJGL→OpenGL（[Pojav iOS 技术分析](https://blog.gitcode.com/240fa968b9baf27d7a3807b1a728c35f.html)） | **绕行**：图形转译层——GL4ES（OpenGL→GLES）+ MetalANGLE（GLES→Metal，BSD）或 MoltenVK（Vulkan→Metal，Apache-2.0，iOS 仍推荐）。Pojav/Amethyst 已证实可行 |
| B6 | **MoltenVK 已被 Khronos 弃用** | 2026-10/11 Khronos 弃用 MoltenVK、推荐 KosmicKrisp；但 **KosmicKrisp 不支持 iOS**，MoltenVK 仍在 iOS 推荐且由社区维护（[Khronos 官方博客](https://www.khronos.org/blog/from-portability-to-conformance-a-new-chapter-for-layered-vulkan-on-apple)） | **绕行**：iOS 路线仍可用 MoltenVK（社区维护、长期可用但无新特性）；或优先 MetalANGLE（BSD，Pojav 路线，避开 MoltenVK 弃用风险）。⚠️ 不要为 iOS 选 KosmicKrisp |
| B7 | **文件系统沙盒** | iOS App Sandbox，游戏目录须在 `Application Support/FCL-CE/`，无 Android 的 `Environment` 外部存储（[增量架构 §2.1](./ios-incremental-architecture.md)） | **绕行**：JVM 启动参数 `-Duser.home/-Duser.dir` 重定向到沙盒目录；沿用 `Paths.swift` 统一计算；`.minecraft` 落在 App 容器 |
| B8 | **输入模型差异** | iOS 触摸/手柄/外接键鼠 ≠ MC 的 GLFW 键鼠事件（[Pojav iOS 技术分析](https://blog.gitcode.com/ed803a76da4aefdffe03abab06cc3d78.html)） | **绕行**：`InputBridge` 原创事件模型 + `KeycodeMap`（GLFW 公开键码）→ 运行时 native 注入接口；Pojav 已验证 native input pipe 方案 |
| B9 | **GraalVM native-image 不适用** | native-image **不支持动态类加载/卸载**（"cannot be supported by our execution model"）、反射需预配置、invokedynamic/Method Handles 不支持、闭世界假设（[GraalVM LIMITATIONS](https://github.com/Crixalis2013/graal/blob/master/substratevm/LIMITATIONS.md)、[Reflection 文档](https://www.graalvm.org/jdk21/reference-manual/native-image/dynamic-features/Reflection/)） | **确认不可行**：MC 的版本 jar、加载器、mod 全靠运行时动态类加载与反射；native-image 既不解决动态加载也不解决图形栈。详见 §3 路线 B |
| B10 | **启动器层不能抄 Pojav/Amethyst** | 用户硬约束：启动器原创；Amethyst-iOS 为 GPL-3.0（[Amethyst-iOS 仓库](https://github.co.uk/orgs/AngelAuraMC/repositories)） | **绕行**：仅把其**开源运行时组件/构建产物**作为合规 Vendor 依赖引用；启动器层 Swift 独立设计；不拷贝其 Objective-C 启动器代码 |

### 2.2 关键事实：iOS 上 Java 的合法路径（Zero 解释器）

这是决定路线可行性的**最重要事实**，必须正面陈述：

- OpenJDK mobile 项目自 **JDK-8346233（2024-12）** 起，可在 iOS 构建**静态 `libjvm.a`**，使用 **Zero 解释器**——「不使用运行时生成的汇编代码，不违反 iOS 规则（如无 W+X 段）」（[公告原文](https://mail.openjdk.org/archives/list/mobile-dev@openjdk.org/message/HCUOXAZZI3HCUGLZR7M4ILZ6UOOEGZSE/)）。
- OpenJDK 官方 iOS 说明明确：arm64 设备实现**受限于 Zero 解释器**，因为 Apple 不允许动态代码生成；x64 模拟器可用 HotSpot JIT（[官方页](https://openjdk.org/projects/mobile/ios.html)）。
- 代价：Johan Vos 明确「Zero 解释器不会给出顶级性能，移动端需要更多工作（AOT、footprint）」。**结论：Zero 解释器能「证明能跑」，不能「保证流畅」**——这正是 M3 与 M4/M5 的分水岭。
- 需要额外 Vendor 库：`libffi`（MIT，Zero 解释器调用 native 函数必需）、`freetype`（BSD-like）、静态 classlibs（`libjava.a`/`libnet.a` 等）。

---

## 3. 三条候选路线对比 + 决策矩阵

### 3.1 路线定义

| 路线 | 核心思路 | 是否跑真实 MC Java jar |
|---|---|---|
| **A. 真 JVM 移植** | 引入开源 JVM（OpenJDK mobile 静态 `libjvm.a` / Pojav 系 OpenJDK 8/17/21）+ 图形转译（GL4ES/MetalANGLE/MoltenVK）+ LWJGL + OpenAL-soft；Swift 启动器经 `RuntimeBridging` 驱动 | ✅ 是（Pojav/Amethyst 已证实） |
| **B. Java→native 转译** | 用 GraalVM native-image 把 MC jar AOT 编译成 iOS 原生可执行文件 | ❌ 名义上是，实际不可行 |
| **C. 协议级精简运行时** | 不跑真实 JVM，用 Swift 实现一个能加载简化世界/渲染方块的最小运行时 | ❌ 否（是自研迷你 MC，不是 MC Java） |

### 3.2 多维评估表

| 维度 | 路线 A 真 JVM | 路线 B GraalVM native | 路线 C 精简运行时 |
|---|---|---|---|
| **技术可行性** | ✅ 已证实（Pojav→Amethyst-iOS 在 iOS 14–18 跑通 MC 1.7.10–1.21） | ❌ **不可行**：动态类加载不支持、反射全量预配置、闭世界假设与 MC 加载器/mod 生态根本冲突（[来源](https://github.com/Crixalis2013/graal/blob/master/substratevm/LIMITATIONS.md)） | ⚠️ 可行但**不是 MC Java**：只渲染方块/极简玩法，与用户「玩 Minecraft Java 版」目标背离 |
| **许可证合规** | ⚠️ 可控但复杂：需处理 GPL-2.0+CPE（OpenJDK）、LGPL-2.0（OpenAL）、GPL-2.0-only（Pojav iOS JRE）等，见 §5 | ✅ GraalVM CE 为 GPL-2.0+CPE，但**路线本身不可行**，合规无意义 | ✅ 最干净：纯 Swift 原创，无第三方运行时依赖 |
| **工程量** | ❌ 极大：接近 Pojav 级别（多年、多人）；即便只做集成也需 8–16+ 人月，远超原 T03 4–8 人月 | ❌ 即便可行也需为 MC 全量写反射/动态加载配置且每次版本更新重编译，不可持续 | ✅ 小：2–4 人月可做「看方块」演示 |
| **真机可验证性** | ✅ 可验证（M1–M5 逐级），但强依赖侧载/JIT 环境 | ❌ 无法验证到可玩 | ✅ 可验证（Metal 渲染 + 触摸），但验收的是「迷你 MC」 |
| **与「原创」约束兼容度** | ✅ 兼容（双轨原创：启动器 Swift 原创，运行时隔离依赖），用户 Q1 已确认 | ✅ 兼容但不可行 | ✅✅ 完全原创，兼容度最高 |
| **满足用户核心目标（玩 MC Java）** | ✅ **唯一满足** | ❌ 不满足 | ❌ 不满足（画饼风险最高） |
| **JIT 依赖** | ⚠️ 强依赖（无 JIT 只能 Zero 解释器，慢到不可玩） | 不适用 | ✅ 不依赖（Metal 直接渲染，无需 JIT） |

### 3.3 决策矩阵（加权评分，5 分制，越高越好）

| 评估项 | 权重 | A 真 JVM | B native | C 精简运行时 |
|---|---:|---:|---:|---:|
| 满足「玩 MC Java」核心目标 | 30% | 5 | 1 | 1 |
| 技术可行性 | 20% | 4 | 1 | 5 |
| 许可证合规可控性 | 15% | 3 | 3 | 5 |
| 工程量可控性 | 15% | 2 | 1 | 5 |
| 真机可验证性 | 10% | 4 | 1 | 4 |
| 与原创约束兼容度 | 10% | 4 | 4 | 5 |
| **加权总分** | 100% | **3.75** | **1.45** | **3.45** |

> A 与 C 分数接近，但**「满足核心目标」是用户不可替代的硬需求**（权重 30%），C 在此项得 1 分，直接出局。A 是唯一能让用户「真正进游戏玩 MC Java」的路线。

### 3.4 推荐路线与理由

**推荐：路线 A（真 JVM 移植），采用「Zero 解释器打底 + JIT 加速可选」双模策略。**

理由：
1. **唯一满足核心目标**：只有路线 A 跑真实 MC Java jar（Pojav→Amethyst-iOS 已证实），路线 B 不可行、路线 C 不是真 MC。
2. **符合已确认的原创边界**：用户 Q1 已接受「启动器原创 + 运行时用开源依赖」，路线 A 正是该边界的落地。
3. **双模策略降低风险**：
   - **打底（无 JIT）**：OpenJDK mobile 静态 `libjvm.a` + Zero 解释器，合法、无 W^X 违规，可在**无侧载 JIT 环境**跑通 M1–M3（字节码能执行）——这是诚实可交付的「能启动」。
   - **加速（有 JIT）**：在 TrollStore / StikDebug / AltJIT 侧载环境开 JIT，跑 HotSpot JIT 版本（Pojav 系 OpenJDK），追求 M4–M5「可玩帧率」。
4. **图形栈选型规避长期风险**：优先 **MetalANGLE（BSD）** 路线（Pojav 已验证），MoltenVK 作为备选（iOS 仍可用但已被 Khronos 弃用，见 B6）。

> ⚠️ **诚实提醒**：路线 A 的工程量远超原 T03 估算（4–8 人月）。若要「真玩」，更接近 **8–16+ 人月** 的集成与调优工作（不含从零自研 JVM）。**若无 JIT 环境，Zero 解释器下 MC 基本不可玩**——这是必须让用户提前知道的事实。

### 3.5 明确否决的路线

| 路线 | 判定 | 一句话理由 |
|---|---|---|
| B GraalVM native-image | ❌ **客观不可行** | MC 依赖动态类加载与反射，native-image 闭世界模型根本不支持；且不解决图形栈 |
| 全栈 100% 原创 JVM/图形栈 | ❌ 不可行 | 等于重写 HotSpot + Mesa/ANGLE + SDL，数年量级（继承 v0.2.6 §1.5 判定） |
| 路线 C 作为「主线」 | ❌ 不作为主线 | 不是真 MC Java，无法满足核心目标；最多作为「降级演示形态」备选 |

---

## 4. 推荐路线（A）的集成架构

### 4.1 分层与隔离边界

```
┌──────────────────────────────────────────────────────────────┐
│ Features/  SwiftUI 启动器（100% 原创，不改）                    │
│   LaunchView / GameSurfaceHostingView / RuntimePlaceholderView  │
├──────────────────────────────────────────────────────────────┤
│ Core/  启动器服务（原创，不改）                                  │
│   LaunchService.buildCommand / DiagnosticsService              │
├──────────────────────────────────────────────────────────────┤
│ Runtime/  原创封装层（本次 T03 实做，替换占位）                   │
│   RuntimeBridge(实现) / JitManager(实测) / MetalSurface(成帧)    │
│   InputBridge(注入) / KeycodeMap / RendererPolicy / GameLoop     │
├──────────────────────────────────────────────────────────────┤
│ Runtime/Vendor/  第三方基础设施（静态链接，隔离）                 │
│   JRE(libjvm.a+classlibs) / GL4ES / MetalANGLE / MoltenVK      │
│   LWJGL(natives) / OpenALSoft / libffi / freetype              │
│   每组件 LICENSE / VERSION / SOURCE_URL / NOTICE / patches/    │
└──────────────────────────────────────────────────────────────┘
```

**隔离规则**：
- 上层只依赖 `RuntimeBridging` 协议；Vendor 符号**不得**出现在 `Features/**`、`Core/**`。
- 每个 Vendor 组件**静态链接**（绕开 B4），保留完整许可证四件套 + 本地补丁记录。
- CI 静态检查（继承 T01）：禁止跨层 import、禁止 Android/Pojav 启动器类名逐字对应。

### 4.2 类图（Mermaid classDiagram）

```mermaid
classDiagram
direction LR

%% ===== Features / Core（原创，既有）=====
class LaunchView {
  +launch(profileId) Void
}
class LaunchService {
  +buildCommand(profile, options, token) [String]
  +launch(profileId) Result
}
class GameSurfaceHostingView {
  +rendererName String
  +makeUIView() MetalSurface
}

%% ===== Runtime 封装层（T03 实做）=====
class RuntimeBridging {
  <<protocol>>
  +start(command, environment) async Result
  +stop() async
  +status() RuntimeStatus
  +capability() RuntimeCapability
}
class RuntimeBridge {
  -JvmHost jvmHost
  -RuntimeCapability snapshot
  +start(command, environment) async Result
  +stop() async
  +status() RuntimeStatus
  +capability() RuntimeCapability
}
class JvmHost {
  +String mode
  +boot(classpath, mainClass, args) Result
  +attachSurface(surface) Void
  +pumpEvents() Void
  +shutdown() Void
}
class JitManager {
  +probe() JitCapability
  +guidance(capability) String
  +openSystemJITGuide() Bool
}
class RuntimeCapability {
  +Bool jit
  +Bool graphics
  +Bool input
  +Bool relay
  +isLauncherOnly() Bool
}
class MetalSurface {
  +MTLDevice device
  +CAMetalLayer layer
  +attachRenderer(named) Void
  +present(frame) Void
}
class GameLoop {
  +start(surface) Void
  +renderFrame() Void
  +stop() Void
}
class InputBridge {
  +send(event) Void
  +injectToRuntime(code, type) Void
  +glfwCode(for) Int
}
class KeycodeMap {
  +glfwCode(for) Int
  +symbol(forGLFWCode) String
}
class RendererPolicy {
  +recommended(for, hint) RendererBackend
  +note(for) String
}

%% ===== Vendor 组件（第三方，静态链接）=====
class VendorJRE {
  <<Vendor>>
  +libjvm_a StaticLib
  +classlibs StaticLibs
  +mode Zero 或 HotSpotJIT
  +boot(classpath, mainClass) Result
}
class VendorGL4ES {
  <<Vendor>>
  +OpenGL_to_GLES() Void
}
class VendorMetalANGLE {
  <<Vendor>>
  +GLES_to_Metal() Void
}
class VendorMoltenVK {
  <<Vendor>>
  +Vulkan_to_Metal() Void
}
class VendorLWJGL {
  <<Vendor>>
  +bindDisplay(surface) Void
  +bindInput() Void
}
class VendorOpenALSoft {
  <<Vendor>>
  +initCoreAudio() Void
}

%% ===== 关系 =====
LaunchView --> LaunchService : 点击启动
LaunchView --> GameSurfaceHostingView : 承载画面
GameSurfaceHostingView --> MetalSurface : 桥接
LaunchService ..> RuntimeBridging : 调用（仅协议）
RuntimeBridging <|.. RuntimeBridge : 实现
RuntimeBridge *-- JvmHost : 组合
RuntimeBridge *-- JitManager : 组合
RuntimeBridge *-- RuntimeCapability : 产出
RuntimeBridge ..> RendererPolicy : 选后端
JvmHost ..> VendorJRE : 启动 JVM
JvmHost ..> VendorLWJGL : 绑定显示/输入
JvmHost --> GameLoop : 驱动
GameLoop --> MetalSurface : 提交帧
GameLoop ..> VendorGL4ES : OpenGL 转译
GameLoop ..> VendorMetalANGLE : GLES→Metal
GameLoop ..> VendorMoltenVK : Vulkan→Metal（备选）
VendorLWJGL ..> VendorOpenALSoft : 音频
InputBridge --> KeycodeMap : 键码转换
InputBridge ..> VendorLWJGL : 注入事件
JvmHost ..> VendorOpenALSoft : 音频初始化
```

### 4.3 时序图（Mermaid sequenceDiagram）—— 启动到可玩

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant LV as LaunchView
    participant LS as LaunchService
    participant RB as RuntimeBridge
    participant JIT as JitManager
    participant RC as RuntimeCapability
    participant MS as MetalSurface
    participant JH as JvmHost
    participant JRE as Vendor JRE (Zero/JIT)
    participant GFX as GL4ES+MetalANGLE
    participant GL as Vendor LWJGL/OpenAL
    participant IB as InputBridge
    participant DS as DiagnosticsService

    U->>LV: 点击「启动游戏」
    LV->>LS: launch(profileId)
    LS->>LS: buildCommand(profile, options, token)
    LS->>JIT: probe()
    JIT-->>LS: JitCapability (available / needsExternalHelper / requiresSideload)
    LS->>RB: capability()
    RB->>RC: 快照(jit, graphics, input, relay)
    RC-->>LS: 能力位

    alt JIT 不可用且无 Zero 打底
        RB-->>LS: isLauncherOnly=true
        LS-->>LV: runtimeNotIntegrated
        LV-->>U: 显示「仅启动器模式」+ 侧载/JIT 引导
    else 可运行
        MS->>MS: attachRenderer → 创建 MTLDevice/CAMetalLayer
        LS->>RB: start(command, env) async
        RB->>JH: boot(classpath, mainClass, args)
        alt Zero 打底模式
            JH->>JRE: 静态 libjvm.a + Zero 解释器 启动
        else HotSpot JIT 模式（侧载）
            JH->>JRE: JIT 已开，HotSpot JIT 启动
        end
        JRE->>GFX: LWJGL OpenGL 调用 → GL4ES → MetalANGLE
        GFX->>MS: present(frame) → Metal 成帧
        MS-->>U: MC 主菜单/世界画面
        JRE->>GL: OpenAL-soft 初始化（CoreAudio 后端）
        loop 每帧
            U->>IB: 触摸/键鼠/手柄
            IB->>IB: KeycodeMap 转换 → injectToRuntime
            IB->>GL: 注入键鼠事件
            GL->>JRE: 游戏逻辑处理
            JRE->>GFX: 提交下一帧
        end
        JRE->>DS: 输出游戏日志
        DS-->>LV: 实时日志流
    end
```

### 4.4 Vendor 组件职责与隔离边界

| 组件目录 | 职责 | 集成方式 | 与上层接口 |
|---|---|---|---|
| `Vendor/JRE` | 静态 `libjvm.a` + classlibs + classes；Zero/HotSpot 双模 | 静态库 + 构建脚本 | 仅 `JvmHost` 调用 |
| `Vendor/GL4ES` | OpenGL 1.x/2.x → OpenGL ES | 静态库/源码 | 经 LWJGL 绑定 |
| `Vendor/MetalANGLE` | OpenGL ES → Metal（Pojav 路线） | 静态 framework | 经 GL4ES 下游 |
| `Vendor/MoltenVK` | Vulkan → Metal（备选后端） | 静态库 | 经 `RendererPolicy` 选择 |
| `Vendor/LWJGL` | Java↔native 图形/音频/输入绑定（BSD-3） | 源码构建 + JNI 绑定 | `JvmHost`/`InputBridge` |
| `Vendor/OpenALSoft` | OpenAL 3D 音频，CoreAudio 后端 | 静态库（LGPL，见 §5） | `JvmHost` |
| `Vendor/libffi` | Zero 解释器 native 调用 | 静态库（MIT） | JRE 内部 |
| `Vendor/freetype` | 字体渲染 | 静态库（BSD-like） | JRE 内部 |

---

## 5. 开源组件合规清单

> **项目自身为 GPL-3.0**。下表逐项标注许可证、与 GPL-3.0 的兼容性、iOS 支持、版本/源码/集成方式/修改点。**待真机选型后填精确版本与 commit，并补齐 `LICENSE` 正文**。

### 5.1 候选组件合规表

| 组件 | 许可证 | 与 GPL-3.0 兼容 | iOS 支持现状 | 版本/来源 | 集成方式 | 修改点 |
|---|---|---|---|---|---|---|
| **OpenJDK mobile（静态 libjvm.a, Zero）** | GPL-2.0 **+ Classpath Exception (CPE)** | ⚠️ **HotSpot 核心 GPL-2.0-only 不带 CPE，须律师复核/架构隔离后判定**（法务复核 §2.2 更正：CPE 只覆盖带指定声明的类库文件，不覆盖 `libjvm`，不能自动消解与 GPL-3.0 的冲突；JRE 不进 IPA、用户按需独立下载、保持独立程序/独立分发） | ✅ 官方支持 arm64 静态构建（[公告](https://mail.openjdk.org/archives/list/mobile-dev@openjdk.org/message/HCUOXAZZI3HCUGLZR7M4ILZ6UOOEGZSE/)） | `openjdk/mobile` 仓库；[官方 iOS 页](https://openjdk.org/projects/mobile/ios.html) | 静态 `libjvm.a` + classlibs（须架构隔离，不以 JNI 链入启动器 Mach-O） | 记录构建脚本与补丁；附 CPE 与 Assembly Exception 全文、满足 GPLv2 §3 源码等价访问/≥3 年书面要约 |
| **Pojav/Amethyst 系 OpenJDK 8/17/21** | ⚠️ **GPL-2.0-only**（@Diatrus iOS port 为 GPLv2，[来源](https://gitee.com/zhaodan_admin/PojavLauncher_iOS)） | ⚠️ **高风险**：GPL-2.0-only 与 GPL-3.0 **不兼容**，引入会使整体须按 GPL-2.0 发布 → 法务复核或架构隔离（冲突根源是 HotSpot 的 GPL-2.0-only，非「Pojav 系专有」，即使换官方/Corretto 上游依旧存在）；剔除 8 个 Lucida 专有字体 | ✅ 已证实可跑 MC（[Amethyst](https://github.co.uk/orgs/AngelAuraMC/repositories)） | `angelauramc-openjdk-build` 构建产物 | 预编译静态 JRE | 仅在确认合规后引入；JRE 不进 IPA |
| **GL4ES** | **MIT** | ✅ 兼容（permissive，保留版权） | ✅ Pojav 使用（[来源](https://gitee.com/zhaodan_admin/PojavLauncher_iOS)） | `ptitSeb/gl4es` | 源码/静态库 | 保留 MIT 声明 |
| **MetalANGLE / ANGLE** | **BSD-3-Clause**（法务复核 §2.5 实测更正：上游 `kakashidinho/metalangle/LICENSE` 为 BSD-3-Clause，**非**早期误记的 BSD-2.0） | ✅ 兼容（permissive） | ✅ OpenGL ES on Metal，Pojav 已验证（[TribesPad 合规表](https://github.com/chrissotraidis/tribespad/raw/refs/heads/main/docs/THIRD-PARTY.md)） | `kakashidinho/metalangle` / ANGLE | 静态 framework | 保留 BSD 三条款与非背书声明 |
| **MoltenVK** | **Apache-2.0** | ✅ 兼容 GPL-3.0（one-way），保留 NOTICE + 专利条款 | ✅ iOS 仍推荐（KosmicKrisp 不支持 iOS），但已被 Khronos 弃用、社区维护（[Khronos](https://www.khronos.org/blog/from-portability-to-conformance-a-new-chapter-for-layered-vulkan-on-apple)） | `KhronosGroup/MoltenVK` 1.4.x | 静态库 | 保留 NOTICE；标注弃用风险 |
| **LWJGL / LWJGL3** | **BSD-3-Clause** | ✅ 兼容 | ✅ Pojav 定制版（[Amethyst lwjgl3](https://github.co.uk/AngelAuraMC)） | `lwjgl3` 3.3.x | 源码 + JNI 绑定 | 保留 BSD 声明 |
| **OpenAL Soft** | **LGPL-2.0-or-later**（HRTF 数据集 Apache-2.0） | ✅ 兼容（LGPL ≥2.0 可选 GPL-3.0 条款），**优先动态链接；若静态链接则须提供可重链接目标文件 `.o` + 链接脚本（LGPL-2.0 §6(a)）** | ✅ 支持 iOS + CoreAudio 后端（[官网](https://openal-soft.org/)） | `kcat/openal-soft` 1.25.x | 动态库优先（侧载真机可内嵌动态库）；静态库须附可重链接目标文件（见 §5.2） | 保留 LGPL 全文 + HRTF Apache-2.0 声明 + 可重链接目标文件 |
| **libffi** | MIT | ✅ 兼容 | ✅ Zero 解释器必需 | `sourceware.org/libffi` | 静态库 | 保留 MIT 声明 |
| **freetype** | **FTL 或 GPL-2.0（双许可）** | ⚠️ **选 FTL 才兼容 GPL-3.0**（FTL 与 GPL-3.0 兼容、与 GPL-2.0 不兼容；OpenJDK 内部组合须按实际构建核实） | ✅ | `freetype.org` | 静态库 | 保留 FTL 许可声明；核实实际构建选择 |
| **SDL（可选）** | zlib | ✅ 兼容 | ✅ | `libsdl-org/SDL` | 静态库 | 保留声明 |
| **ANGLE（直接路径备选）** | BSD-3-Clause | ✅ 兼容 | ⚠️ 需 Metal 后端构建 | Chromium ANGLE | 静态库 | 保留 BSD 声明 |

### 5.2 GPL-3.0 兼容性判定规则（ Engineer 必读）

| 上游许可证 | 与 GPL-3.0 关系 | 本项目的处理方式 |
|---|---|---|
| MIT / BSD-2 / BSD-3 / zlib | ✅ 兼容（permissive） | 静态链接 OK；保留版权声明与 LICENSE 全文即可 |
| Apache-2.0 | ✅ 兼容 GPL-3.0（单向） | 保留 NOTICE、专利授权条款；附 LICENSE 全文 |
| LGPL-2.0-or-later / LGPL-2.1 | ✅ 兼容（"or later" 允许 GPL-3.0） | **优先动态链接**（须随附 LGPL 全文与重链接所需源码/目标代码）；若静态链接须额外提供**可重链接目标文件 `.o` + 链接脚本 + 源码获取途径**。⚠️ **法务复核 §2.5 更正**：「iOS 禁用动态库」对**真机侧载**不准确——侧载 IPA 可内嵌动态库（该 JRE 资产自身即含 33 个 `.dylib`）；仅 **App Store** 审核受 Apple Guideline 2.5.2 / DPLA §3.3.1(B) 对下载/安装/执行代码及 `dlopen` 远程动态库的严格限制。本项目为社区非官方侧载版，**不应以「iOS 禁用动态库」作为唯一合规理由**，须区分侧载真机与 App Store 两种分发场景 |
| GPL-2.0 **+ Classpath Exception** | ⚠️ **不能自动认定兼容**（法务复核 §2.2 更正） | CPE 仅覆盖源文件头含 Oracle 指定声明的类库文件，**不覆盖 HotSpot `libjvm` 核心（GPL-2.0-only 不带 CPE）**；CPE 不消解 GPL-2.0-only 与 GPL-3.0 的冲突，也不是「CPE 万能论」。须靠**架构隔离（独立程序 / 独立分发，JRE 不进 IPA、不以 JNI 链入启动器 Mach-O）**或**许可调整**并经律师书面复核；附 CPE 全文 + `ASSEMBLY_EXCEPTION` + `THIRD_PARTY_README` |
| GPL-2.0-**only** | ❌ **不兼容 GPL-3.0** | 高风险：若引入，整体须按 GPL-2.0 发布；**法务复核前不得合入**；冲突根源是 HotSpot 的 GPL-2.0-only（换官方/Corretto 上游依旧存在），不能仅靠「改用带 CPE 的 OpenJDK」规避，须架构隔离或许可调整 |
| GPL-3.0 | ✅ 同许可证 | 可链接，须保留署名；禁止拷贝其启动器业务代码（违反原创约束） |
| AGPL-3.0（如 Terracotta） | ⚠️ 义务最重（网络使用亦触发开源） | 非必要不引入；若引入须单独合规审查 |

> **落地要求**：① 每个 Vendor 子目录必须有 `LICENSE` + `VERSION` + `SOURCE_URL` + `NOTICE` + `patches/`；② 更新 `docs/THIRD_PARTY_NOTICES.md`；③ 发布前做法务复核，尤其 OpenJDK 的 GPL-2.0-only 风险；④ 保留 FCL-Team 与所有上游署名；⑤ 维持「社区非官方版」声明。

---

## 6. 分阶段实施计划（M1–M5）

> 每个里程碑标注：产出、验证方式、是否需要真机、预估工作量。**未过真机验证的里程碑不得宣称完成**。

| 里程碑 | 目标 | 产出 | 验证方式 | 需真机 | 预估工作量 |
|---|---|---|---|---|---|
| **M1** | 云端编译出含运行时骨架的 IPA | 现有 Batch E 骨架 IPA（`Runtime/**` 协议/占位，`get-task-allow` 已注入） | `macos-latest` 上 `xcodegen generate` + `xcodebuild archive` + `ldid` 打包成功 | ❌ 否 | ✅ **已达成**（当前基线） |
| **M2** | 真机上能初始化图形 surface | `MetalSurface` 创建 `MTLDevice` + `CAMetalLayer`，清屏为固定色并提交帧 | 真机运行，画面显示纯色帧（非黑屏）、日志确认帧提交 | ✅ 是 | 0.5–1 人月 |
| **M3** | 能加载并执行一段 Java 字节码 | 集成 Vendor `libjvm.a`（Zero 模式），运行 HelloWorld / 最小 class | 真机（或 x64 模拟器先用 HotSpot JIT 验证）日志输出 "Hello"；确认无 W^X 违规 | ✅ 是（模拟器可预验） | 2–4 人月 |
| **M4** | 能渲染一个方块 | GL4ES + MetalANGLE 转译通，最小 OpenGL 场景画一个立方体 + 触摸旋转视角 | 真机显示可交互方块；`InputBridge` 注入生效 | ✅ 是 | 2–4 人月 |
| **M5** | 能加载 `.minecraft` | 读版本 JSON、展开 jar classpath、加载 assets、进入 MC 主菜单/创建一个世界 | 真机进入主菜单并能新建/载入世界（G1∧G2∧G3∧G4 全成立） | ✅ 是 | 3–6 人月 |

**合计**：约 **8–16 人月**（不含从零自研 JVM；含 JIT 侧载环境调优）。⚠️ 显著高于原 T03 估算 4–8 人月，主因是 JVM/图形栈集成与真机调优的现实成本。

### 6.1 里程碑依赖与门控

```mermaid
graph LR
    M1[M1 运行时骨架 IPA<br/>已达成] --> M2[M2 图形 surface<br/>真机]
    M2 --> M3[M3 Java 字节码执行<br/>真机/模拟器]
    M3 --> M4[M4 渲染方块<br/>真机]
    M4 --> M5[M5 加载 .minecraft<br/>真机]
    M3 -.Zero 解释器打底.-> M4
    JIT{{JIT 侧载环境<br/>TrollStore/StikDebug/AltJIT}} -.影响帧率.-> M4
    JIT -.影响帧率.-> M5
    style M1 fill:#e6ffe6,stroke:#009900
    style M3 fill:#fff4e6,stroke:#cc8800
    style M5 fill:#ffe6e6,stroke:#cc0000
```

> **门控规则**：M2 失败（Metal 成帧不通）则暂停后续，回退「仅启动器模式」；M3 用 Zero 解释器可先跑通「能执行」，但 M4/M5 的「可玩帧率」强依赖 JIT（见 §2.1 B3），需在 M3 后尽早做 JIT spike。

---

## 7. 真机验证清单（核心交付之一）

> 本沙箱无法执行；以下为**必须在 Mac + 真机环境**逐项验证的点，每项给出验证步骤与成功判据。

| # | 验证点 | 验证步骤 | 成功判据 | 关联里程碑 |
|---|---|---|---|---|
| V1 | **JIT 获取（TrollStore 档）** | iOS 14–17.0 设备用 TrollStore 安装 IPA → 打开 App（自动 JIT） | 日志确认 `get-task-allow` 生效；`JitManager.probe()` 返回 `.available`；`sysctl`/ptrace 自查可写可执行页成功 | M3/M4 |
| V2 | **JIT 获取（17.0.1+ 档）** | iOS 17.4+ 设备安装 SideStore + StikDebug（或 AltJIT）→ 按文档开 JIT | App 前台时 JIT 生效；强制退出后失效需重开（符合 [AltJIT 行为](https://github.com/altstoreio/FAQ/blob/main/altstore-classic/enabling-jit/altjit.md)） | M3/M4 |
| V3 | **Metal 渲染** | 真机运行 M2 构建 → 观察 `MetalSurface` | CAMetalLayer 显示固定色帧、无黑屏、日志有帧提交记录、`MTLDevice` 非空 | M2 |
| V4 | **动态库加载策略** | 确认所有 Vendor 组件以静态 `.a`/framework 链接，尝试 `dlopen` 外部库 | 静态链接符号全部解析；`dlopen` 任意动态库被系统拒绝（确认 B4 绕行正确） | M1/M3 |
| V5 | **JVM 启动（Zero）** | 真机/模拟器运行 `libjvm.a` + HelloWorld class | 日志输出 "Hello"；无 SIGBUS/SIGSEGV（按 [OpenJDK 已知问题](https://openjdk.org/projects/mobile/ios.html) 需 `process handle -s false`）；无 W^X 违规 | M3 |
| V6 | **JVM 启动（JIT）** | 侧载 JIT 环境运行 HotSpot JIT 版 OpenJDK | JIT 生效、启动速度显著快于 Zero；日志确认 JIT 编译事件 | M4/M5 |
| V7 | **图形转译** | GL4ES→MetalANGLE 跑最小 OpenGL 立方体 | 真机显示立方体；切换 MoltenVK 后端亦能成帧（RendererPolicy 双后端） | M4 |
| V8 | **输入注入** | 触摸/外接键鼠/手柄 → `InputBridge` → LWJGL → 游戏 | 角色移动、视角旋转、菜单点击均有响应；键码映射正确 | M4/M5 |
| V9 | **文件系统权限** | `.minecraft` 落在 `Application Support/FCL-CE/`，JVM `-Duser.home/-Duser.dir` 重定向 | 版本 jar/assets/saves 读写成功；重启后存档保留；无沙盒拒绝日志 | M5 |
| V10 | **音频（可选）** | OpenAL-soft CoreAudio 后端初始化 | 游戏音效播放；无音频设备错误 | M5 |
| V11 | **.minecraft 加载** | 放一个真实版本（如 1.12.2 + 轻量设置）→ 启动 | G1∧G2∧G3∧G4 全部成立；进入主菜单并能新建世界 | M5 |
| V12 | **性能与稳定性** | 连续运行 30 分钟，监测内存/帧率/发热 | 无 OOM/崩溃；帧率在 JIT 下达到「可玩」水平（需与用户约定阈值） | M5 |

> **验证环境准备**：Mac + Xcode 15+、目标真机（TrollStore 覆盖系统优先）、侧载工具链（TrollStore / SideStore + StikDebug / AltJIT）、开发者模式开启。

---

## 8. 当前环境的诚实边界

| 能力 | 本沙箱（Linux）能做到 | 做不到 |
|---|---|---|
| 技术方案 | ✅ 本文档（含事实核实、路线对比、合规清单、里程碑、验证清单） | — |
| 云端编译 | ✅ 经 GitHub `macos-latest` 产出含运行时**骨架**的 IPA（M1，已跑通 workflow） | ❌ 无法在本地编译/签名 |
| 运行时实做 | ❌ 不改 Swift 源码（本任务约束） | ❌ 不实现真实 JVM/图形/输入代码 |
| 真机验证 | ❌ 无 Xcode/真机 | ❌ M2–M5 全部无法验证 |
| 结果承诺 | ✅ 诚实评估可行性 | ❌ **不保证「能玩」** |

> **一句话边界**：本沙箱能交付「方案 + 云端编译含运行时骨架的 IPA」，**不能**交付「真机验证过的、保证能玩的 MC Java 运行时」。所有 M2–M5 结论在真机验证前均为**设计假设**。

---

## 9. 决策建议（给主理人）

### 9.1 明确建议

| 决策项 | 建议 |
|---|---|
| **投入路线** | **路线 A（真 JVM 移植）**，双模策略：Zero 解释器打底（合法无 JIT）+ JIT 加速可选（侧载环境）。否决 B（不可行），C 仅作降级演示备选、不作主线 |
| **图形栈** | 优先 **MetalANGLE（BSD）** + GL4ES（Pojav 已验证路线），MoltenVK 作备选（iOS 可用但已被 Khronos 弃用，勿选 KosmicKrisp） |
| **起步动作** | 先做 **JIT spike（V1/V2）+ M2 图形 surface**，这两项是「能否真玩」的前置门控；M3 可先用 x64 模拟器 + HotSpot JIT 验证字节码执行，降低真机成本 |
| **合规前置** | 启动前先做 **OpenJDK 许可证法务复核**（GPL-2.0-only vs CPE），确定 Vendor JRE 来源；否则 M3 之后可能返工 |
| **期望管理** | 明确告知用户：**工程量 8–16+ 人月**（远超原估算）；**无 JIT 环境基本不可玩**；**无法上架 App Store**（JIT + 模拟器 + GPL 三重障碍）；仅侧载 |

### 9.2 需要用户准备什么

| # | 准备项 | 用途 | 优先级 |
|---|---|---|---|
| 1 | **Mac + Xcode 15+**（或可用 GitHub Actions） | 运行时实做编译、签名、打包 | P0 |
| 2 | **真机**：iOS 14–17.0 建议 TrollStore 设备（自动 JIT，体验最佳）；17.0.1+ 需另备 SideStore + StikDebug 或 AltJIT | M2–M5 真机验证、JIT 获取 | P0 |
| 3 | **明确接受引入开源依赖**（JVM/GL4ES/MetalANGLE/LWJGL/OpenAL 等）作为 Vendor，符合双轨原创边界 | 路线 A 前提 | P0 |
| 4 | **确认 GPL 合规立场**：是否接受 GPL-3.0 分发义务、是否接受法务复核 OpenJDK 许可证 | 合规前置 | P0 |
| 5 | **接受「可能到不了可玩」的风险**：若 JIT spike 或图形栈失败，回退「仅启动器模式 + 降级演示」 | 期望管理 | P0 |
| 6 | 外接键鼠/手柄（可选） | 输入注入验证（V8） | P1 |

### 9.3 给主理人的一句话回报

> **能真玩的唯一路线是 A（真 JVM + 图形转译 + 侧载 JIT），技术上被 Pojav/Amethyst 证实可行，但工程量大（8–16+ 人月）、强依赖侧载与 JIT、无法上架；路线 B 客观不可行、路线 C 不是真 MC。本沙箱只能交付方案与云端骨架 IPA，「能不能真玩」必须由用户在 Mac + 真机 + 侧载环境完成 M2–M5 验证后才能回答。**

---

## 附录 A：本方案引用的技术事实来源（2026-12-21 核实）

| # | 事实 | 来源链接 |
|---|---|---|
| S1 | PojavLauncher 2025-09 归档、Amethyst 接手；iOS 侧载 + JIT；跑真实 MC Java | [pojavlauncher.cc](https://pojavlauncher.cc/)、[vgsources](https://vgsources.com/how-to-play-minecraft-java-edition-on-android-ios-with-pojav-launcher) |
| S2 | Amethyst-iOS（Objective-C，GPL-3.0，iOS 14+，17/18 需电脑），JIT 方案表 | [AngelAuraMC 组织](https://github.co.uk/orgs/AngelAuraMC/repositories)、[Amethyst-iOS README](https://github.com/arska540-sketch/Amethyst-iOS) |
| S3 | JIT 方案支持的 iOS 版本/架构；TrollStore 14.0β2–16.7RC/17.0；StikDebug 17.4–26.x | [iOS-JIT-Enablers](https://github.com/stossy11/iOS-JIT-Enablers) |
| S4 | AltJIT iOS 17+ 需 macOS + pymobiledevice3==2.30.0；JIT 到强制退出失效 | [AltStore FAQ](https://github.com/altstoreio/FAQ/blob/main/altstore-classic/enabling-jit/altjit.md) |
| S5 | OpenJDK arm64 iOS 用 Zero 解释器（禁动态代码生成）；需 libffi/freetype；SIGSEGV/SIGBUS 已知问题 | [OpenJDK iOS 官方页](https://openjdk.org/projects/mobile/ios.html) |
| S6 | JDK-8346233 静态 libjvm.a + Zero 解释器不违反 W^X；性能有限、需 AOT/footprint 工作 | [OpenJDK mobile-dev 公告](https://mail.openjdk.org/archives/list/mobile-dev@openjdk.org/message/HCUOXAZZI3HCUGLZR7M4ILZ6UOOEGZSE/) |
| S7 | GraalVM native-image 不支持动态类加载、反射需配置、闭世界假设 | [LIMITATIONS.md](https://github.com/Crixalis2013/graal/blob/master/substratevm/LIMITATIONS.md)、[GraalVM Reflection](https://www.graalvm.org/jdk21/reference-manual/native-image/dynamic-features/Reflection/) |
| S8 | MoltenVK Apache-2.0、2026-10/11 被 Khronos 弃用，KosmicKrisp 不支持 iOS | [Khronos 博客](https://www.khronos.org/blog/from-portability-to-conformance-a-new-chapter-for-layered-vulkan-on-apple) |
| S9 | GL4ES=MIT、MetalANGLE/ANGLE=BSD、OpenAL Soft=LGPL-2.0+、SDL=zlib | [TribesPad 合规表](https://github.com/chrissotraidis/tribespad/raw/refs/heads/main/docs/THIRD-PARTY.md)、[OpenAL Soft 官网](https://openal-soft.org/) |
| S10 | Pojav iOS 组件许可证清单（其自记 MetalANGLE=BSD-2.0 与上游实测不符；法务复核 §2.5 更正为 **BSD-3-Clause**，以 `kakashidinho/metalangle/LICENSE` 为准）：GL4ES=MIT、MetalANGLE=**BSD-3-Clause**、OpenJDK iOS port=GPLv2、LWJGL3=BSD-3 | [PojavLauncher_iOS 许可证清单](https://gitee.com/zhaodan_admin/PojavLauncher_iOS)、[MetalANGLE LICENSE](https://github.com/kakashidinho/metalangle/blob/master/LICENSE) |
| S11 | iOS W^X / JIT 禁令 / 动态库限制 / App Store 2.5.2 | [iisidc 技术分析](https://www.iisidc.cn/archives/79268) |
| S12 | Pojav iOS 分层架构（JVM 适配/图形桥接/输入抽象/资源下载）、JIT 原理 | [GitCode 技术分析](https://blog.gitcode.com/240fa968b9baf27d7a3807b1a728c35f.html)、[架构解析](https://blog.gitcode.com/ed803a76da4aefdffe03abab06cc3d78.html) |

> 本文档为架构设计产物，**未修改任何 iOS 源码、未触碰 Android 工程、未执行 git commit/push**。所有真机行为在验证前均视为「设计假设」。
