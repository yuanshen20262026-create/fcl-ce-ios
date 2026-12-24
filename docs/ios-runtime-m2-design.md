# FCL-CE iOS 运行时层 M2 里程碑设计（真实 Metal 成帧 + 真实 JIT 探测 + 真实输入事件管线）

| 项目 | 内容 |
|---|---|
| 文档版本 | v1.0（M2 纯原创代码实现设计） |
| 日期 | 2026-12-24 |
| 作者 | 高见远（Gao）· 架构师 |
| 项目 | FCL-CE iOS 版（`/workspace/FCL-iOS`），Swift + SwiftUI，最低 iOS 15，Swift 5.9 |
| 定位 | T03 路线（`docs/ios-runtime-t03-plan.md`）中 **M2 里程碑**的代码设计；把运行时层从「占位骨架」推进到「真实 Metal 成帧 + 真实 JIT 探测 + 真实输入事件分发」 |
| 范围约束 | 仅设计，不改任何现有 Swift 源码；不引入任何第三方二进制；不宣称游戏可玩；`RuntimeBridge.start()` 仍须如实返回 `.failure` |
| 上游依据 | `Runtime/**` 现有 8 个 Swift 文件、`Features/Launch/RuntimePlaceholderView.swift`、`Features/Settings/SettingsView.swift`、`Core/Services/LaunchService.swift`、`Core/Utils/Logging.swift`、`Core/Models/FclError.swift`、`project.yml`、`.github/workflows/build-ios.yml`、`docs/ios-runtime-t03-plan.md` §6 M2 / §7 V1–V5 |
| 许可与署名 | GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创，不读取或拷贝 FCL Android / Pojav / Amethyst 源码 |

> **一句话边界（先读）**：本设计交付的是「M2 底层能力的真实代码实现」——真机上 `MetalSurface` 会创建 `MTLDevice` 并以 `CADisplayLink` 提交固定色帧、`JitManager` 会用 `sysctl` + `mmap/mprotect` 给出真实 JIT 结论、`InputBridge` 会真实分发事件；但 **JVM 仍未集成，`RuntimeBridge.start()` 恒返回失败、`status()` 恒为 `.notIntegrated`，绝不宣称游戏可玩**。所有真机行为须经 V1–V5 验证后方可确认。

---

## Part A：系统设计

### 1. 实现方案与框架选型

#### 1.1 技术难点与选型结论

| 难点 | 选型 | 理由 |
|---|---|---|
| iOS 15 上真实 Metal 成帧，且不新增 `.metal` 编译阶段 | `Metal` + `QuartzCore` + 内联 shader 字符串 + `MTLDevice.makeLibrary(source:options:)` | `MTLCreateSystemDefaultDevice()`（iOS 8+）、`CAMetalLayer`（iOS 8+）、`makeLibrary(source:options:)`（iOS 8+）均为 iOS 15 可用公开 API；内联 shader 避免在 `project.yml` 中新增 XcodeGen build phase，降低云端编译风险 |
| 按显示刷新率持续提交帧 | `CADisplayLink(target:selector:)` + `preferredFramesPerSecond`（iOS 10+） | 不使用 iOS 16+ 独有 API；`CADisplayLink` 回调在主线程，天然满足 UIKit/Metal 主线程约束 |
| 真实 JIT 能力探测且绝不崩溃、不提权 | `Darwin`：`sysctl` / `sysctlbyname` + `mmap` + `mprotect` + `munmap` | 只用公开系统接口；**只申请/探测/立即释放，绝不向映射页写入或跳转执行任何机器码**；任何 `errno` 失败即保守降级 |
| 输入事件分发给消费者且预留注入接口 | `Combine`（`PassthroughSubject`）+ 闭包监听注册/注销 | `Combine` 为 iOS 13+；一套 `subject` 同时支撑「Block 回调」与「Combine 订阅」两种消费方式，代码量最小 |
| 自检视图实时展示成帧状态 | `ObservableObject` + `@Published`（Combine）+ `@StateObject`（SwiftUI，iOS 14+） | 明确**不使用** `@Observable`（iOS 17+）、`SwiftData`（iOS 17+）、Swift 6 严格并发特性 |
| 保持「禁止静默成功」不变量 | 能力位（`RuntimeCapability`）与运行许可（`start()`）解耦 | 能力位表示「探测到什么」，新增 `isGameRuntimeReady()` 要求 `jvmIntegrated == true`（M2 恒为 false），确保 `start()` 与 `status()` 绝不误报 |

#### 1.2 架构模式与依赖方向

沿用既有分层单向依赖：`Features → Core → Runtime`（`Runtime/Vendor/**` 仅作规范骨架，本轮不触碰、不引入二进制）。`Features`/`Core` 仍只依赖 `RuntimeBridging` 协议；新增的自检视图直接依赖 `Runtime` 的公开类型（同为 Swift 目标内，无跨层违例）。

#### 1.3 逐文件改动与理由

| 文件 | 改动 | 为什么这样改 |
|---|---|---|
| `Runtime/MetalSurface.swift` | **重写**：真实 `MTLDevice` / `CAMetalLayer` / `MTLCommandQueue` / `MTLRenderPipelineState`；内联 vertex/fragment shader；`CADisplayLink` 清屏为固定色并绘制全屏三角形后 `commit()`；处理 `MTLDevice` 不可用、`layoutSubviews` bounds 变化、前后台暂停/恢复、内存警告；新增 `MetalSurfaceSnapshot` / `MetalSurfaceTelemetry` / `MetalGraphicsProbe` | 这是 M2「纯色帧非黑屏、日志有帧提交」的核心代码实现；静态探测 `probeGraphicsCapability()` 供 `RuntimeBridge.capability()` 在无 UIView 时调用 |
| `Runtime/GameSurfaceHostingView.swift` | **修改**：`makeUIView`/`updateUIView` 绑定 `rendererName`、`telemetry` 并调用 `start()`；`dismantleUIView` 调用 `stop()`；`UIViewRepresentable` 生命周期精确驱动 MetalSurface 启停 | 原实现只 `attachRenderer`，不控制启停；M2 需把 SwiftUI 视图生命周期与 `CADisplayLink` 绑定，避免离屏空转或泄漏 |
| `Runtime/JitManager.swift` | **修改**：`probe()` 改为调用 `probeDetailed()`；新增 `sysctl`（`kern.hv_vmm_present` / `kern.osrelease` / `hw.machine` / `kinfo_proc.p_flag` 的 `CS_DEBUGGED`、`P_TRACED`）+ `mmap`/`mprotect` 可执行页探测；保守降级映射回既有 `JitCapability`；保留 `guidance`/`guideURL`/`openSystemJITGuide` 行为 | 替换固定 `.requiresSideload`；探测结论有据可查（`JitProbeReport`），供自检 UI 展示；绝不提权、绝不执行映射页 |
| `Runtime/InputBridge.swift` | **修改**：新增 `ListenerID`、闭包监听注册/注销、`eventPublisher`（Combine）、`send()` 真实分发 + 统计与快照；仍不注入游戏 | 建立 M2 可验证的事件管线，为后续 native 注入预留消费者接口；主线程串行化保证 `PassthroughSubject` 安全 |
| `Runtime/RuntimeCapability.swift` | **修改**：保留四位布尔与 `.launcherOnly` / `isLauncherOnly()` / `summary()`；新增证据字段与 `jvmIntegrated`（恒 false）、`isGameRuntimeReady()`；明确 `graphics`/`input` 位的 M2 语义 | 让 `capability()` 反映真实探测，同时用 `isGameRuntimeReady()` 兜住「禁止静默成功」，`LaunchService.isLauncherOnly()` 语义不引发误判游戏可用 |
| `Runtime/RuntimeBridge.swift` | **修改**：`RuntimeUnavailability` 增 `.jvmNotIntegrated`；`capability()` 聚合 `MetalSurface.probeGraphicsCapability()`、`JitManager.probeDetailed()`、`InputBridge.snapshot()` 生成真实快照；`start()` 仍 `.failure(FclError)`，失败原因附真实能力摘要；`status()` 仍 `.notIntegrated` | 满足「能力位真实、启动仍不可用」的 M2 硬约束，错误码 `RUNTIME_NOT_INTEGRATED` 保持不变以兼容现有调用方 |
| `Features/Settings/RuntimeSelfCheckView.swift` | **新增**：运行时自检视图，内嵌 `GameSurfaceHostingView` 展示真实纯色帧与帧计数，展示 JIT 探测明细、能力快照、输入管线测试按钮，顶部固定「游戏运行时未集成」诚实横幅 | 用户要求「直观看到 M2 的真实进展」；复用现有 `GameSurfaceHostingView`/`MetalSurfaceTelemetry`，不另造渲染通道 |
| `Features/Settings/SettingsView.swift` | **修改**：在「工具」分组增加 `NavigationLink("运行时自检") { RuntimeSelfCheckView() }` | 提供稳定入口，沿用现有设置页导航风格 |
| `Features/Launch/LaunchView.swift` | **修改**：`navigationLinks` 从 `EmptyView()` 改为 `NavigationLink("运行时自检") { RuntimeSelfCheckView() }` | 启动页即可直达自检，便于真机验收 M2；1 行改动，不打扰现有启动按钮与 `RuntimePlaceholderView()` |
| `Runtime/README.md` | **修改**：把 M2 已实现项从「占位表」移到「已实现」，保留 V1–V5 与诚实边界 | 避免文档与代码不一致，维持 GPL 项目文档纪律 |

---

### 2. 文件列表及相对路径

| 相对路径 | 状态 | 说明 |
|---|---|---|
| `Runtime/MetalSurface.swift` | 修改（重写） | 真实 Metal 成帧 + 静态图形探测 + 遥测 |
| `Runtime/GameSurfaceHostingView.swift` | 修改 | 启停/后端名/遥测桥接 |
| `Runtime/JitManager.swift` | 修改 | 真实 `sysctl` + `mmap/mprotect` 探测 |
| `Runtime/InputBridge.swift` | 修改 | 事件分发 / 监听注册注销 / Combine |
| `Runtime/RuntimeCapability.swift` | 修改 | 能力快照 + 证据 + `isGameRuntimeReady()` |
| `Runtime/RuntimeBridge.swift` | 修改 | 能力聚合 + `start()` 如实失败 |
| `Features/Settings/RuntimeSelfCheckView.swift` | **新增** | 运行时自检视图 |
| `Features/Settings/SettingsView.swift` | 修改（1 行） | 自检入口 |
| `Features/Launch/LaunchView.swift` | 修改（1 行） | 自检入口 |
| `Runtime/README.md` | 修改 | 同步 M2 状态表 |

> 不变文件：`Runtime/KeycodeMap.swift`、`Runtime/RendererPolicy.swift`；`Runtime/Vendor/**` 本轮完全不动（不含任何二进制）。无新增配置文件、无新增第三方包。

---

### 3. 数据结构与接口（类图 Mermaid）

```mermaid
classDiagram
direction LR

%% ===== 新增/修改的支撑类型 =====
class MetalSurfaceSnapshot {
  +MetalSurfaceState state
  +String? deviceName
  +String rendererName
  +UInt64 frameCount
  +Date? lastFrameAt
  +String? pauseReason
  +String? errorMessage
  +String summary() String
}
class MetalSurfaceState {
  <<enumeration>>
  idle
  rendering
  paused
  deviceUnavailable
  pipelineFailed
  stopped
}
class MetalSurfaceTelemetry {
  <<ObservableObject>>
  +MetalSurfaceSnapshot snapshot
  +update(MetalSurfaceSnapshot) Void
}
class MetalGraphicsProbe {
  +Bool deviceAvailable
  +Bool pipelineAvailable
  +String? deviceName
  +String? failureReason
  +String summary() String
}
class JitProbeReport {
  +JitCapability capability
  +Int? hvVmmPresent
  +String? osRelease
  +String? machine
  +Int32? processFlags
  +Bool csDebugged
  +Bool pTraced
  +ExecutableMemoryProbe executableMemory
  +String conclusion
  +Date probedAt
}
class ExecutableMemoryProbe {
  <<enumeration>>
  rwxMappable
  mmapDenied(Int32)
  mprotectDenied(Int32)
  unknown
}
class JitCapability {
  <<enumeration>>
  available
  needsExternalHelper
  requiresSideload
  unknown
  +Bool isUsable
}
class InputBridgeSnapshot {
  +UInt64 listenerCount
  +UInt64 dispatchedCount
  +String? lastEvent
  +Date? lastDispatchAt
  +String summary() String
}

%% ===== Runtime 核心类 =====
class MetalSurface {
  <<UIView>>
  +String rendererName
  +MetalSurfaceTelemetry? telemetry
  +MTLDevice? device
  +MTLCommandQueue? commandQueue
  +MTLRenderPipelineState? pipelineState
  +CADisplayLink? displayLink
  +start() Void
  +stop() Void
  +attachRenderer(named String) Void
  +snapshot() MetalSurfaceSnapshot
  +static probeGraphicsCapability() MetalGraphicsProbe
  -setupMetal() Bool
  -buildPipeline() Bool
  -updateDrawableSize() Void
  -renderFrame(CADisplayLink) Void
  -pauseForBackground() Void
  -resumeForForeground() Void
  -handleMemoryWarning() Void
}
class GameSurfaceHostingView {
  <<UIViewRepresentable>>
  +String rendererName
  +MetalSurfaceTelemetry? telemetry
  +makeUIView(Context) MetalSurface
  +updateUIView(MetalSurface, Context) Void
  +dismantleUIView(MetalSurface, Coordinator) Void
}
class JitManager {
  +static shared JitManager
  +probe() JitCapability
  +probeDetailed() JitProbeReport
  +guidance(JitCapability) String
  +guideURL(JitCapability) URL?
  +openSystemJITGuide(completion) Bool
  -sysctlInt(String) Int?
  -sysctlString(String) String?
  -readProcessFlags() Int32?
  -probeExecutableMemory() ExecutableMemoryProbe
}
class InputBridge {
  +static shared InputBridge
  +eventPublisher AnyPublisher~InputEvent, Never~
  +addListener((InputEvent) Void) ListenerID
  +removeListener(ListenerID) Void
  +removeAllListeners() Void
  +send(InputEvent) Void
  +glfwCode(String) Int?
  +snapshot() InputBridgeSnapshot
}
class RuntimeCapability {
  +Bool jit
  +Bool graphics
  +Bool input
  +Bool relay
  +Bool jvmIntegrated
  +String? jitDetail
  +String? graphicsDetail
  +String? inputDetail
  +Date? probedAt
  +static launcherOnly RuntimeCapability
  +isLauncherOnly() Bool
  +isGameRuntimeReady() Bool
  +summary() String
}
class RuntimeBridge {
  +currentStatus RuntimeStatus
  +start(command, environment) async Result~Void, FclError~
  +stop() async
  +status() RuntimeStatus
  +capability() RuntimeCapability
  -buildSnapshot() RuntimeCapability
}
class RuntimeBridging {
  <<protocol>>
  +start(command, environment) async Result~Void, FclError~
  +stop() async
  +status() RuntimeStatus
  +capability() RuntimeCapability
}

%% ===== Features 自检入口 =====
class RuntimeSelfCheckView {
  <<View>>
  -MetalSurfaceTelemetry telemetry
  -JitProbeReport jitReport
  -RuntimeCapability capability
  -InputBridgeSnapshot inputSnapshot
  +reloadAll() Void
  +runInputSelfTest() Void
}
class SettingsView {
  <<View>>
}
class LaunchView {
  <<View>>
}

%% ===== 关系 =====
RuntimeBridging <|.. RuntimeBridge : 实现
RuntimeBridge ..> RuntimeCapability : 产出真实快照
RuntimeBridge ..> JitManager : probeDetailed()
RuntimeBridge ..> MetalSurface : probeGraphicsCapability()
RuntimeBridge ..> InputBridge : snapshot()
RuntimeBridge ..> FclError : start() 返回失败

JitManager ..> JitProbeReport : 产出
JitManager ..> JitCapability : 判定
JitProbeReport *-- ExecutableMemoryProbe : 包含

MetalSurface ..> MetalSurfaceSnapshot : 产出
MetalSurface ..> MetalGraphicsProbe : 静态探测产出
MetalSurface --> MetalSurfaceTelemetry : 回传快照
MetalSurfaceTelemetry *-- MetalSurfaceSnapshot : 持有
MetalSurfaceState <.. MetalSurfaceSnapshot : 类型引用

GameSurfaceHostingView --> MetalSurface : 创建/启停/后端名
GameSurfaceHostingView --> MetalSurfaceTelemetry : 透传

InputBridge --> KeycodeMap : 键码转换
InputBridge ..> InputBridgeSnapshot : 产出
InputBridge ..> InputEvent : 分发

SettingsView --> RuntimeSelfCheckView : 工具入口
LaunchView --> RuntimeSelfCheckView : 启动页入口
RuntimeSelfCheckView --> GameSurfaceHostingView : 展示纯色帧
RuntimeSelfCheckView --> MetalSurfaceTelemetry : @StateObject
RuntimeSelfCheckView --> JitManager : probeDetailed()
RuntimeSelfCheckView --> RuntimeBridge : capability()
RuntimeSelfCheckView --> InputBridge : send() / snapshot()
```

---

### 4. 程序调用流程（时序图 Mermaid）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant SV as SettingsView/LaunchView
    participant SC as RuntimeSelfCheckView
    participant RB as RuntimeBridge
    participant GP as MetalSurface.probeGraphicsCapability
    participant JIT as JitManager
    participant IB as InputBridge
    participant RC as RuntimeCapability
    participant GSH as GameSurfaceHostingView
    participant MS as MetalSurface
    participant TL as MetalSurfaceTelemetry
    participant DL as CADisplayLink
    participant MT as Metal(MTLDevice/Queue/Pipeline)
    participant LG as Logging

    U->>SV: 点击「运行时自检」
    SV->>SC: 呈现自检页
    SC->>SC: onAppear → reloadAll()

    %% 1) 能力快照（真实探测）
    SC->>RB: capability()
    RB->>GP: probeGraphicsCapability()
    GP->>MT: MTLCreateSystemDefaultDevice()
    MT-->>GP: device / nil
    opt device 非空
        GP->>MT: makeLibrary(source:) + makeRenderPipelineState()
        MT-->>GP: pipeline 可用 / 失败原因
    end
    GP-->>RB: MetalGraphicsProbe(deviceAvailable, pipelineAvailable, deviceName)
    RB->>JIT: probeDetailed()
    JIT->>JIT: sysctl(kern.hv_vmm_present / osrelease / hw.machine / kinfo_proc.p_flag)
    JIT->>JIT: mmap(MAP_JIT RWX) 或 mmap(RW)+mprotect(RWX) → 立即 munmap
    JIT-->>RB: JitProbeReport(capability, sysctl, processFlags, executableMemory)
    RB->>IB: snapshot()
    IB-->>RB: InputBridgeSnapshot(listenerCount, dispatchedCount)
    RB->>RC: 组装真实快照(jit/graphics/input/relay + 证据 + jvmIntegrated=false)
    RC-->>RB: RuntimeCapability
    RB-->>SC: 能力快照（isGameRuntimeReady()==false）
    SC->>SC: onReceive(jitReport) 显示 JIT 结论/明细

    %% 2) Metal 真实成帧
    SC->>GSH: 渲染 GameSurfaceHostingView(telemetry)
    GSH->>MS: MetalSurface() + attachRenderer(named:) + telemetry = ...
    GSH->>MS: start()
    MS->>MT: MTLCreateSystemDefaultDevice() + CAMetalLayer.device
    alt device 可用
        MS->>MT: makeCommandQueue() + makeLibrary(source:) + makeRenderPipelineState()
        alt pipeline 成功
            MS->>DL: CADisplayLink(target, #selector(renderFrame:)) 加入 .main/.common
            MS->>TL: update(.rendering, deviceName, frameCount=0)
            loop 每显示帧
                DL->>MS: renderFrame(_)
                MS->>MS: layoutSubviews 已同步 drawableSize
                MS->>MT: nextDrawable() → MTLRenderPassDescriptor(clear=固定色)
                MS->>MT: setRenderPipelineState + drawPrimitives(全屏三角形)
                MS->>MT: present(drawable) + commit()
                MT-->>U: 屏幕显示固定色帧（非黑屏）
                MS->>MS: frameCount += 1
                MS->>LG: note("Metal 帧提交成功 {frame=...,device=...}")
                MS->>TL: update(frameCount, lastFrameAt)（首帧/节流）
            end
        else pipeline 失败
            MS->>LG: error("Metal 渲染管线创建失败")
            MS->>TL: update(.pipelineFailed, errorMessage)
        end
    else device 不可用
        MS->>LG: error("MTLDevice 不可用")
        MS->>TL: update(.deviceUnavailable, errorMessage)
    end

    %% 3) 生命周期与内存
    U->>U: App 进入后台 / 收到内存警告
    MS->>MS: pauseForBackground() / handleMemoryWarning()（暂停 displayLink）
    MS->>TL: update(.paused, pauseReason)
    U->>U: 回到前台
    MS->>MS: resumeForForeground()（恢复 displayLink）
    MS->>TL: update(.rendering)

    %% 4) 输入事件管线自检（不注入游戏）
    U->>SC: 点击「发送测试事件」
    SC->>IB: addListener(闭包) → ListenerID（测试期注册）
    SC->>IB: send(.keyDown("space")) + send(.keyUp("space"))
    IB->>IB: dispatchedCount += 1，记录 lastEvent
    IB->>LG: note("输入事件分发（未注入游戏）")
    IB-->>SC: 闭包回调收到 InputEvent
    SC->>IB: removeListener(id)
    SC->>IB: snapshot()
    IB-->>SC: InputBridgeSnapshot
    SC->>SC: 显示分发计数与「未注入游戏」提示

    %% 5) 禁止静默成功：start() 仍如实失败
    U->>SC: 查看「启动能力 / start() 状态」
    SC->>RB: start(command, environment) async
    RB->>RB: buildSnapshot() 记录真实探测证据
    RB->>LG: structured("运行时未集成，拒绝启动", fields: capability.summary())
    RB-->>SC: .failure(FclError("RUNTIME_NOT_INTEGRATED", ...))
    SC-->>U: 显示「游戏运行时未集成 · 不代表游戏可玩」
```

---

### 5. Anything UNCLEAR（本轮假设与待明确事项）

1. **真机 JIT 判据的边界**：`CS_DEBUGGED` / `P_TRACED` 与 `MAP_JIT` RWX 探测只能反映「当前进程是否具备可执行内存能力」，无法区分 TrollStore 自动 JIT 与 AltJIT 调试器 JIT；`JitProbeReport.conclusion` 会如实说明，不臆测侧载渠道。
2. **`makeLibrary(source:)` 的设备兼容性**：内联 Metal shader 在 iOS 15 真机/模拟器通常可用；若个别环境编译失败，按 `.pipelineFailed` 保守降级并日志说明，不静默成功。
3. **V1–V5 真机结论未知**：本沙箱为 Linux，无 Xcode/真机；云端 `macos-latest` 只能验证「编译通过」，不能验证「纯色帧可见」「JIT 真可用」等运行时行为。
4. **自检页的图形位与 `LaunchService.isLauncherOnly()`**：M2 开启真实能力位后 `isLauncherOnly()` 在具备 Metal/JIT 的设备上会变为 `false`（语义为「部分能力可用」），但 `LaunchService.launch()` 仍返回 `.runtimeNotIntegrated`、`RuntimeBridge.start()` 仍失败；本轮不改 `LaunchService`，且以 `isGameRuntimeReady() == false` 兜底，避免任何 UI 误显「可玩」。

---

## Part B：任务分解

### 6. Required Packages

**本轮无新增第三方包**（全部使用 Apple 官方 SDK，不引入任何第三方二进制，符合洁净室原创与云端编译约束）：

```
- Metal (系统框架): MTLDevice / CAMetalLayer 承载 / MTLCommandQueue / MTLRenderPipelineState
- QuartzCore (系统框架): CAMetalLayer、CADisplayLink
- Combine (系统框架): ObservableObject / @Published / PassthroughSubject / AnyCancellable
- Darwin (系统模块): sysctl / sysctlbyname / getpid / mmap / mprotect / munmap / getpagesize / kinfo_proc
- SwiftUI / UIKit (系统框架): 自检视图与 UIViewRepresentable 桥接
```

> 沿用既有 `project.yml`（`SWIFT_VERSION: 5.9`、`IPHONEOS_DEPLOYMENT_TARGET: 15.0`）、`.github/workflows/build-ios.yml`（`xcodegen generate` + `xcodebuild archive` + `ldid`），无需改配置。

---

### 7. Task List（按实现顺序，含依赖关系）

#### T01 · 能力模型、JIT 真实探测与桥接契约
- **Priority**: P0
- **Dependencies**: 无（本里程碑的「项目基础设施」任务：建立跨文件共享类型、错误模型与探测契约；本轮无新增配置文件与依赖声明）
- **Source Files**:
  - `Runtime/RuntimeCapability.swift`
  - `Runtime/JitManager.swift`
  - `Runtime/RuntimeBridge.swift`
- **实现要点**：
  1. `RuntimeCapability` 保留 4 位 + `.launcherOnly` + `isLauncherOnly()` + `summary()`；新增 `jvmIntegrated: Bool = false`（M2 恒 false）、`isGameRuntimeReady()`、`jitDetail/graphicsDetail/inputDetail/probedAt`。
  2. `JitManager.probeDetailed()` 实现 `sysctlInt`/`sysctlString`（`kern.hv_vmm_present`、`kern.osrelease`、`hw.machine`）、`readProcessFlags()`（`kinfo_proc.kp_proc.p_flag` 判断 `CS_DEBUGGED=0x10000000`、`P_TRACED=0x00000800`），以及 `probeExecutableMemory()`：`mmap(MAP_PRIVATE|MAP_ANON|0x0800, PROT_READ|PROT_WRITE|PROT_EXEC)` 失败则退化为 `mmap(RW)` + `mprotect(RWX)`，**绝不写/执行映射页，立即 `munmap`**；判定：RWX 成功 → `.available`；仅调试标志 → `.needsExternalHelper`；其余/任何失败 → 保守 `.requiresSideload`。`probe()` 委托 `probeDetailed().capability`。
  3. `RuntimeUnavailability` 新增 `.jvmNotIntegrated`；`RuntimeBridge.capability()` 聚合 `MetalSurface.probeGraphicsCapability()`、`JitManager.shared.probeDetailed()`、`InputBridge.shared.snapshot()`（T02/T03 提供，T01 可先写调用桩并同步完成）；`start()` 保持 `.failure(FclError.make("RUNTIME_NOT_INTEGRATED", ...))`，原因附 `snapshot.summary()`；`status()` 恒 `.notIntegrated`。
- **验收**：`macos-latest` 编译通过；`capability()` 证据真实；`start()` 永不返回 `.success`。

#### T02 · Metal 真实成帧与 SwiftUI 承载桥接
- **Priority**: P0
- **Dependencies**: T01（遵循能力证据字段与日志约定）
- **Source Files**:
  - `Runtime/MetalSurface.swift`
  - `Runtime/GameSurfaceHostingView.swift`
  - `Runtime/README.md`
- **实现要点**：
  1. `MetalSurface` 定义内联 Metal shader（全屏三角形 + 固定色），`setupMetal()` 创建 `MTLDevice`（`MTLCreateSystemDefaultDevice()`）、设置 `metalLayer.device`/`pixelFormat = .bgra8Unorm`、`commandQueue`、`pipelineState`；`start()` 建 `CADisplayLink(target:selector:)` 加入 `RunLoop.main` for `.common`，`preferredFramesPerSecond = 60`；`renderFrame()` 用 `MTLRenderPassDescriptor` 清屏为固定色（如 `MTLClearColor(red: 0.12, green: 0.35, blue: 0.68, alpha: 1)`）+ `drawPrimitives` + `present` + `commit`，帧计数并 `Logging.structured` 记录（首帧必记、后续节流）。
  2. `layoutSubviews()` 更新 `metalLayer.drawableSize`（`bounds.size * contentsScale`，宽高 > 0 才提交）；前后台通知暂停/恢复 `displayLink`；`didReceiveMemoryWarningNotification` 暂停并标记 `.paused`；`deinit` 移除全部 observer 并 `invalidate()`。
  3. `static probeGraphicsCapability()` 在无 UIView 场景下创建 `MTLDevice` + 编译 shader + 建 pipeline（用 `.bgra8Unorm`），返回 `MetalGraphicsProbe`。
  4. `GameSurfaceHostingView` 增 `telemetry: MetalSurfaceTelemetry?`，`makeUIView` 设 `rendererName`/`telemetry` 并 `start()`，`updateUIView` 同步 `attachRenderer(named:)`，`dismantleUIView` 调用 `stop()`。
  5. `Runtime/README.md` 同步 M2 已实现项与诚实边界。
- **验收**：`macos-latest` 编译通过；`MTLDevice` 不可用 / pipeline 失败均走降级且无崩溃；离屏与内存警告不泄漏。

#### T03 · 输入事件分发管线与运行时自检入口
- **Priority**: P0
- **Dependencies**: T01、T02（依赖 `MetalSurfaceTelemetry` / `MetalSurfaceSnapshot` / `RuntimeCapability` / `JitProbeReport`）
- **Source Files**:
  - `Runtime/InputBridge.swift`
  - `Features/Settings/RuntimeSelfCheckView.swift`
  - `Features/Settings/SettingsView.swift`
  - `Features/Launch/LaunchView.swift`
- **实现要点**：
  1. `InputBridge` 用 `PassthroughSubject<InputEvent, Never>` 作为单一分发源；`addListener` 返回 `ListenerID`（内部以 `[UInt64: AnyCancellable]` 持有），`removeListener`/`removeAllListeners` 注销；`eventPublisher` 暴露 `AnyPublisher`；`send()` 主线程串行化、累计 `dispatchedCount`、`lastEvent`，`Logging.note("输入事件分发（未注入游戏）…")`；`snapshot()` 返回 `InputBridgeSnapshot`；继续保留 `glfwCode(for:)`。
  2. `RuntimeSelfCheckView`（`@StateObject private var telemetry = MetalSurfaceTelemetry()`）：顶部诚实横幅「游戏运行时未集成 · start() 仍失败 · 不代表游戏可玩」；Metal 卡片以内嵌 `GameSurfaceHostingView(telemetry: telemetry)` 展示实时纯色帧 + `state`/`deviceName`/`frameCount`/`lastFrameAt`；JIT 卡片展示 `JitCapability`、`conclusion`、sysctl/processFlags/executableMemory 明细 + `guidance(for:)`；能力卡片展示 `RuntimeCapability.summary()` 与三位证据；输入卡片提供「发送测试事件」按钮（注册临时监听 → `send(.keyDown("space"))`/`.keyUp` → 注销 → 显示分发计数，明确「未注入游戏」）；统一「重新探测」按钮调用 `RuntimeBridge().capability()` 与 `JitManager.shared.probeDetailed()`。
  3. `SettingsView.swift`「工具」分组、`LaunchView.swift` 的 `navigationLinks` 各加 1 行 `NavigationLink("运行时自检") { RuntimeSelfCheckView() }`。
- **验收**：`macos-latest` 编译通过；自检页可同时看到帧计数增长、JIT 真实结论、能力快照与输入分发计数；所有文案不宣称游戏可玩。

---

### 8. Shared Knowledge（跨文件约定）

| 约定 | 内容 |
|---|---|
| 分层依赖 | `Features → Core → Runtime`；`Runtime/Vendor/**` 本轮不动；上层只认 `RuntimeBridging` 协议（自检视图只读 Runtime 公开类型） |
| 命名 | 类型/方法沿用现有 CamelCase；新增探测报告统一 `*Probe` / `*Snapshot` / `*Telemetry` 后缀；日志事件用中文短语 + 结构化字段 |
| 日志 | 统一走 `Logging.note` / `Logging.structured` / `Logging.error`（`channel: .launcher`）；帧提交用 `Logging.structured` 且首帧必记、后续按 30 帧节流，避免刷盘；凭据相关不落盘（`Redaction.sanitize` 已内置） |
| 错误处理 | 统一 `FclError.make(code, reason, suggestion:)`；`start()` 保持错误码 `RUNTIME_NOT_INTEGRATED`，原因须含真实能力摘要，禁止静默成功 |
| 禁止静默成功 | ① `RuntimeBridge.start()` 恒 `.failure`；② `status()` 恒 `.notIntegrated`；③ `RuntimeCapability.isGameRuntimeReady()` 因 `jvmIntegrated=false` 恒 `false`；④ Metal/JIT 探测失败一律保守降级并记 error 日志，绝不伪造「可用」 |
| 不引入二进制 | 不添加 `.a` / `.framework` / `.dylib` / `.metal` 产物；`Runtime/Vendor/**` 保持 README/VERSION/NOTICE 骨架 |
| Swift 5.9 / iOS 15 白名单 | `MTLCreateSystemDefaultDevice()`、`CAMetalLayer`、`MTLDevice.makeLibrary(source:options:)`、`CADisplayLink(target:selector:)` + `preferredFramesPerSecond`（iOS 10+）、`Combine`（iOS 13+）、`@StateObject`（iOS 14+）、`@MainActor`（如需要） |
| Swift 5.9 / iOS 15 黑名单 | ❌ `@Observable`（iOS 17+）、❌ `SwiftData`、❌ Swift 6 严格并发 / `Sendable` 强制检查、❌ iOS 16+ 的 `CADisplayLink` 新构造器/新属性、❌ `Task.detached` 跨隔离会话、❌ 私有 API（如 `SecTaskCopyValueForEntitlement`） |
| 主线程契约 | UIKit、`CADisplayLink`、`MetalSurfaceTelemetry`（`@Published`）、`InputBridge`（`PassthroughSubject`）均在主线程更新；`send`/`addListener`/`removeListener` 内部做 `Thread.isMainThread` 兜底 |
| 安全探测 | JIT 探测的 `mmap`/`mprotect` 页只申请与释放，**绝不写入或执行**；`sysctl` 返回异常即保守降级；不调用 `ptrace`、不提权、不加载动态库 |
| 合规与署名 | GPL-3.0；保留 FCL-Team 署名与「社区非官方版」声明；洁净室原创，不读取/拷贝 FCL Android 或任何上游启动器源码 |

---

### 9. Task Dependency Graph

```mermaid
graph LR
    T01["T01 能力模型 / JIT 真实探测 / 桥接契约<br/>RuntimeCapability · JitManager · RuntimeBridge"]
    T02["T02 Metal 真实成帧 / SwiftUI 桥接<br/>MetalSurface · GameSurfaceHostingView · README"]
    T03["T03 输入分发管线 / 自检入口<br/>InputBridge · RuntimeSelfCheckView · SettingsView · LaunchView"]

    T01 --> T02
    T01 --> T03
    T02 --> T03

    style T01 fill:#e6f0ff,stroke:#3366aa
    style T02 fill:#e6ffe6,stroke:#339933
    style T03 fill:#fff4e6,stroke:#cc8800
```

---

## 待明确事项与诚实边界（V1–V5 真机验证清单）

> 本沙箱（Linux）**无 Xcode、无真机**。云端 `macos-latest` 仅能验证「124+ 文件在 iOS 15 deployment target 下编译通过、可产出 IPA」，**不能验证下列运行时行为**。V1–V5 必须在 Mac + 真机 + 侧载环境逐项确认，确认前均为设计假设。

| # | 验证点 | 验证步骤 | 成功判据 | 关联里程碑 |
|---|---|---|---|---|
| V1 | **JIT 获取（TrollStore 档）** | iOS 14–17.0 设备用 TrollStore 安装 IPA → 打开自检页 | `JitManager.probeDetailed()` 的 `executableMemory == .rwxMappable`，`capability == .available`，日志有 `sysctl` 与进程标志明细 | M3/M4 |
| V2 | **JIT 获取（17.0.1+ 档）** | iOS 17.4+ 设备用 SideStore + StikDebug / AltJIT 开 JIT → 打开自检页 | `probe()` 返回 `.available`，`csDebugged` 或 `pTraced` 为真；强制退出后 JIT 失效时探针如实回落 | M3/M4 |
| V3 | **Metal 渲染（M2 核心）** | 真机运行 M2 构建 → 打开「运行时自检」观察内嵌 Surface | 画面显示固定色帧（非黑屏）、`state == .rendering`、`frameCount` 持续增长、日志有帧提交记录、`deviceName` 非空 | **M2** |
| V4 | **动态库加载策略** | 确认未引入任何第三方二进制；`Runtime/Vendor/**` 仍为文档骨架 | 归档产物不含 `.a`/`.dylib`；静态链接符号全部解析 | M1/M3 |
| V5 | **JVM 启动（Zero）** | 后续 M3 集成静态 `libjvm.a` + HelloWorld class | 日志输出 "Hello"；无 SIGBUS/SIGSEGV、无 W^X 违规 | M3 |

### 诚实边界声明

1. **本轮不宣称游戏可玩**：M2 只验证「Metal 纯色帧 + JIT 真实探测 + 输入事件分发」三项底层能力；`RuntimeBridge.start()` 仍返回 `.failure`、`status()` 仍为 `.notIntegrated`，`RuntimeCapability.isGameRuntimeReady()` 恒为 `false`。
2. **不引入未验证二进制**：全部为原创 Swift 代码 + Apple 系统框架；`Runtime/Vendor/**` 保持纯文档骨架。
3. **能力位 ≠ 可运行**：`graphics/jit/input` 位置位仅表示「探测到对应底层能力」，绝不代表 JVM 已集成、`InputBridge` 已注入游戏或 Minecraft 可加载。
4. **后续门槛仍在**：M3（Java 字节码执行）、M4（方块渲染与输入注入）、M5（`.minecraft` 加载）合计 8–16+ 人月，强依赖侧载 JIT，均无法在本沙箱完成。
5. **合规**：保持洁净室原创、GPL-3.0、FCL-Team 署名、社区非官方版声明；全程未读取或拷贝 FCL Android 源码。

> **给主理人的一句话回报**：本设计把 M2 的纯原创代码实现落到 9 个文件（修改 6 个 Runtime 文件 + 新增 1 个自检视图 + 2 个入口 1 行接入），在 iOS 15 / Swift 5.9 下可云端编译验证；真机可看到真实 Metal 纯色帧、真实 JIT 探测结论与真实输入事件分发，但 `start()` 仍如实失败、绝不宣称游戏可玩，V1–V5 须由 Mac + 真机 + 侧载环境完成验收。
