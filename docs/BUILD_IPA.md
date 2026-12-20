# 云端编译并安装 IPA（FCL-CE iOS 骨架）

本工程不含 Xcode 工程文件，由 **XcodeGen** 依据 `project.yml` 在云端生成，因此可直接在 Linux 上维护源码，编译交给 GitHub 的免费 macOS runner。

## 一、把工程推到自己的 GitHub 仓库

1. 在 GitHub 新建一个仓库（例如 `fcl-ce-ios`）。
2. 将本目录 `FCL-iOS/` 的内容推到仓库根目录（**根目录需能看到 `project.yml`**）：

```bash
cd /path/to/FCL-iOS
git init
git add .
git commit -m "feat: FCL-CE iOS 启动器骨架（T01/T02）"
git remote add origin https://github.com/<你的用户名>/fcl-ce-ios.git
git branch -M main
git push -u origin main
```

> 仓库需为公开或私有均可；Actions 对私有仓库也提供每月免费额度，个人用量足够。

## 二、在 Actions 页触发构建

两种触发方式任选其一：

- **手动触发**：打开仓库 → `Actions` 标签 → 左侧选择 `Build FCL-CE iOS IPA` → 点击 `Run workflow` → 选择分支 → 再次点击 `Run workflow`。
- **打标签触发**：

```bash
git tag ios-0.2.6
git push origin ios-0.2.6
```

流水线步骤：`checkout` → `brew install xcodegen` → `xcodegen generate --spec project.yml` → `xcodebuild archive`（彻底禁签名）→ `brew install ldid` + 手动打包 `Payload/` + `ldid` 注入 entitlement + `zip` 成 IPA → 上传 IPA。

> **构建原理**：不走 `xcodebuild -exportArchive`（该流程会去找真实 Team ID 的 Distribution 证书与描述文件，无 Apple 账号时必然失败）。改为 archive 阶段 `CODE_SIGNING_ALLOWED=NO` 产出未签名 `.app`，手动装入标准 IPA 结构 `Payload/`，再用 `ldid -SFCL-CE.entitlements`（`-S` 与路径间不能有空格）为二进制注入 `get-task-allow` 并做 ad-hoc 签名。全程无需 Apple 账号、证书或描述文件。

## 三、下载 IPA

构建完成后，进入该次 run 页面，在页面底部 `Artifacts` 区域下载 `FCL-CE-IPA`（是一个 zip），解压得到 `FCL-CE.ipa`。

> 该 IPA 已由 `ldid` 注入 JIT entitlement 并完成 ad-hoc 签名，可直接用 TrollStore 安装。

## 四、用 TrollStore 安装

1. 先在你的设备上安装 TrollStore（请用与系统版本匹配的官方安装方式）。
2. 把 IPA 通过 AirDrop / 文件 App / 本地服务器传到设备。
3. 在「文件」App 中长按 IPA → 分享 → 选择「用 TrollStore 打开」→ 点击安装。
4. 安装后在桌面打开 FCL-CE，应能看到启动/版本/下载/管理/账户/联机/工具/设置 8 个 Tab 与「仅启动器模式」提示。

### 支持系统与替代方案

| 系统版本 | 方案 |
|---|---|
| iOS 14.0β2 – 16.6.1、16.7 RC（20H18）、17.0 | TrollStore 永久签，自动 JIT，体验最佳 |
| iOS 16.7.x（不含 RC）、17.0.1+（含 18/26 系列） | **TrollStore 永不支持**；需用 AltStore / SideStore 每 7 天重签，并配合外接电脑开启 JIT（AltJIT / SideJITServer + pymobiledevice3） |

> iOS 17.0.1+ 的 JIT 需外接电脑：17.0–17.3 走 legacy RSD 隧道，17.4+ 走 lockdown 隧道，且需在「设置 → 隐私与安全性 → 开发者模式」开启开发者模式。

## 五、已知限制（诚实声明）

- 本交付为**功能完整的启动器 + 运行时框架**：UI、数据层、版本/下载、管理域、账户/联机/设置/工具均已实现（Batch A–D）。
- **游戏运行时未集成**：Batch E 已补齐 `Runtime/**` 的协议 / 框架 / 占位（RuntimeBridging、RuntimeCapability、JitManager、MetalSurface、InputBridge、KeycodeMap、RendererPolicy、GameSurfaceHostingView），但**没有真实 JVM、没有 Metal 帧渲染、没有 JIT 注入、没有输入注入**。点击启动只会显示「仅启动器模式」提示，不会运行 Minecraft。
- `Runtime/Vendor/**` 为五类开源运行时组件的规范骨架，**不含任何二进制**；选型与集成属后续真机 spike。
- 令牌交换 / 刷新（微软、外置）与 classpath 展开 / 主类确定标注为 `TODO(runtime spike)`，需真机联调。
- 当前沙箱为 Linux，无 macOS/Xcode，**IPA 未在本地编译验证**；所有 iOS 行为以云端构建与真机结果为准。
- 侧载、JIT 引导与更新提示的完整说明见 `docs/DISTRIBUTION.md`。

## 六、合规与署名

GPL-3.0；社区非官方版，与 FCL-Team 官方无关。原项目署名 FCL-Team。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5
