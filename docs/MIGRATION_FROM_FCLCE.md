# 从 FCL-CE 迁移：参考而非复制（原创边界）

本文档固化本工程的**洁净室原创边界**，说明哪些可以「参考」、哪些严禁「复制」，
以及从既有 FCL-CE（Android）生态迁移功能时应采用的正确姿势。

## 一、双轨原创原则

| 层 | 定位 | 原创要求 |
|---|---|---|
| 启动器层（Features / Core） | 本工程主体 | **100% 洁净室重写**：Swift 原生，独立设计类型与方法名 |
| 运行时层（Runtime） | 封装层 + 开源依赖 | 协议 / 事件模型 / 键码表 / 选择策略**自行设计**；底层 JRE / 图形栈作为隔离依赖 |
| Vendor 层（Runtime/Vendor） | 第三方基础设施 | 以开源依赖引入，附完整许可证声明，不进入业务代码库 |

## 二、允许「参考」的范围

1. 架构设计文档（`FCL/docs/ios-adaptation-plan-v0.2.6.md`）中**已写明**的字段语义与公开数据格式：
   - 版本清单、library artifacts、asset index 等公开 JSON 结构；
   - ModInfo / 账户协议等公开字段含义；
   - GLFW / Minecraft 公开键码规范（作为标准数据，非源码）。
2. 各平台、各服务的**公开协议与端点**（如 Yggdrasil 认证协议、微软 OAuth 流程）。

## 三、严禁「复制」的行为

1. 打开、阅读、复制、翻译、逐行改写 Android 侧 `/workspace/FCL/FCL/src/main/java/**` 的任何源码。
2. 在 `Features/**`、`Core/**` 中使用与 Android 侧逐字对应的类名、方法名、布局 ID、Adapter / ViewHolder 名称。
3. 把任何启动器业务源码改变量名后搬入本工程。
4. 在未取得授权与许可证登记前，把第三方运行时二进制合入 `Runtime/Vendor/**`。

## 四、正确的迁移工作流

```
读需求 / 读架构文档字段语义 → 关闭参考文件 → 独立设计 Swift 类型与接口 → 编写代码 → 自查无逐字对应符号
```

- 功能对齐以 PRD（`docs/ios-feature-parity-prd.md`）的**行为描述**为准，而非以源码为准。
- 遇到「这个功能在 Android 是怎么写的」的疑问时，答案是：**不看、不问、自己设计**。
- 迁移完成后自查：是否出现与 Android 侧逐字对应的符号？若有，重新命名并重新设计。

## 五、运行时层的特殊口径

- 对外统一表述为「自研启动器 + 开源运行时（选型后）」，**不使用**「移植了某启动器」的说法。
- 运行时组件以依赖形式引入并透明披露（见 `docs/THIRD_PARTY_NOTICES.md`），不复制任何启动器业务代码。
- 本阶段 `Runtime/**` 仅为协议 / 框架 / 占位；JVM、Metal 渲染、JIT 注入、输入注入均为 `TODO(runtime spike)`，未实现。

## 六、合规

GPL-3.0；社区非官方版，与 FCL-Team 官方无关。原项目署名 FCL-Team。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5
