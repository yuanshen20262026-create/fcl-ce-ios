# 第三方声明（THIRD_PARTY_NOTICES）

## 当前版本（v0.3.6 R2.2，2026-12-27）

**v0.3.4 R1 起，IPA 内已随包内置 12 项第三方运行时资产（4 套 JRE + 3 套 LWJGL + 5 类渲染库）。** 二进制不在仓库中，由 CI 按固定 URL + 固定 SHA-256 下载、校验、解压后注入 `FCL-CE.app/Runtime/`；逐项清单、落点、校验值与 CI 校验项见 **`docs/RUNTIME_ASSETS.md`**（随包落盘副本：`Runtime/licenses/RUNTIME_ASSETS.md`）。

- 随包落点：`Runtime/java_runtimes/java-{8,17,21,25}-openjdk/`（OpenJDK 派生 JRE，含 `libjvm.dylib` 与 `libjli.dylib`）、`Runtime/lwjgl/{3.3.3,3.3.6,3.4.1}/`（`lwjgl-<ver>.jar` + `natives/*.dylib`）、`Runtime/renderers/`（GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virglrenderer）、`Runtime/licenses/`、`Runtime/runtime-manifest.json`。解压后合计约 500MB 量级。
- **R2.1（v0.3.5）起内置 JRE 进入自检链路**：仅用户主动触发的自检代码路径会 `dlopen` 内置 `libjli.dylib` / `libjvm.dylib`（`JLI_Launch` → `fclce.Bootstrap` 与 JNI 字节码自检，均为代码路径、**未真机验证**）。
- **R2.2（v0.3.6）起图形桥进入「第一方 JNI 桥 + 库加载/符号解析 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检」**：新增**本项目原创**的 `Runtime/bridge/libfclcebridge.dylib`（源码 `Tools/graphics-bridge/{include,src}`，**不进 app 包**），在 JVM 内对 7 个渲染库做 `dlopen`/`dlsym`、对 MetalANGLE 做 EGL 初始化探测、并用 `nativeInputSelfTest` 在 JVM 内把事件回环进 Java `fclce.bridge.InputSink`（**Swift 侧推送接口 `fclce_bridge_input_push`/`input_snapshot` 已导出但本轮未启用**——JLI 同步返回前 JVM 已销毁，R2.3 常驻 JVM 后接通）（同样**未真机验证**）。**明确不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer（按原文拼写为 CAMetalLayer）、不注入游戏、不启动游戏**；`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 仍恒 `false`，**游戏启动、图形表面与转译渲染、输入注入仍未接通，本版仍不能进游戏、未在任何真机验证**。LWJGL 自带 `libglfw` 等为 macOS 构建、iOS 不可加载。
- `Runtime/Vendor/**` 仍只有五类组件的规范骨架（`README.md` / `VERSION` / `NOTICE`），**仓库内不含任何第三方二进制或源码**；实际二进制由 CI 注入到 `Runtime/`，不入库。R2.1 随包新增的 `Resources/JliSelfCheck/fclce/Bootstrap.class` 与源码 `Tools/jli-selfcheck/Bootstrap.java`（不进 app 包）、R2.2 随包新增的 `Resources/JliSelfCheck/fclce/bridge/*.class` 与源码 `Tools/graphics-bridge/java/**`、以及 `Runtime/bridge/libfclcebridge.dylib`（由 `Tools/graphics-bridge/src/*.m` 在 CI 编译）**均为本项目原创（第一方），非第三方组件**，不计入 12 项第三方资产登记表。
- 使用的 Foundation / SwiftUI / Combine / UIKit / QuartzCore / CryptoKit / Metal / Network / SceneKit / Compression / AuthenticationServices / os.log 均为 Apple 系统框架，随 SDK 提供，不属于需要在此列举的第三方分发组件。

### 构建期使用的 OpenJDK JNI 头文件（**不进 IPA**，v0.3.6 R2.2 新增）

| 组件名 | 版本 / 来源 | 许可证（SPDX） | 用途 | 仓库位置 | 是否进 IPA | 边界 |
|---|---|---|---|---|---|---|
| OpenJDK JNI 头文件 `jni.h`、`jni_md.h`（macOS/iOS 变体） | `openjdk/jdk8u`（分支 master，2026-12-27 拉取）：`jdk/src/share/javavm/export/jni.h`、`jdk/src/macosx/javavm/export/jni_md.h`；版权头 `Copyright (c) 1996, 2013, Oracle and/or its affiliates.` 原样保留、**未修改** | `GPL-2.0-only WITH Classpath-exception-2.0` | 仅**编译期**：CI 用 `xcrun --sdk iphoneos clang -ITools/graphics-bridge/include` 编译 `Tools/graphics-bridge/src/*.m`（第一方 JNI 桥）时引用 | `Tools/graphics-bridge/include/`（附 `PROVENANCE.md` 记录来源 / 许可 / 仅编译期使用） | **不进**（`Tools/` 不被 `project.yml` 任何 target 引用，`Resources/` 之外的源码不入 app 包） | 许可全文已随 `docs/runtime-assets/GPLv2-OpenJDK.txt` + `ASSEMBLY_EXCEPTION.txt` 收录（打包时落 `Runtime/licenses/`）；本项目不重新许可、不修改上游文件 |

> 说明：这两个头文件是**构建期文本依赖**，不构成 IPA 内的新二进制；12 项第三方二进制资产清单与 SHA-256 自 R1 起未变。若后续改为随包分发任何编译自 OpenJDK 代码的二进制，须按 GPLv2 义务重新评估。

### v0.3.4 R1 内置第三方资产登记（12 项）

| 组件名 | id | 版本 | 许可证（SPDX / 实测口径） | 来源（固定 URL 前缀 + 固定 SHA-256） | IPA 内落点 | 源码 / §3 要约义务 |
|---|---|---|---|---|---|---|
| OpenJDK 8 (iOS arm64) | `jre8` | 8u472（`JAVA_VERSION=1.8.0_472`） | `GPL-2.0-only WITH Classpath-exception-2.0` + Assembly Exception（**HotSpot `libjvm` 不带 CPE**） | `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108` / `jre8-ios-aarch64.tar.xz` / `0fae0b3a…e34c` | `Runtime/java_runtimes/java-8-openjdk` | ❌ 未落实（Gate 2 待办） |
| OpenJDK 17 (iOS arm64) | `jre17` | 17.0.20 | 同上 | `jre17-ios-aarch64.tar.xz` / `83e996e5…b7f0` | `Runtime/java_runtimes/java-17-openjdk` | ❌ 未落实（Gate 2 待办） |
| OpenJDK 21 (iOS arm64) | `jre21` | 21.0.8 | 同上 | `jre21-ios-aarch64.tar.xz` / `6fdcde7d…df83` | `Runtime/java_runtimes/java-21-openjdk` | ❌ 未落实（Gate 2 待办） |
| OpenJDK 25 (iOS arm64) | `jre25` | 25.0.4 | 同上 | `jre25-ios-aarch64.tar.xz` / `7abb374c…bdf7` | `Runtime/java_runtimes/java-25-openjdk` | ❌ 未落实（Gate 2 待办） |
| LWJGL 3.3.3 | `lwjgl333` | 3.3.3 | `BSD-3-Clause` | `lwjgl-3.3.3.jar` / `ab3e13e2…e460`；`lwjgl33-natives.tar.xz` / `4d7cf72e…e57d` | `Runtime/lwjgl/3.3.3` | 保留三条款与免责声明；不做名称背书 |
| LWJGL 3.3.6 | `lwjgl336` | 3.3.6 | `BSD-3-Clause` | `lwjgl-3.3.6.jar` / `cbd9acee…11ad`；`lwjgl36-natives.tar.xz` / `54e08a45…78df` | `Runtime/lwjgl/3.3.6` | 同上 |
| LWJGL 3.4.1 | `lwjgl341` | 3.4.1 | `BSD-3-Clause` | `lwjgl-3.4.1.jar` / `b99ebbea…b410`；`lwjgl41-natives.tar.xz` / `32630a70…e7a0` | `Runtime/lwjgl/3.4.1` | 同上 |
| GL4ES | `gl4es` | 1.1.4 | `MIT` | Amethyst-iOS `@f98c413` / `libgl4es_114.dylib` / `23f44c1c…8792` | `Runtime/renderers/libgl4es_114.dylib` | 保留版权与 MIT 全文 |
| MetalANGLE | `metalangle` | MetalANGLE (fork) | `BSD-3-Clause`（实测更正：非早期所记 BSD-2.0） | `libEGL.framework/{libEGL,Info.plist}`、`libGLESv2.framework/{libGLESv2,Info.plist}` / `1b8f503d…8fbe` 等 4 个校验值 | `Runtime/renderers/libEGL.framework/`、`libGLESv2.framework/` | 保留三条款与非背书声明 |
| MoltenVK | `moltenvk` | Amethyst snapshot (`f98c413`) | `Apache-2.0`（Khronos 已弃用、社区维护） | `libMoltenVK.dylib` / `3f7c8672…3543` | `Runtime/renderers/libMoltenVK.dylib` | 保留 LICENSE + NOTICE + 专利条款 |
| Mesa OSMesa / Zink | `osmesa_zink` | Amethyst snapshot (`f98c413`) | `MIT`（按打包方声明；**逐文件许可核实仍待办**） | `libOSMesa.8.dylib` / `4f0d130c…f131`；`libglapi.0.dylib` / `091b6216…0f6f` | `Runtime/renderers/libOSMesa.8.dylib`、`libglapi.0.dylib` | 保留许可全文 |
| virglrenderer | `virglrenderer` | Amethyst snapshot (`f98c413`) | `MIT`（同上，逐文件核实待办） | `libvirgl_test_server.dylib` / `4c0a81db…02c7` | `Runtime/renderers/libvirgl_test_server.dylib` | 保留许可全文 |

> 上表 SHA-256 为缩写以便阅读，**完整 64 位值以 `docs/RUNTIME_ASSETS.md` 与 `.github/workflows/build-ios.yml` 为准**，两者逐字节一致。
>
> LWJGL natives 内含 `liblwjgl.dylib`、`libglfw.dylib`、`liblwjgl_opengl.dylib`、`libopenal.dylib`（最后一个按上游为 OpenAL Soft，`LGPL-2.0-or-later`）；`docs/runtime-assets/LGPL-2.0.txt` 已随包落盘，但**精确版本与许可文本仍待逐项核实**。JRE 内嵌 FreeType / libffi / zlib / libjpeg / LittleCMS / CUPS 等同样待逐项确认（FreeType 须确认走 FTL 才与 GPL-3.0 兼容，`docs/runtime-assets/FTL.txt` 已随包落盘）。

### v0.3.4 R1 法务状态（必须与功能状态一起读）

- **用户明确选择（2026-12-26）**：用户明确决定「**JRE 与渲染器全部内置**」，该决定**覆盖既有的 Gate 1.5「JRE 不进 IPA（最高优先级红线）」**。下述 T03 结论第 1 条中的「JRE 不进 IPA / IPA 内零第三方二进制基线」按本轮决定**不再成立**，仅作历史记录保留。
- **风险未消除**：OpenJDK 8 核心 HotSpot（`libjvm.dylib`）为 **GPL-2.0-only 且不带 CPE**，与本项目 GPL-3.0 严格不兼容；CPE 不能自动消解冲突，也不能把 "only" 升级为 "or later"。内置使分发义务**直接触发**：GPLv2 §1/§2/§3（保留版权与免责声明、随附许可全文、标明修改点与日期、提供完整对应源码**或** ≥3 年面向任何第三方成本价的书面源码要约、网络下载须同地点源码等价访问）。目前只落了许可文本，**源码/要约尚未落实**。**须专业开源律师结合最终进程/链接架构出具书面意见后，方可对外发布或商用。**
- **Gate 1–3 其余项仍待办**（Gate 1 未被覆盖的部分 + Gate 2 + Gate 3 均未通过）；Gate 1.5 只是被用户决定覆盖，**不等于合规结论通过**。详见 `docs/legal-openjdk-review.md`（末节「v0.3.4 R1 变更记录（2026-12-26）」）。**仅侧载分发，不进 App Store。**

## T03 法务复核结论（2026-12-25，历史记录；其中第 1 条已被 2026-12-26 用户决定覆盖）


依据 `docs/legal-openjdk-review.md`（非正式法律意见，商用/上架/对外发布前须专业开源律师书面意见）：

1. ~~**JRE 不进 IPA（最高优先级红线）**：M4/M5 及未来真机阶段，JRE 与图形库均由用户在真机侧载环境**按需独立下载**，启动器与 JRE 保持**独立程序 / 独立分发**（路径 A），不把 `libjvm.dylib` 以 JNI 链入启动器 Mach-O，IPA 内保持零第三方二进制基线。~~
   **⚠️ 本条已被 2026-12-26 用户决定覆盖**（「JRE 与渲染器全部内置」，见上文「v0.3.4 R1 法务状态」）。v0.3.4 R1 起 IPA 内已内置 4 套 JRE + 3 套 LWJGL + 5 类渲染库；**该覆盖是产品决定，不是合规结论**，GPL-2.0-only 与 GPL-3.0 的兼容风险、GPLv2 §3 义务均未消除。
2. **§2.2 严格结论**：OpenJDK 8 核心 HotSpot（`libjvm.dylib`）为 **GPL-2.0-only 且不带 CPE**，与本项目 GPL-3.0 严格不兼容；CPE **不能自动消解**冲突，也不能把基础许可从 "only" 升级为 "or later"。在律师结合最终进程/链接架构出具书面意见前，不得认定合法；不得抱有「CPE 万能论」。
3. **§2.3 二进制分发法定义务（不因不打包而豁免，若由本项目托管下载即触发）**：GPLv2 §1/§2/§3 全套义务——保留版权与免责声明、附 `LICENSE`（GPLv2+CPE 全文）+ `ASSEMBLY_EXCEPTION` + `THIRD_PARTY_README` + `NOTICE`、标明修改点与日期、提供完整对应源码（含上游森林/commit、补丁、构建脚本、内嵌第三方库源码）**或** ≥3 年、面向任何第三方、成本价的书面源码要约，且网络下载须在**同一地点**提供源码等价访问。第三方（Pojav）构建的分发义务**不能靠指向其 GitHub 免除**。
4. **Lucida 专有字体「禁止引入」红线**：实测 `jre8-zero-aarch64-ios.tar.xz` 含 8 个 `lib/fonts/Lucida*.ttf`，来自 `jre_override/lib/fonts`、**非 OpenJDK 上游**；Bigelow & Holmes EULA 禁止未经书面许可再分发或嵌入移动 App（含 iOS）。这是独立于 GPL 的版权侵权风险，引入前必须剔除或取得书面授权。
5. **上游基线矛盾**：release notes 指向 `openjdk-multiarch-jdk8u@99f3f8b`，当前 iOS CI 克隆 `corretto/corretto-8`；对应源码范围未定，`Runtime/Vendor/JRE/VERSION` 保持 `PENDING`。
6. **Gate 1–3 待办**（详见 `docs/legal-openjdk-review.md` 第三节）：Gate 1 引入前（律师复核 GPL-2.0-only/HotSpot 与 GPL-3.0 集成形态、核实基线、剔除 Lucida、清理 Android 残留、确认 JRE 不进 IPA［= Gate 1.5，**已被 2026-12-26 用户决定覆盖**］、落实 LGPL 策略、修正文档误述——T05 完成 1.7 文档部分）；Gate 2 对外分发前（备齐法律文本、满足 GPLv2 §3 源码等价访问/≥3 年书面要约、标明修改点、更新登记表、附齐其他 Vendor 许可全文、保留署名）；Gate 3 持续（上游更新重跑 Gate 1–2、保存历史源码与要约 ≥3 年、商用/上架前取得律师书面意见）。**除 Gate 1.5 被用户决定覆盖外，其余 Gate 仍未通过：v0.3.4 R1 的二进制内置是用户决定的结果，不等于合规放行；对外分发仍须先过 Gate 2 与律师书面复核。**

## 运行时依赖清单（登记表；v0.3.4 R1 起「已内置」项见上表）

下表登记预期/实测合规口径。**任何第三方运行时组件在进入 `Runtime/Vendor/**` 前必须逐项登记并补齐四件套，否则不得合入或分发。**「§3 源码等价访问 / ≥3 年书面要约」列在引入二进制前必须落实为可核验的交付物。

> v0.3.4 R1 状态更新：JRE / GL4ES / MetalANGLE / MoltenVK / LWJGL **已随 IPA 内置**（由 CI 按固定 SHA-256 注入 `Runtime/`，不在 `Runtime/Vendor/**`）；OpenAL Soft 随 LWJGL natives 的 `libopenal.dylib` 一并内置；freetype / libffi 在 JRE 内一并内置；Lucida 字体**已在 CI 强制剔除**；SDL 仍未引入。**所有「已内置」组件的版本基线、逐文件许可与 §3 义务均未全部落实，仍是待办。**
>
> v0.3.6 R2.2 状态更新：**未新增任何第三方二进制**；新增的是本项目原创的第一方 JNI 桥（`Runtime/bridge/libfclcebridge.dylib`）与构建期 OpenJDK JNI 头文件（见上文条目，不进 IPA）。R2.2 只让图形库/ LWJGL natives 在**用户触发的 JVM 自检内**被 `dlopen`/`dlsym`（外加 MetalANGLE EGL 初始化探测），**不创建表面/GL 上下文、不注入游戏、不启动游戏**，因此上表各「已内置」项的登记状态、法务风险与待办**均不改变**。另据实测：LWJGL 自带 `libglfw.dylib` / `libglfw_async.dylib` / `libopenal.dylib` / `libfreetype.dylib` / `libspirv-cross.dylib`（及 3.3.3/3.3.6 的 `libshaderc.dylib`）为 **macOS 构建（platform=macos），iOS 不可加载**，GLFW 窗口路径仍待后续（iOS 版 GLFW 或自研窗口桥）。

| 组件名 | 版本 / commit | 许可证（SPDX，实测 / 预期） | 源码地址 | 修改点 | 目录 | §3 源码等价访问 / ≥3 年书面要约 | 状态 |
|---|---|---|---|---|---|---|---|
| JRE（OpenJDK 派生）×4 | `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108`：8u472 / 17.0.20 / 21.0.8 / 25.0.4（对应上游森林 commit 与补丁集**仍未锁定**） | `GPL-2.0-only WITH Classpath-exception-2.0` + `OpenJDK Assembly Exception`（CPE 不覆盖 HotSpot `libjvm`） | 待核实（需取得构建日志锁定上游森林 commit / 补丁集 / 构建脚本） | 上游已含 iOS 补丁；本项目未再改 | `Runtime/java_runtimes/java-*-openjdk`（CI 注入） | 待办：同地点完整对应源码 **或** ≥3 年、面向任何第三方、成本价书面要约；仅指向上游仓库不满足 | **已内置（R1）**／义务未落实 |
| GL4ES | 1.1.4（Amethyst snapshot `f98c413`） | `MIT` | `https://github.com/ptitSeb/gl4es` | 无 | `Runtime/renderers/libgl4es_114.dylib` | 保留版权与 MIT 全文；标注修改点（`GL4ES-MIT.txt` 已落盘） | **已内置（R1）**／逐文件核实待办 |
| MetalANGLE / ANGLE | MetalANGLE (fork)，Amethyst snapshot `f98c413` | **`BSD-3-Clause`**（实测更正：非 T03 早期所记 BSD-2.0） | `https://github.com/kakashidinho/metalangle` | 无 | `Runtime/renderers/libEGL.framework`、`libGLESv2.framework` | 保留三条款与非背书声明（`MetalANGLE-BSD-3-Clause.txt` 已落盘） | **已内置（R1）**／逐文件核实待办 |
| MoltenVK | Amethyst snapshot `f98c413` | `Apache-2.0`（Khronos 已弃用、社区维护） | `https://github.com/KhronosGroup/MoltenVK` | 无 | `Runtime/renderers/libMoltenVK.dylib` | 保留 LICENSE + NOTICE + 专利授权/终止条款（`Apache-2.0.txt` 已落盘，**NOTICE 待补**） | **已内置（R1）**／NOTICE 待办 |
| LWJGL / LWJGL3 | 3.3.3 / 3.3.6 / 3.4.1 | `BSD-3-Clause` | `https://github.com/LWJGL/lwjgl3` | 无 | `Runtime/lwjgl/<ver>` | 保留版权、条件列表与免责声明；不得用 LWJGL 名称背书（`LWJGL-BSD-3-Clause.txt` 已落盘） | **已内置（R1）** |
| SDL（可选） | 待定 | `zlib` | `https://github.com/libsdl-org/SDL` | 无 | `Runtime/Vendor/SDL`（空骨架） | 保留声明；不得歪曲来源；修改版显著标注 | 未引入 |
| OpenAL Soft | 随 LWJGL natives：`libopenal.dylib`（精确版本**待核实**） | **`LGPL-2.0-or-later`**（HRTF 数据集 `Apache-2.0`） | `https://github.com/kcat/openal-soft` | 无 | `Runtime/lwjgl/<ver>/natives/libopenal.dylib` | 动态库形态，需保留可替换性说明与许可全文（`LGPL-2.0.txt` 已落盘）；静态链接义务不适用 | **随 LWJGL natives 内置（R1）**／版本与许可待核实 |
| freetype（JRE 内部） | 随 JRE（精确版本**待核实**） | **`FTL` 或 `GPL-2.0` 双许可（须确认走 FTL 才兼容 GPL-3.0）** | `https://freetype.org/license.html` | 无 | JRE 内部 | 按 FTL 条款登记并核实实际构建选择（`FTL.txt` 已落盘） | **随 JRE 内置（R1）**／许可选择待核实 |
| libffi（JRE 内部） | 随 JRE（精确版本**待核实**） | `MIT` | `https://github.com/libffi/libffi` | 无 | JRE 内部 | 保留版权与许可全文 | **随 JRE 内置（R1）**／待核实 |
| **Lucida TTF** | — | **专有（Bigelow & Holmes EULA）** | — | — | — | **❌ 禁止引入 / 禁止未授权再分发或嵌入移动 App** | **R1 已由 CI 强制剔除**（打包前 `find -delete` + 打包后校验 `Lucida*.ttf` 数为 0，残留即中止构建） |

> 上表「预期/实测许可证」用于发布前法务复核参考，最终以实际选型组件的完整许可文本为准。**v0.3.4 R1 起 IPA 内已含第三方二进制（见上节 12 项登记表），本表不再声称「不随包附带任何二进制」**；「未引入」仅适用于 SDL 一类仍未打包的组件。

## 登记要求与架构隔离

1. 组件名与版本必须与 `Runtime/Vendor/<组件>/VERSION` 完全一致；`VERSION` 在来源基线未核实时保持 `PENDING`，不得预填未经核实信息。
2. 许可证原文必须完整保留在对应目录的 `LICENSE` 文件中（选型后补齐），并附 `ASSEMBLY_EXCEPTION` / `THIRD_PARTY_README` / `NOTICE`；不得删改上游版权头（OpenJDK 文件头含 "DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER"）。
3. 任何本地补丁都必须在 `NOTICE` 与「修改点」列逐条说明并标明改动日期。
4. 引入新组件时同步更新本表，并确认其许可证与本项目 GPL-3.0 分发义务不冲突：
   - **GPL-2.0-only / HotSpot `libjvm` 与 GPL-3.0 不兼容**：不得依赖 CPE 消解；历史上靠**架构隔离（独立程序 / 独立分发，JRE 不进 IPA）**规避，**该路径已被 2026-12-26 用户决定覆盖（R1 起 JRE 随 IPA 内置）**，因此现在必须走另一条路：**许可调整（GPL-2.0-or-later / 替换 JVM）或取得专业开源律师的书面复核意见**，并落实 GPLv2 §3 义务。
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

## 变更记录：v0.3.7 R2.3（T01–T03，仅末尾追加，不改写上文历史段）

- **Amethyst-iOS @ `f98c4133c72d39e06ceac42b57cc4477c52105fc`**：新增 GPL-3.0 第三方源码移植（原生桥 + 上游头文件/辅助源码 + R3 待编译的 Java 源码）。完整 GPL-3.0 全文（35,156 字节）随仓库 `Tools/native-bridge/include/amethyst/AMETHYST-LICENSE-GPL-3.0.txt` 与 IPA `Runtime/licenses/AMETHYST-GPL-3.0.txt` 附带；固定归档 39,914,906 字节，SHA-256 `b8cdd0bb8b541b3baf87b86f36a5cd9b8634455c512b80fd525696d8f2ffde5b`，CI 用 `Fetch Amethyst pinned commit (SHA-256)` 下载并校验。
- **移植来源与署名**：`Tools/native-bridge/src/fclce_*.m` 移植自 Amethyst-iOS `Natives/{JavaLauncher.m,egl_bridge.m,input_bridge_v3.m,ios_uikit_bridge.m,main_hook.m}` 与 `Natives/ctxbridges/gl_bridge.m`，头/辅助源码原样随包存于 `Tools/native-bridge/include/amethyst/`（保留上游版权头与 Khronos EGL / GLFW / GL4ES 等各自许可说明）；每个移植文件头部标注 commit 与修改点，衍生代码按 GPL-3.0 开源。Amethyst README 声明基于 `zhuowei/Boardwalk`（Apache-2.0），为 PojavLauncher 的 iOS 移植；PojavLauncher（LGPL-3.0）署名与 Boardwalk（Apache-2.0）声明在 R3 编译 `JavaApp/src/**` 时随 Java 源码继续保留。
- **fishhook 说明**：上游 `Natives/external/fishhook/` 为 git submodule，固定 commit 归档中为空；R2.3 `fclce_hook_min.m` 使用第一方 `Tools/native-bridge/src/fclce_fishhook.c`（BSD-3-Clause，fishhook 兼容 Mach-O 重绑定最小实现），保留 BSD-3-Clause 声明与来源说明。
- **许可风险不变**：新增 Amethyst GPL-3.0 与既有 OpenJDK `libjvm.dylib` GPL-2.0-only 与本项目 GPL-3.0 的兼容风险、GPLv2 §3 源码/要约待办、仅侧载 + JIT 等结论**均不改变**；律师书面复核前不得对外发布或商用。12 项既有资产 SHA-256 未变；**未真机验证，本版仍不能进游戏**。

## 变更记录：v0.3.7 R3（T04–T05，仅末尾追加，不改写上文历史段）

本轮 CI 步骤 `Build patched Java launchers (R3)` 用 Temurin 8 编译 pinned commit `f98c4133c72d39e06ceac42b57cc4477c52105fc` 的 `JavaApp/src/**`，产出 `Runtime/bridge/fclce-pojav-glfw.jar`、`fclce-pojav-launcher.jar`、`patchjna_agent.jar` 与 `libs_caciocavallo{,17}/`，全部随 IPA 附带并保留上游版权头与许可声明。第一方 R3 补丁仅调整 JNI 签名对齐与移除 iOS 不存在的 `AmethystAccountJNI`/`AngelAuraAmethyst` 加载，补丁点已在 `Tools/native-bridge/scripts/build-java-bridge.sh` 中逐项注明，衍生部分按 GPL-3.0 开源；**未真机验证，本版仍不能进游戏**。

| 组件 | 版本 / 来源 | 许可证 | 署名与合规动作 |
|---|---|---|---|
| **Amethyst-iOS** | `AngelAuraMC/Amethyst-iOS` @ `f98c4133c72d39e06ceac42b57cc4477c52105fc` | **GPL-3.0** | 归档 SHA-256 `b8cdd0bb8b541b3baf87b86f36a5cd9b8634455c512b80fd525696d8f2ffde5b`；`LICENSE` 35,156 B 随 IPA `Runtime/licenses/AMETHYST-GPL-3.0.txt` 附带；Java 源码与原生桥衍生代码按 GPL-3.0，保留每个移植文件版权头与修改点说明 |
| **PojavLauncher** | `PojavLauncherTeam/PojavLauncher`（经 Amethyst `JavaApp/src/launcher/**` 引入） | **LGPL-3.0** | 保留 PojavLauncherTeam 版权与 LGPL-3.0 声明；`net.kdt.pojavlaunch.*` 以 jar 形态随包，保持可替换性；`PojavClassLoader` / `Tools` / `MinecraftAccount` / `UIKit` 的第一方补丁见 `build-java-bridge.sh` |
| **Boardwalk** | `zhuowei/Boardwalk`（Amethyst README 声明的上游基础） | **Apache-2.0** | 保留 Apache-2.0 全文、NOTICE 与专利条款（`docs/runtime-assets/Apache-2.0.txt` 已落盘） |
| **LWJGL3 / lwjglx** | LWJGL 3.3.3 / 3.3.6 / 3.4.1（`JavaApp/libs/lwjgl/*.jar`，含 `lwjgl-lwjglx.jar` 与 patched `org.lwjgl.glfw.*`） | **BSD-3-Clause** | 保留 LWJGL 版权、条件列表与非背书声明（`docs/runtime-assets/LWJGL-BSD-3-Clause.txt`）；patched `GLFW.java` / `CallbackBridge.java` 修改点见 `build-java-bridge.sh` |
| **Caciocavallo** | `JavaApp/libs/caciocavallo/*.jar`（Java 8）与 `libs/caciocavallo17/*.jar`（Java 17+） | **GPL-2.0**（随 OpenJDK AWT 栈） | 保留 GPL-2.0 全文与上游署名；与 GPL-3.0 的兼容风险并入 OpenJDK `libjvm.dylib` 同一律师复核项；`libawt_xawt.dylib` 仅做存在性预检 |
| **Gson** | `JavaApp/libs/others/gson-2.13.1.jar` | **Apache-2.0** | 保留 Google Gson 版权与 Apache-2.0 声明（`docs/runtime-assets/Apache-2.0.txt`） |
| **JSR-305** | `JavaApp/libs/others/jsr305.jar` | **BSD-3-Clause** | 保留 `javax.annotation` 上游版权与免责声明 |
| **Arc DNS Injector** | `JavaApp/libs/others/arc_dns_injector.jar`（`git.artdeell.arcdns`） | 见 jar 内上游许可声明（Java agent） | 保留原作者 `artdeell` 署名与包内许可；随 `fclce-pojav-launcher.jar` 打包 |
| **fishhook** | 第一方 BSD-3-Clause 兼容实现 `Tools/native-bridge/src/fclce_fishhook.c`（上游 submodule 归档为空） | **BSD-3-Clause** | 保留 Facebook BSD-3 声明与来源说明（见 R2.3 变更记录） |

> 法务状态不变：新增 Amethyst GPL-3.0 / Caciocavallo GPL-2.0 与 OpenJDK `libjvm.dylib` GPL-2.0-only 的兼容风险、GPLv2 §3 源码等价访问 / ≥3 年书面要约义务**均未消除**；律师书面复核前不得对外发布或商用；仅侧载 + JIT；**未真机验证，本版仍不能进游戏**。

> CI JDK 8 来源更正（仅末尾追加，不改写上文历史段）：`actions/setup-java@v4` 的 Temurin 在 macOS arm64 不提供 JDK 8（最低 11），`Setup JDK 8 for patched Java launchers (R3)` 改为 `actions/setup-java@v5` + `distribution: zulu`（Zulu 8 支持 macOS ARM64），`build-java-bridge.sh` 与 manifest `jdk` 同步改为 Zulu 8；`javac -source 8 -target 8 -XDignore.symbol.file`、major 52 校验与「未真机验证，本版仍不能进游戏」口径不变。
