# FCL-CE（iOS 社区非官方版 · 最小骨架）

> **社区开发非官方版，与 FCL-Team 官方无关。** 本项目为独立洁净室实现的启动器骨架，遵循 GPL-3.0，保留 FCL-Team 署名。
>
> 官方地址：<https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5>

## 一、这是什么

FCL-CE 的 iOS 适配工程，当前实现架构方案中 **T01 工程基础设施 + T02 领域模型骨架**，并附带一个能编译出 IPA 的最小可运行壳：

- Swift + SwiftUI，MVVM + 分层（`Features / Core / Runtime / Vendor`）。
- 最低 iOS 15（TrollStore 主力区间），不使用 SwiftData（避免 iOS 17+ 依赖）。
- 持久化用 Codable + JSON 原子写入（先写 `.tmp` 再 rename）。
- 由 XcodeGen 生成工程，云端 GitHub Actions 编译并导出 IPA。

**当前是「仅启动器模式」**：UI 能显示、数据层可用；**不含运行时 JVM / Metal / JIT**（T03 待实现），点击启动只会显示占位提示页。不假装已实现游戏运行。

## 二、原创边界声明

- 启动器层（本工程全部 Swift 代码）为**洁净室原创**：从需求与公开数据格式反推设计，不打开、不拷贝、不翻译 FCL Android 侧源码。
- 类型 / 方法名均独立设计，不与 Android 源码逐字对应。
- 运行时层作为未来隔离的开源基础设施依赖放在 `Runtime/Vendor/**`，附完整许可证声明；本壳尚未引入任何第三方运行时。
- 详见 `FCL-iOS-CONTRIBUTING.md` 与 `docs/THIRD_PARTY_NOTICES.md`。

## 三、目录结构

```
FCL-iOS/
├── project.yml                     # XcodeGen 配置（含 scheme FCL-CE）
├── FCL-CE.entitlements             # get-task-allow（需侧载环境）
├── App/                            # @main 入口、根视图、Info.plist
├── Core/
│   ├── Models/                     # Codable 领域模型（9 个）
│   ├── Stores/                     # JSON 原子写入 CRUD（6 个）
│   ├── Services/                   # 版本/下载/解析/启动/诊断（骨架）
│   └── Utils/                      # Paths / AtomicFile / Logging / Hashing
├── Features/                       # 六个功能页 SwiftUI 视图 + 运行时占位页
├── Runtime/                        # 运行时桥接占位（T03 实现）
│   └── Vendor/                     # 第三方依赖隔离目录（当前为空）
├── Resources/Assets.xcassets/      # 资源占位
├── docs/                           # BUILD_IPA.md / THIRD_PARTY_NOTICES.md
└── .github/workflows/build-ios.yml # 云端编译导出 IPA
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
