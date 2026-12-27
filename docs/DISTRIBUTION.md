# 分发、侧载与更新提示（DISTRIBUTION）

本工程为社区非官方版，无法通过 App Store 上架（JIT、模拟器执行、GPL 分发三重限制）。
唯一分发方式是**侧载 IPA**，本文档说明各系统档位的安装、JIT 开启与更新提示流程。

## 一、拿到 IPA

1. 在 GitHub Actions 的 `Build FCL-CE iOS IPA` 工作流下载 `FCL-CE-IPA` artifact。
2. 解压得到 `FCL-CE.ipa`；该 IPA 已由 `ldid` 注入 `get-task-allow` 并对 `Runtime/**` 内的 Mach-O 逐个 `ldid -S`，完成 ad-hoc 签名。
3. 构建细节见 `docs/BUILD_IPA.md`。
4. **v0.3.4 R1 起**，IPA 内已内置运行时资产（4 套 JRE + 3 套 LWJGL + 5 类渲染库 + 许可文本 + `runtime-manifest.json`）：**解压后约 +500MB 量级**，首次安装与覆盖安装耗时、设备占用都会明显上升；`FCL-CE.entitlements` 另声明了 `extended-virtual-addressing` 与 `increased-memory-limit`（JVM 内存/地址空间前置，仅在侧载环境可能被接受，未经真机验证）。**v0.3.5 R2.1 起**内置 JRE 还随包附带 `JliSelfCheck/fclce/Bootstrap.class` 并接入 JNI/JLI 自检链路（同样未真机验证）；**v0.3.6 R2.2 起**再附带第一方 JNI 桥 `Runtime/bridge/libfclcebridge.dylib` 与图形桥自检类 `JliSelfCheck/fclce/bridge/*.class`（只做 7 库 dlopen/符号探测、MetalANGLE EGL 初始化探测与 JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用），**不创建表面/GL 上下文、不注入游戏、未真机验证**）。产物名不变：artifact `FCL-CE-IPA`，包内 `FCL-CE.ipa`。

## 二、按系统档位安装

| 系统版本 | 安装方式 | JIT | 备注 |
|---|---|---|---|
| iOS 14.0β2 – 16.6.1、16.7 RC（20H18）、17.0 | TrollStore 永久签 | 自动 JIT（URL scheme `apple-magnifier://enable-jit`，TrollStore 2.0.12+） | 体验最佳，推荐 |
| iOS 16.7.x（不含 RC）、17.0.1+（含 18 / 26 系列） | AltStore / SideStore 每 7 天重签 | 外接电脑 JIT（AltJIT / SideJITServer + pymobiledevice3） | 需外接电脑与开发者模式 |

> **TrollStore 永不支持** 16.7.x（不含 RC）与 17.0.1+：CoreTrust 漏洞在 17.0.1 已修复。
> 17.0.1+ 的 JIT：17.0–17.3 走 legacy RSD 隧道，17.4+ 走 lockdown 隧道；需在「设置 → 隐私与安全性 → 开发者模式」开启开发者模式。

## 三、JIT 引导流程（框架现状）

- `JitManager.probe()` 当前**固定返回 `.requiresSideload`**，仅给出引导文案；真实探测为 `TODO(runtime spike)`。
- `JitManager.openSystemJITGuide()` 会通过 URL scheme 发起跳转（仅调用系统，不注入 JIT）。
- 未开启 JIT 时，游戏运行时会黑屏或极低帧率；本阶段游戏运行时**仍未接通**（v0.3.4 R1 把 JRE / LWJGL / 渲染库内置进 IPA；v0.3.5 R2.1 起内置 JRE 已进入 JNI/JLI 自检链路，但未真机验证；v0.3.6 R2.2 起图形桥接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用），同样未真机验证，且**未创建表面/GL 上下文、未注入游戏**；游戏启动、图形表面与转译渲染、输入注入仍未接通；LWJGL 自带 `libglfw` 为 macOS 构建、iOS 不可加载），仅启动器模式不受影响，**本版不能进游戏**。

## 四、更新提示（不提供应用内自更新）

- `UpdateCheckService` 只做**版本更新提示**，不在应用内下载或替换自身。
- 收到更新提示后，请回到本流程：重新下载最新 IPA → 用 TrollStore / SideStore 重装覆盖。
- TrollStore 覆盖安装会保留 Application Support/FCL-CE 下的数据；SideStore 重签覆盖同理，但建议更新前备份数据目录。

## 五、卸载与数据

- 卸载 App 会清除沙盒数据；重要实例、存档请先通过内置「诊断与反馈」导出或手动备份。
- `Runtime/Vendor/**` 仍不含任何二进制（仅规范骨架）；但 **v0.3.4 R1 起 IPA 的 `Runtime/` 目录内含约 500MB 量级的运行时资产**，卸载 App 时随应用包一并删除，无需额外清理；仓库本身仍不存二进制（由 CI 在构建时按固定 SHA-256 下载注入）。

## 六、合规

GPL-3.0；社区非官方版，与 FCL-Team 官方无关。原项目署名 FCL-Team。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5

> v0.3.4 R1 起 IPA 内已内置第三方运行时资产（4 套 OpenJDK 派生 JRE + 3 套 LWJGL + 5 类渲染库）。用户 2026-12-26 明确选择「JRE 与渲染器全部内置」，覆盖了既有 Gate 1.5「JRE 不进 IPA」；但 OpenJDK 8 HotSpot 的 GPL-2.0-only 与本项目 GPL-3.0 的兼容风险、GPLv2 §3 源码/≥3 年书面要约义务**都未消除**。**仅侧载分发（TrollStore / AltStore），不进 App Store**；对外发布或商用前须取得专业开源律师书面意见。详见 `docs/RUNTIME_ASSETS.md`、`docs/THIRD_PARTY_NOTICES.md`、`docs/legal-openjdk-review.md` 第六节。
