# 第三方声明（THIRD_PARTY_NOTICES）

## 当前版本

**本工程未引入任何第三方运行时依赖，也未打包任何第三方二进制。**

- 未集成任何 JRE / JVM 组件，IPA 内 0 个 `.dylib` / `.a` / `.framework` / `.metal` 产物。
- 未集成 GL4ES / MetalANGLE / MoltenVK / LWJGL / SDL / OpenAL-Soft / freetype 等图形、音频或字体库。
- 不 `dlopen` 真实 GL4ES / MetalANGLE / MoltenVK / LWJGL / libjvm；M4/M5 仅交付纯原创代码链路与数据结构。
- `Runtime/Vendor/**` 目前只有五类组件的规范骨架（`README.md` / `VERSION` / `NOTICE`），无实际二进制或源码。
- 使用的 Foundation / SwiftUI / Combine / UIKit / QuartzCore / CryptoKit / Metal / Network / SceneKit / Compression / AuthenticationServices / os.log 均为 Apple 系统框架，随 SDK 提供，不属于需要在此列举的第三方分发组件。

## T03 法务复核结论（2026-12-25）

依据 `docs/legal-openjdk-review.md`（非正式法律意见，商用/上架/对外发布前须专业开源律师书面意见）：

1. **JRE 不进 IPA（最高优先级红线）**：M4/M5 及未来真机阶段，JRE 与图形库均由用户在真机侧载环境**按需独立下载**，启动器与 JRE 保持**独立程序 / 独立分发**（路径 A），不把 `libjvm.dylib` 以 JNI 链入启动器 Mach-O，IPA 内保持零第三方二进制基线。
2. **§2.2 严格结论**：OpenJDK 8 核心 HotSpot（`libjvm.dylib`）为 **GPL-2.0-only 且不带 CPE**，与本项目 GPL-3.0 严格不兼容；CPE **不能自动消解**冲突，也不能把基础许可从 "only" 升级为 "or later"。在律师结合最终进程/链接架构出具书面意见前，不得认定合法；不得抱有「CPE 万能论」。
3. **§2.3 二进制分发法定义务（不因不打包而豁免，若由本项目托管下载即触发）**：GPLv2 §1/§2/§3 全套义务——保留版权与免责声明、附 `LICENSE`（GPLv2+CPE 全文）+ `ASSEMBLY_EXCEPTION` + `THIRD_PARTY_README` + `NOTICE`、标明修改点与日期、提供完整对应源码（含上游森林/commit、补丁、构建脚本、内嵌第三方库源码）**或** ≥3 年、面向任何第三方、成本价的书面源码要约，且网络下载须在**同一地点**提供源码等价访问。第三方（Pojav）构建的分发义务**不能靠指向其 GitHub 免除**。
4. **Lucida 专有字体「禁止引入」红线**：实测 `jre8-zero-aarch64-ios.tar.xz` 含 8 个 `lib/fonts/Lucida*.ttf`，来自 `jre_override/lib/fonts`、**非 OpenJDK 上游**；Bigelow & Holmes EULA 禁止未经书面许可再分发或嵌入移动 App（含 iOS）。这是独立于 GPL 的版权侵权风险，引入前必须剔除或取得书面授权。
5. **上游基线矛盾**：release notes 指向 `openjdk-multiarch-jdk8u@99f3f8b`，当前 iOS CI 克隆 `corretto/corretto-8`；对应源码范围未定，`Runtime/Vendor/JRE/VERSION` 保持 `PENDING`。
6. **Gate 1–3 待办**（详见 `docs/legal-openjdk-review.md` 第三节）：Gate 1 引入前（律师复核 GPL-2.0-only/HotSpot 与 GPL-3.0 集成形态、核实基线、剔除 Lucida、清理 Android 残留、确认 JRE 不进 IPA、落实 LGPL 策略、修正文档误述——本轮 T05 完成 1.7 文档部分）；Gate 2 对外分发前（备齐法律文本、满足 GPLv2 §3 源码等价访问/≥3 年书面要约、标明修改点、更新登记表、附齐其他 Vendor 许可全文、保留署名）；Gate 3 持续（上游更新重跑 Gate 1–2、保存历史源码与要约 ≥3 年、商用/上架前取得律师书面意见）。**任一 Gate 未通过不得合入二进制或对外分发。**

## 运行时依赖清单（登记模板，当前全部「未引入」）

下表登记预期/实测合规口径。**任何第三方运行时组件在进入 `Runtime/Vendor/**` 前必须逐项登记并补齐四件套，否则不得合入或分发。**「§3 源码等价访问 / ≥3 年书面要约」列在引入二进制前必须落实为可核验的交付物。

| 组件名 | 版本 / commit | 许可证（SPDX，实测 / 预期） | 源码地址 | 修改点 | 目录 | §3 源码等价访问 / ≥3 年书面要约 | 状态 |
|---|---|---|---|---|---|---|---|
| JRE（OpenJDK 派生） | 待定（基线未核实，不得预填 `jre8-99f3f8b`） | `GPL-2.0-only WITH Classpath-exception-2.0` + `OpenJDK Assembly Exception` + `THIRD_PARTY_README`（CPE 不覆盖 HotSpot `libjvm`） | 待核实（上游森林 commit / 补丁集 / 构建脚本） | 无 | `Runtime/Vendor/JRE` | 待办：同地点完整对应源码 **或** ≥3 年、面向任何第三方、成本价书面要约；仅指向 Pojav/Oracle 仓库不满足 | 未引入 / 不进 IPA |
| GL4ES | 待定 | `MIT` | `https://github.com/ptitSeb/gl4es` | 无 | `Runtime/Vendor/GL4ES` | 保留版权与 MIT 全文；标注修改点 | 未引入 |
| MetalANGLE / ANGLE | 待定 | **`BSD-3-Clause`**（实测更正：非 T03 早期所记 BSD-2.0） | `https://github.com/kakashidinho/metalangle` | 无 | 待登记 | 保留三条款与非背书声明；标注修改点 | 未引入 |
| MoltenVK | 待定 | `Apache-2.0`（Khronos 已弃用、社区维护） | `https://github.com/KhronosGroup/MoltenVK` | 无 | `Runtime/Vendor/MoltenVK` | 保留 LICENSE + NOTICE + 专利授权/终止条款 | 未引入 |
| LWJGL / LWJGL3 | 待定 | `BSD-3-Clause` | `https://github.com/LWJGL/lwjgl3` | 无 | 待登记 | 保留版权、条件列表与免责声明；不得用 LWJGL 名称背书 | 未引入 |
| SDL（可选） | 待定 | `zlib` | `https://github.com/libsdl-org/SDL` | 无 | `Runtime/Vendor/SDL` | 保留声明；不得歪曲来源；修改版显著标注 | 未引入 |
| OpenAL Soft | 待定 | **`LGPL-2.0-or-later`**（HRTF 数据集 `Apache-2.0`） | `https://github.com/kcat/openal-soft` | 无 | `Runtime/Vendor/OpenALSoft` | 优先动态链接；**静态链接须额外提供可重链接目标文件 `.o` + 链接脚本**（LGPL-2.0 §6(a)）；附 Apache-2.0 HRTF 声明 | 未引入 |
| freetype（JRE 内部） | 待定 | **`FTL` 或 `GPL-2.0` 双许可（选 FTL 才兼容 GPL-3.0）** | `https://freetype.org/license.html` | 无 | JRE 内部 | 按 FTL 条款登记并核实实际构建选择；FTL 与 GPL-2.0 不兼容 | 未引入 |
| libffi（JRE 内部） | 待定 | `MIT` | `https://github.com/libffi/libffi` | 无 | JRE 内部 | 保留版权与许可全文 | 未引入 |
| **Lucida TTF**（Pojav 资产内） | — | **专有（Bigelow & Holmes EULA）** | — | — | — | **❌ 禁止引入 / 禁止未授权再分发或嵌入移动 App；必须剔除或取得书面授权** | 红线 |

> 上表「预期/实测许可证」用于发布前法务复核参考，最终以实际选型组件的完整许可文本为准；本轮所有组件均为「未引入」，**不随包附带任何二进制**。

## 登记要求与架构隔离

1. 组件名与版本必须与 `Runtime/Vendor/<组件>/VERSION` 完全一致；`VERSION` 在来源基线未核实时保持 `PENDING`，不得预填未经核实信息。
2. 许可证原文必须完整保留在对应目录的 `LICENSE` 文件中（选型后补齐），并附 `ASSEMBLY_EXCEPTION` / `THIRD_PARTY_README` / `NOTICE`；不得删改上游版权头（OpenJDK 文件头含 "DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER"）。
3. 任何本地补丁都必须在 `NOTICE` 与「修改点」列逐条说明并标明改动日期。
4. 引入新组件时同步更新本表，并确认其许可证与本项目 GPL-3.0 分发义务不冲突：
   - **GPL-2.0-only / HotSpot `libjvm` 与 GPL-3.0 不兼容**：不得依赖 CPE 消解；须靠**架构隔离（独立程序 / 独立分发，JRE 不进 IPA）**或**许可调整（GPL-2.0-or-later / 替换 JVM）**解决，并经律师书面复核。
   - LGPL 组件（如 OpenAL Soft）优先**动态链接**；若静态链接则必须提供可重链接目标文件。
   - GPL 组件须随分发提供对应源码或 ≥3 年书面要约，且网络下载须在同一地点提供源码等价访问。
5. 保留 FCL-Team 及所有上游作者署名；不得删改任何上游版权声明。

## GPL-3.0 合规说明

- 本项目自身为 **GPL-3.0** 开源：衍生作品须以同许可证开源，并保留版权与署名。
- 本工程为**社区非官方版**，与 FCL-Team 官方无关；启动器层与 M4/M5 代码链路为洁净室原创实现。
- 对外统一表述为「自研启动器 + 开源运行时（选型后）」，不使用「移植了某启动器」的表述。
- 即便运行时以开源依赖形式引入，分发的 IPA / 下载包仍须遵守 GPL-3.0 及上游各组件许可证；商用、上架或对外发布前须取得专业开源律师书面意见。

项目许可：GPL-3.0。社区非官方版，与 FCL-Team 官方无关。原项目署名 FCL-Team。
官方地址：https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5
