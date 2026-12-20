# Runtime 层说明（Batch E 框架已就位，运行时仍为 spike）

本目录是**运行时封装层**，由 Swift 侧独立设计，向上（`Features` / `Core`）暴露稳定协议，向下隔离 `Runtime/Vendor/**` 的第三方基础设施。

## 当前状态（Batch E）

以下文件均为**协议 / 框架 / 占位骨架**，可编译但不启动任何游戏进程：

| 文件 | 职责 | 当前行为 |
|---|---|---|
| `RuntimeBridge.swift` | 运行时启停协议 `RuntimeBridging` + 错误模型 `RuntimeUnavailability` | 状态恒为 `.notIntegrated`，`start` 返回降级失败，`capability()` 返回 `.launcherOnly` |
| `RuntimeCapability.swift` | 运行时能力快照（jit / graphics / input / relay 四位） | `isLauncherOnly()` 在四位全关时为 true，供启动降级判定 |
| `JitManager.swift` | JIT 探测与引导 | `probe()` 固定返回 `.requiresSideload`；`openSystemJITGuide()` 仅做 URL scheme 跳转 |
| `MetalSurface.swift` | Metal 画面承载（`CAMetalLayer`，QuartzCore） | 配置承载层属性，不创建 MTLDevice / 不提交帧 |
| `GameSurfaceHostingView.swift` | `UIViewRepresentable` 桥接 MetalSurface | 仅管理承载视图生命周期 |
| `InputBridge.swift` | 触摸 / 键盘 / 手柄 / 陀螺仪 → 事件 | 仅日志占位，不向进程注入 |
| `KeycodeMap.swift` | 自研键码映射表（逻辑键符 ↔ GLFW 公开键码） | 纯数据映射，不注入 |
| `RendererPolicy.swift` | 渲染后端选择策略 | 按能力位给推荐，不创建渲染资源 |

`Runtime/Vendor/**` 已建立 JRE / GL4ES / MoltenVK / SDL / OpenALSoft 五类组件的规范骨架（README / VERSION / NOTICE），**不含任何二进制**。

## 真机 spike 待办（TODO(runtime spike)）

1. 选型并集成 arm64 / arm64e 开源 JRE（放入 `Runtime/Vendor/JRE`），展开 classpath 与确定主类。
2. 验证 JIT 探测与引导：TrollStore 档自动 JIT；iOS 17.0.1+ 走 AltJIT / pymobiledevice3 外接电脑。
3. 在 `MetalSurface` 上创建 MTLDevice / 渲染管线，完成 GL4ES / MoltenVK → Metal 帧提交。
4. 用 `KeycodeMap` 把 `InputEvent` 转换为运行时键码并注入。
5. 依据 `RendererPolicy` 与设备分档确定默认渲染后端。
6. 令牌交换 / 刷新（微软、外置）联调后接入，替换当前降级占位。
7. 最小闭环验收：真机（TrollStore）跑通「空白 Java 窗口 → Metal 呈现 → 触摸有响应」。

> 未通过真机 spike 前，不宣称游戏运行时可用。当前交付仅为「仅启动器模式」；所有未实现处均标注 `TODO(runtime spike)`，禁止静默成功。

