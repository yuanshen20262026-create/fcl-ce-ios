# Runtime 层说明（M2：真实 Metal 成帧 + 真实 JIT 探测 + 真实输入事件管线）

本目录是**运行时封装层**，由 Swift 侧独立设计，向上（`Features` / `Core`）暴露稳定协议，向下隔离 `Runtime/Vendor/**` 的第三方基础设施。

## 当前状态（M2 已实现）

以下文件均为**纯原创 Swift 代码 + Apple 系统公开 API**，编译通过，但**不启动任何游戏进程、不宣称游戏可玩**：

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

`Runtime/Vendor/**` 已建立 JRE / GL4ES / MoltenVK / SDL / OpenALSoft 五类组件的规范骨架（README / VERSION / NOTICE），**不含任何二进制**。

自检入口：「设置 → 工具 → 运行时自检」与「启动 → 运行时自检」（`Features/Settings/RuntimeSelfCheckView.swift`），可直观看到纯色帧与帧计数、JIT 探测明细、能力快照与输入分发计数。

## 后续里程碑待办（M3+）

1. 选型并集成 arm64 / arm64e 开源 JRE（放入 `Runtime/Vendor/JRE`），展开 classpath 与确定主类。
2. 在真机 TrollStore / AltJIT 环境验证 JIT 获取（V1 / V2），确认 `JitManager.probeDetailed()` 结论。
3. 真机验证 `MetalSurface` 纯色帧可见、帧计数增长（V3）；之后接入 GL4ES / MoltenVK → Metal 帧提交。
4. 用 `KeycodeMap` 把 `InputEvent` 转换为运行时键码并注入 native 输入接口（M4）。
5. 依据 `RendererPolicy` 与设备分档确定默认渲染后端。
6. 令牌交换 / 刷新（微软、外置）联调后接入，替换当前降级占位。
7. 最小闭环验收：真机（TrollStore）跑通「空白 Java 窗口 → Metal 呈现 → 触摸有响应」。

> 未通过真机 V1–V5 验证前，不宣称游戏运行时可用。当前交付仅为「M2 底层能力真实实现」：`RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 恒 `false`；能力位 ≠ 可运行，禁止静默成功。GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创。
