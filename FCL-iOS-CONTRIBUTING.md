# FCL-CE iOS 贡献规范：洁净室原创规则

本项目启动器层为**洁净室原创实现**。请严格遵守以下规则，违者代码不予合入。

## 一、原创边界

1. **允许参考**：架构设计文档（`FCL/docs/ios-adaptation-plan-v0.2.6.md`）中已写明的字段语义与公开数据格式（如版本清单、模组元数据、账户协议字段）。
2. **严禁行为**：打开、阅读、复制、翻译、逐行改写 Android 侧 `/workspace/FCL/FCL/src/main/java/**` 的任何源码。
3. **类型 / 方法命名**：`Features/**`、`Core/**` 下不得出现与 Android 源码逐字对应的类名、方法名、布局 ID、Adapter / ViewHolder 名称。
4. **运行时层**：第三方基础设施只能作为依赖放入 `Runtime/Vendor/**`，附 `LICENSE` / `VERSION` / `SOURCE_URL` / `NOTICE`；不得复制任何启动器业务源码。

## 二、正确工作流程

```
读需求 / 读架构文档字段语义 → 关闭参考文件 → 独立设计 Swift 类型与接口 → 编写代码
```

- 禁止「边看边写」：不得在打开 Android 源文件的同时编写 Swift 代码。
- 实现完成后自查：是否出现与 Android 侧逐字对应的符号？若有，重新命名并重新设计。

## 三、代码规范

- **最低系统统一 iOS 15.0**（无 iOS 13 分支入口，`@main App` 可用）；Swift 5.9 可编译。
- 不使用 SwiftData / NavigationStack / @Observable / LabeledContent / 零参 onChange 等 iOS 16+ API；确需高版本能力才用 `if #available(iOS 16, *)` 降级。
- Compression.framework 常量用 `COMPRESSION_ZLIB` 等全局 var；`withUnsafeBytes` 闭包参数必须显式标注类型；async 中调用 continuation 必须 `await`。
- 分层依赖单向：`Features → Core → Runtime → Vendor`；`Runtime` 是唯一可触碰 `Vendor` 的层；`Features` / `Core` 禁止直接 import Vendor。
- Service 统一返回 `Result<T, FclError>`；异步统一用 `async/await` + `AsyncStream`。
- 运行时边界：`Runtime/**` 只做协议 / 框架 / 占位；未实现处标注 `TODO(runtime spike)`，禁止伪装已实现 JVM / Metal 渲染 / JIT 注入。
- 单例惯例：`final class XxxService { static let shared = XxxService(); private init() {} }`。
- 路径统一走 `Paths.swift`；落盘统一走 `AtomicFile`（先 `.tmp` 再 rename）。
- 注释与文档使用简体中文。

## 四、Vendor 目录规范

每个第三方组件独立子目录，必须包含四个文件：

| 文件 | 内容 |
|---|---|
| `LICENSE` | 上游完整许可证原文 |
| `VERSION` | 精确版本号与 commit hash |
| `SOURCE_URL` | 源码地址与构建说明 |
| `NOTICE` | 版权声明与修改点摘要 |

引入新组件时同步更新 `docs/THIRD_PARTY_NOTICES.md`。

## 五、合规

- 许可：GPL-3.0，保留 FCL-Team 署名。
- 声明：社区非官方版，与 FCL-Team 官方无关。
- 官方地址：<https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5>
