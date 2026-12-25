# Runtime 层说明（M2 + M3 前置：真实 Metal 成帧 + 真实 JIT 探测 + 真实输入事件管线 + JRE 资产清单与 JVM 参数确定性拼装）

本目录是**运行时封装层**，由 Swift 侧独立设计，向上（`Features` / `Core`）暴露稳定协议，向下隔离 `Runtime/Vendor/**` 的第三方基础设施。

## 当前状态（M2 已实现 + M3 前置已实现）

以下文件均为**纯原创 Swift 代码 + Apple 系统公开 API**，编译通过，但**不启动任何游戏进程、不宣称游戏可玩、不随包附带任何 JRE 二进制**：

| 文件 | 职责 | 当前行为 |
|---|---|---|
| `RuntimeBridge.swift` | 运行时启停协议 `RuntimeBridging` + 错误模型 `RuntimeUnavailability` | `status()` 恒 `.notIntegrated`；`start()` 恒返回 `.failure(FclError RUNTIME_NOT_INTEGRATED)` 并附真实能力摘要；`capability()` 聚合三路真实探测（但 `jvmIntegrated=false`，`isGameRuntimeReady()` 恒 false） |
| `RuntimeCapability.swift` | 运行时能力快照（jit / graphics / input / relay 四位 + 证据字段） | 能力位反映真实底层探测；`isGameRuntimeReady()` 因 `jvmIntegrated=false` 恒 false，兜住「禁止静默成功」 |
| `JitManager.swift` | JIT 真实探测与引导 | `probeDetailed()` 用 `sysctl`（`kern.hv_vmm_present` / `kern.osrelease` / `hw.machine` / `kinfo_proc.p_flag` 的 `CS_DEBUGGED`/`P_TRACED`）+ `mmap(MAP_JIT)`/`mprotect` 可执行页探测（只申请与释放，绝不写/执行），失败保守降级；`openSystemJITGuide()` 仅做 URL scheme 跳转 |
| `MetalSurface.swift` | Metal 画面承载 + 真实成帧 + 静态图形探测 + 遥测 | `MTLCreateSystemDefaultDevice()` + `CAMetalLayer` + `MTLCommandQueue` + 内联 shader 编译 render pipeline；`CADisplayLink(target:selector:)` 每帧清屏为固定色并绘制全屏三角形后 `commit()`；处理设备不可用、bounds 变化、前后台暂停/恢复、内存警告；首帧必记日志、后续按 30 帧节流 |
| `GameSurfaceHostingView.swift` | `UIViewRepresentable` 桥接 MetalSurface | `makeUIView` 绑定 `rendererName`/`telemetry` 并 `start()`；`dismantleUIView` 调用 `stop()` |
| `InputBridge.swift` | 触摸 / 键盘 / 手柄 / 陀螺仪 → 事件分发管线 | `PassthroughSubject` + `ListenerID` 闭包监听注册/注销 + Combine `eventPublisher` + 统计快照；**仍不注入游戏** |
| `KeycodeMap.swift` | 自研键码映射表（逻辑键符 ↔ GLFW 公开键码） | 纯数据映射，不注入 |
| `RendererPolicy.swift` | 渲染后端选择策略 | 按能力位给推荐，不创建渲染资源 |
| `JreAssetCatalog.swift` | **M3 前置**：JRE 运行时资产清单 + SHA-256 校验 + 沙盒部署路径规划 | 收录 `jre8-99f3f8b` release 的 `jre8-zero-aarch64-ios`（43,884,960 字节，SHA-256 已收录）与 `jre8-halfjit-aarch64-ios`（44,683,860 字节，SHA-256 未探明故留空）两条真实 arm64 iOS 资产；`verify(data:matches:)` 用 `CryptoKit.SHA256.hash(data:)` 纯函数校验字节数与摘要，未收录摘要恒判失败；`deploymentPlan(for:)` 基于 `Paths.applicationSupportRoot` 规划 `<support>/runtimes/<asset-id>/`；**不下载、不解压、不 dlopen** |

`Runtime/Vendor/**` 已建立 JRE / GL4ES / MoltenVK / SDL / OpenALSoft 五类组件的规范骨架（README / VERSION / NOTICE），**不含任何二进制**。

### M3 前置边界（诚实说明）

- **JRE 资产仅作清单与校验能力**：不随包塞 44MB 级 JRE、不改 `project.yml`、不改 CI workflow；上述 dylib 需在真机侧载环境下载校验后经 `dlopen` 加载，受 iOS 沙盒 W^X 与 JIT 约束。
- **JVM 启动参数仅做确定性拼装**：`Core/Services/LaunchService.swift` 的 `buildCommand` 已升级为真实 JVM 系统属性（`-Xms`/`-Xmx`、`-Duser.home`、`-Duser.dir`、`-Djava.library.path` 与保留的 `-Dfclce.*` 诊断参数），纯函数规则、顺序确定可单测；classpath / 主类 / 认证参数仍标注 `TODO(runtime spike)`，未伪造已就绪。
- **自检页只展示清单与路径规划**：`Features/Settings/RuntimeSelfCheckView.swift` 新增「JRE 运行时资产」卡片，展示版本、字节数、SHA-256 前 16 位、架构、解释器类型与部署目标路径，并明确「资产未随包；需真机侧载环境下载校验后 dlopen；JVM 拉起 / 显示桥 / 图形转译 / 输入注入属 M3–M5，尚未集成」；不提供假的「一键下载并运行」按钮。
- **禁止静默成功不变量不变**：`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 恒 `false`；加入资产清单不会误报可玩。

自检入口：「设置 → 工具 → 运行时自检」与「启动 → 运行时自检」（`Features/Settings/RuntimeSelfCheckView.swift`），可直观看到纯色帧与帧计数、JIT 探测明细、JRE 资产清单、能力快照与输入分发计数。

## 后续里程碑待办（M3+）

1. 在真机侧载环境下载并校验 Zero 解释器 JRE（`jre8-zero-aarch64-ios.tar.xz`），验证 `dlopen` 加载 `lib/server/libjvm.dylib` 与 W^X 约束，展开 classpath 与确定主类。
2. 在真机 TrollStore / AltJIT 环境验证 JIT 获取（V1 / V2），确认 `JitManager.probeDetailed()` 结论；Half-JIT 资产需先补齐可信 SHA-256 再纳入校验。
3. 真机验证 `MetalSurface` 纯色帧可见、帧计数增长（V3）；之后接入 GL4ES / MoltenVK → Metal 帧提交（显示桥）。
4. 用 `KeycodeMap` 把 `InputEvent` 转换为运行时键码并注入 native 输入接口（M4）。
5. 依据 `RendererPolicy` 与设备分档确定默认渲染后端。
6. 令牌交换 / 刷新（微软、外置）联调后接入，替换当前降级占位；与 JVM 启动约定对齐认证参数。
7. 最小闭环验收：真机（TrollStore）跑通「空白 Java 窗口 → Metal 呈现 → 触摸有响应」。

> 未通过真机 V1–V5 验证前，不宣称游戏运行时可用。当前交付仅为「M2 底层能力真实实现 + M3 前置资产清单与参数拼装」：`RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 恒 `false`；能力位 ≠ 可运行，禁止静默成功。GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创。
