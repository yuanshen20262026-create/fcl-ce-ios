# Runtime 层说明（T03 待实现）

本目录是**运行时封装层**，由 Swift 侧独立设计，向上（`Features` / `Core`）暴露稳定协议，向下隔离 `Runtime/Vendor/**` 的第三方基础设施。

## 当前状态（本壳）

以下文件均为**占位骨架**，可编译但不启动任何游戏进程：

| 文件 | 职责 | 当前行为 |
|---|---|---|
| `RuntimeBridge.swift` | 运行时启停协议 `RuntimeBridging` | 状态恒为 `.notIntegrated`，`start` 直接返回失败 |
| `JitManager.swift` | JIT 探测与引导 | `probe()` 固定返回 `.requiresSideload`，仅提供引导文案 |
| `MetalSurface.swift` | Metal 画面承载 | 一块黑色 `UIView`，不创建 Metal 资源 |
| `InputBridge.swift` | 触摸/键盘/手柄 → 事件 | 仅日志占位，不向进程注入 |

## T03 待办

1. 选型并集成 arm64 / arm64e 开源 JRE（放入 `Runtime/Vendor/JRE`）。
2. 验证 JIT 探测与引导：TrollStore 档自动 JIT；iOS 17.0.1+ 走 AltJIT / pymobiledevice3 外接电脑。
3. 接入 `CAMetalLayer` / MetalKit，完成 GL4ES / MoltenVK → Metal 帧提交。
4. 实现触摸 / 键盘 / 手柄事件注入（自研键码映射表 `KeycodeMap.swift`）。
5. 渲染后端选择策略 `RendererPolicy.swift` 与 D1/D2/D3 设备分档默认参数。
6. 最小闭环验收：真机（TrollStore）跑通「空白 Java 窗口 → Metal 呈现 → 触摸有响应」。

> 未通过 T03 真机 spike 前，不宣称游戏运行时可用。当前交付仅为「仅启动器模式」。
