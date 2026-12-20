# 分发、侧载与更新提示（DISTRIBUTION）

本工程为社区非官方版，无法通过 App Store 上架（JIT、模拟器执行、GPL 分发三重限制）。
唯一分发方式是**侧载 IPA**，本文档说明各系统档位的安装、JIT 开启与更新提示流程。

## 一、拿到 IPA

1. 在 GitHub Actions 的 `Build FCL-CE iOS IPA` 工作流下载 `FCL-CE-IPA` artifact。
2. 解压得到 `FCL-CE.ipa`；该 IPA 已由 `ldid` 注入 `get-task-allow` 并完成 ad-hoc 签名。
3. 构建细节见 `docs/BUILD_IPA.md`。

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
- 未开启 JIT 时，游戏运行时会黑屏或极低帧率；本阶段游戏运行时未集成，仅启动器模式不受影响。

## 四、更新提示（不提供应用内自更新）

- `UpdateCheckService` 只做**版本更新提示**，不在应用内下载或替换自身。
- 收到更新提示后，请回到本流程：重新下载最新 IPA → 用 TrollStore / SideStore 重装覆盖。
- TrollStore 覆盖安装会保留 Application Support/FCL-CE 下的数据；SideStore 重签覆盖同理，但建议更新前备份数据目录。

## 五、卸载与数据

- 卸载 App 会清除沙盒数据；重要实例、存档请先通过内置「诊断与反馈」导出或手动备份。
- `Runtime/Vendor/**` 当前不含任何二进制，卸载无需额外清理运行时组件。

## 六、合规

GPL-3.0；社区非官方版，与 FCL-Team 官方无关。原项目署名 FCL-Team。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5
