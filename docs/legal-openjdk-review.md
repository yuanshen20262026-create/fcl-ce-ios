# FCL-CE iOS 版：OpenJDK / 第三方运行时合规复核报告

> **文档性质**：合规研究 / 法务复核（研究模式，非 PRD，不修改任何源码、版本号或 Git 状态）
> **项目**：FCL-CE iOS 版（`/workspace/FCL-iOS`）；社区非官方版，与 FCL-Team 官方无关；自身许可证 GPL-3.0；启动器层洁净室原创 Swift；保留 FCL-Team 署名；**v0.3.4 R1 起按用户决定已随 IPA 内置 JRE/渲染库（见 §6 变更记录）；Gate 1–3 其余待办**
> **复核对象**：T03 路线拟引入的 arm64 iOS OpenJDK 8 JRE 真实资产及下游 Vendor 组件
> **复核日期 / 权威来源访问日期**：2026-12-25
> **重要声明**：**本报告为非正式法律意见（non-legal-advice）**，仅基于公开一手资料与实测资产做工程合规风险评估。**任何商用、分发、上架 App Store 或对外发布 IPA 之前，必须咨询具备开源许可证专业资质的律师并以其书面意见为准。**

---

## 一、结论摘要（Executive Summary）

| # | 问题 | 核心结论 | 风险等级 |
|---|---|---|---|
| 1 | OpenJDK 8 确切许可证 | **GPL-2.0-only + Classpath Exception（CPE）+ OpenJDK Assembly Exception + 第三方声明**。CPE 仅授予"把带 CPE 指定声明的库与独立模块链接成可执行文件并按自己选择条款分发该可执行文件"的额外许可；**HotSpot VM（`libjvm.dylib` 核心）源文件是 GPL-2.0-only 且不带 CPE** | — |
| 2 | 与本项目 GPL-3.0 兼容性 | **严格 FSF 解释下不兼容**：GPL-2.0-only 与 GPL-3.0 无法合并为单一程序；CPE **不能自动消解**该冲突，也不能把基础许可从 "only" 升级为 "or later"。若 JRE 与启动器构成同一衍生/组合作品并以 GPL-3.0 整体分发，**在律师复核前不得认定合法** | 🔴 高 |
| 3 | 二进制分发法定义务 | 只要由本项目托管供用户下载即构成"分发"，须履行 GPLv2 §1/§2/§3：保留版权与免责声明、附 GPLv2+CPE+Assembly Exception+第三方声明全文、标明修改点与日期、提供完整对应源码或 **≥3 年、面向任何第三方的书面要约**，且网络下载须在**同一地点**提供源码等价访问。第三方（Pojav）构建的分发义务**不能靠指向其 GitHub 免除** | 🔴 高 |
| 4 | Pojav 资产真实来源与许可 | 上游 fork 为 `PojavLauncherTeam/openjdk-multiarch-jdk8u`（OpenJDK jdk8u 森林镜像 + Android/iOS 补丁，GPL-2.0/CPE/Assembly Exception/THIRD_PARTY_README 齐全），构建仓库 `android-openjdk-build-multiarch` **根无 LICENSE**。实测 `jre8-zero-aarch64-ios.tar.xz` SHA-256 与给定值完全一致、**132 条目内 0 个许可证/声明文件**、含 33 个 `.dylib` 与 **8 个 Lucida 专有字体**。且 release 说明的基线（`openjdk-multiarch-jdk8u@99f3f8b`）与当前 CI 脚本（`corretto/corretto-8`）**不一致，需在引入前进一步核实** | 🔴 高 |
| 5 | 下游 Vendor 许可证 | GL4ES=MIT、MetalANGLE=**BSD-3-Clause（非 T03 所记 BSD-2.0）**、MoltenVK=Apache-2.0、LWJGL3=BSD-3-Clause、OpenAL Soft=**LGPL-2.0-or-later**、SDL=zlib、libffi=MIT、freetype=FTL/GPL-2.0 双许可（**选 FTL 才兼容 GPL-3.0**）。上述均与 GPL-3.0 兼容，但 LGPL 静态链接义务显著重于动态链接 | 🟡 中 |
| 6 | **M4/M5 能否在 IPA 内打包任何第三方二进制** | **不能（明确否定）**。既违背「不随包塞 44MB JRE」的产品/技术约束，也因 GPL-2.0-only/GPL-3.0 冲突、源码/要约义务未落地、资产无许可声明、Lucida 专有字体风险，当前 `THIRD_PARTY_NOTICES.md` 与 `Runtime/Vendor/JRE/*` 仍为占位骨架，不具备合入与分发前提 | 🔴 高 |

**最高优先级风险点（需主理人关注）**：
1. **Lucida 专有字体**：`jre8-zero-aarch64-ios.tar.xz` 内含 `lib/fonts/Lucida*.ttf` 共 8 个文件，来自 Pojav 构建仓库 `jre_override/lib/fonts`，**非 OpenJDK 上游**；Bigelow & Holmes 官方 EULA 明确禁止未经书面许可再分发或嵌入移动 App（含 iOS）。这是独立于 GPL 的**版权侵权风险**，必须剔除或取得书面授权。
2. **"CPE 万能论"误区**：T03 §5.1 中"OpenJDK mobile 静态 libjvm.a + CPE ✅ 兼容"与"Pojav 系 ⚠️ GPL-2.0-only 高风险"的二分法**过于乐观/简化**——OpenJDK 8/11/17/21 的 HotSpot 均主要是 GPL-2.0-only 且不带 CPE；CPE 只覆盖类库与 JNI/JVMTI 头文件，不能把 libjvm 变成 GPL-3.0 可链接库。
3. **零声明资产**：该 release tarball 不含任何 `LICENSE` / `NOTICE` / `ASSEMBLY_EXCEPTION` / `THIRD_PARTY_README` / 源码要约，直接分发即违反 GPLv2 §1 与 §3。
4. **来源基线矛盾**：release notes 称源自 `openjdk-multiarch-jdk8u@99f3f8b`，而 `buildjre8` 当前 `clonejdk.sh` 在 iOS 下克隆 `corretto/corretto-8`，且包含 Amazon/Corretto 署名可能 → 完整对应源码范围未定，须先核实。

---

## 二、逐项核实

### 2.1 OpenJDK 8 的确切许可证：GPL-2.0-only + CPE

#### 2.1.1 官方表述与适用前提

OpenJDK 官方许可页 `https://openjdk.org/legal/gplv2+ce.html` 标题为 **"GNU General Public License, version 2, with the Classpath Exception"**，正文由三部分构成：
1. GNU GPL v2 全文（1991 年 6 月）；
2. **"CLASSPATH" EXCEPTION TO THE GPL**；
3. **ADDITIONAL INFORMATION ABOUT LICENSING**。

CPE 的**适用前提**在官方页面中被明确限定（逐字引用）：

> Certain source files distributed by Oracle America and/or its affiliates are subject to the following clarification and special exception to the GPL, **but only where Oracle has expressly included in the particular source file's header the words "Oracle designates this particular file as subject to the "Classpath" exception as provided by Oracle in the LICENSE file that accompanied this code."**

CPE **原文**（逐字引用，OpenJDK 官方页面；与 SPDX `Classpath-exception-2.0` 及 GNU Classpath 许可页文本一致）：

> Linking this library statically or dynamically with other modules is making a combined work based on this library. Thus, the terms and conditions of the GNU General Public License cover the whole combination.
>
> As a special exception, the copyright holders of this library give you permission to link this library with independent modules to produce an executable, **regardless of the license terms of these independent modules**, and to **copy and distribute the resulting executable under terms of your choice**, provided that you also meet, for each linked independent module, the terms and conditions of the license of that module. **An independent module is a module which is not derived from or based on this library.** If you modify this library, you may extend this exception to your version of the library, but you are not obligated to do so. If you do not wish to do so, delete this exception statement from your version.

#### 2.1.2 CPE 到底授予了什么额外自由，边界在哪里

| 维度 | CPE 的授予 / 边界 |
|---|---|
| **link** | 明确将"静态或动态链接"定性为"基于该库的组合作品"，因此 GPL 条款默认覆盖整个组合；作为特别例外，版权人额外授予**与独立模块（independent modules，即非派生自/非基于该库的模块）链接**的许可，且不问这些独立模块的许可证条款 |
| **combine** | 允许链接生成 executable（可执行组合作品），**不**允许把不兼容许可证代码直接混入（cut & paste）同一文件。OpenJDK 官方 "ADDITIONAL INFORMATION" 明确警告："this would not permit you to commingle code under an incompatible license with Oracle's GPLv2 licensed code by, for example, cutting and pasting such code into a file also containing Oracle's GPLv2 licensed code and then distributing the result" |
| **under terms of your choice** | 仅针对**链接生成的可执行文件的复制与分发**；**不等于**把 CPE 覆盖的 GPLv2 库本身重新许可为 GPLv3 或专有许可，也不改变其 GPL-2.0-only 的基础条款。同时仍须遵守每个被链接独立模块各自的许可证条款 |
| **修改与移除** | 修改者可自行决定是否把 CPE 延伸到自己的版本；**移除 CPE 极其危险**：官方警告移除后可能导致分发包中部分或全部其他代码也须按 GPLv2 授权，而包内部分组件（如 Apache-2.0、FreeType）与 GPLv2 不兼容，从而破坏进一步分发能力；官方建议就此咨询开源法律律师 |
| **覆盖范围（最关键）** | 仅覆盖源文件头含 Oracle 指定语句的文件。实测 `openjdk-multiarch-jdk8u@99f3f8b`：`jdk/src/share/classes/java/lang/Object.java` 含该语句；而 `hotspot/src/share/vm/runtime/os.cpp` **不含**，明确写 "GNU General Public License **version 2 only**"。OpenJDK 核心开发者 Volker Simonis 在官方邮件列表确认："all the Java sources, most of the native class library code and all the JNI/JVMTI headers" 受 GPL+CPE 覆盖，"**most of the HotSpot sources (i.e. all the sources under src/hotspot) are only covered by the GPL (without CPE)**" |

此外，OpenJDK 8 根目录还含 **`ASSEMBLY_EXCEPTION`**（OpenJDK Assembly Exception）：明确写 "GNU General Public License version 2 **only** ("GPL2"), with the following clarification and special exception"，允许把 GPL2-only 的 OpenJDK Code 与 `Designated Exception Modules`（CPE 文件、二进制许可文件、非 GPL 开源文件及它们的合规派生）链接生成可执行文件并**以 GPL2 分发**。这是 OpenJDK 能把 GPL2-only HotSpot 与非 GPLv2 兼容组件（例如 FreeType 的 FTL：`freetype.org/license.html` 明确 FTL 与 GPLv3 兼容但**与 GPLv2 不兼容**）组合在一起的法理基础。该例外的存在本身反证：**OpenJDK 8 内部是 GPL-2.0-only 体系，而非 GPL-2.0-or-later 体系**。

#### 2.1.3 GPL-2.0-only 与 GPL-2.0-or-later 的区别

- GPLv2 §9 规定：只有程序声明了 "version 2 ... **or any later version**"，被许可人才能选择遵循该版本或 FSF 后续发布的版本；若写 "**version 2 only**"，则**没有升级到 GPLv3 的选项**。
- FSF《For Clarity's Sake, Please Don't Say "Licensed under GNU GPL 2"!》要求使用精确 SPDX 标识：`GPL-2.0-only` / `GPL-2.0-or-later` / `GPL-3.0-only` / `GPL-3.0-or-later`，并弃用含糊的 `GPL-2.0`、`GPL-3.0`。
- **关键对照**：GNU Classpath 自身为 **GPL-2.0-or-later + CPE**（`git.savannah.gnu.org/cgit/classpath.git/tree/COPYING` 源码头写 "either version 2, or (at your option) any later version"），因此 GNU Classpath 与 GPL-3.0 兼容；而 **OpenJDK 8 为 GPL-2.0-only + CPE**，不能套用 GNU Classpath 的 "or later" 结论。FSF GPLv3 讨论草案 FAQ 的兼容矩阵明确：将 `GPLv2 only` 代码并入 `GPLv3 or later` 项目 = **NO**。

### 2.2 与本项目 GPL-3.0 的兼容性（核心争议判定）

#### 2.2.1 严格法律结论

1. **GPL-2.0-only 与 GPL-3.0 不兼容**：FSF GPL FAQ `#v2v3Compatibility` 明确 "No"，理由是两者条件不同（如 GPLv3 的终止条件、安装信息要求），若试图合并会违反 GPLv2 §6；FSF《License Compatibility and Relicensing》（RMS）亦说明二者系固有冲突，无法通过单方在 GPLv3 加兼容条款解决。OpenJDK `build-dev` 邮件列表（RISC-V libatomic 静态链接讨论）中开发者直接援引 FSF 名单并确认 "For OpenJDK, the GPL version is 2 only"，指出与 GPLv3-only 库静态链接不合法。
2. **CPE 是否消解冲突？不能自动消解**：
   - CPE 是附在 GPL-2.0-only 基础许可上的**额外权限（additional permission）**，并未把 "only" 改为 "or later"；
   - CPE 的有效范围限于**带指定声明的文件**（主要是 Java 类库/本地类库/JNI 头文件）；`libjvm.dylib` 的核心 HotSpot 代码是 **GPL-2.0-only、无 CPE**，CPE 对其不赋权；
   - CPE 所授 "under terms of your choice" 针对的是**链接产生的可执行文件**的分发条款，**不是**允许把 GPLv2+CPE 代码本身以 GPLv3 重新许可，也不能单方使非 CPE 的 GPL-2.0-only 代码与 GPL-3.0 兼容。
3. **能否以 GPL-3.0 分发组合作品？保守结论：不可以（律师复核前不得认定合法）**：
   - 若启动器（GPL-3.0）通过 JNI / `dlopen` / 进程内调用把 `libjvm.dylib` 编入同一程序，按 CPE 自身定义即"making a combined work based on this library"，GPLv2 §2(b) 与 GPLv3 的同等条款会要求整个组合同时以 GPLv2 与 GPLv3 许可 → 无解；
   - GPLv3 §7 的 "Additional Terms / Additional Permissions" 框架（见 FSF《Opinion on Additional Terms》）允许把额外权限视作 GPLv3 的补充，但这是针对**以 GPLv3 为基础**的作品设计的机制，**不能把上游 GPL-2.0-only（无 "or later"）单方转换成 GPL-3.0**；
   - 仅当 JRE 与启动器**确为相互独立的程序**（独立进程/独立地址空间、通过明确定义的进程间接口通信、无代码链接/无衍生关系），才可能落入 GPLv2 §2 末段的 "mere aggregation" 与 FSF FAQ `#WhatIsCompatible` 所述"同一系统上并列安装两个独立程序无需许可证兼容"的安全区。但 iOS 侧载环境下启动器通常需进程内 JNI 调用 `libjvm.dylib`，**该架构可行性与"独立性"认定须由律师结合具体集成方式判定**。

#### 2.2.2 对 T03 现有文档的修正建议

- T03 §5.1 将 `OpenJDK mobile（静态 libjvm.a, Zero）` 标为 "✅ 兼容（CPE 允许链接其他代码不传染；注意 GPL-2.0-only 部分须依赖 CPE 条款）"——**表述不准确**：CPE 不覆盖 `libjvm` 核心，静态 `libjvm.a` 与 GPL-3.0 启动器同进程链接仍存在 GPL-2.0-only 冲突，应降级为"⚠️ 需律师复核/架构隔离后判定"。
- T03 §5.1 将 `Pojav/Amethyst 系 OpenJDK 8/17/21` 标为 "⚠️ GPL-2.0-only 高风险"——**方向正确，但应说明冲突根源是 HotSpot 的 GPL-2.0-only 而非"Pojav 系专有"**：即使换成官方 OpenJDK 或 Corretto 上游，只要 HotSpot 仍为 GPL-2.0-only，冲突依旧存在。
- 行业实践参考（**不构成法律结论**）：PojavLauncher 自身以 **LGPLv3** 发布并分发 OpenJDK GPLv2+CPE（`PojavLauncherTeam/PojavLauncher` README "Credits & Dependencies"）。LGPLv3 具备转为 GPLv3 的机制，且分发形态（独立下载 JRE）不同，不能据此推定 GPL-3.0-only 启动器在 IPA 内静态/进程内链接 JRE 必然合法。

#### 2.2.3 合规可行路径（供决策，不替代律师意见）

| 路径 | 做法 | 法律确定性 |
|---|---|---|
| **A（推荐，M4/M5 及未来真机首选）** | JRE **不进 IPA**，由用户在真机侧载环境按需独立下载；启动器与 JRE 保持独立程序/独立分发，不把 `libjvm.dylib` 链入启动器 Mach-O；同时完整履行 §3 义务（见 2.3） | 较高，但进程间调用形态仍需律师确认"独立性" |
| **B（许可侧调整）** | 若确需进程内深度链接，经全部版权人（含所有贡献者）一致同意，把本项目自身许可从 GPL-3.0 调整为 **GPL-2.0-or-later**；按 FSF 兼容矩阵，其与 GPL-2.0-only 组合的交集为 GPL-2.0-only，可消除版本冲突 | 高，但需全体权利人同意且改变项目对外许可定位 |
| **C（替换 JVM）** | 采用 EPL-2.0 / Apache-2.0 授权的洁净室 JVM（如 Eclipse OpenJ9 VM，`SPDX: EPL-2.0 OR Apache-2.0 ...`），仍须处理搭配的 OpenJDK 类库（GPL-2.0+CPE，但类库受 CPE 覆盖，链接边界更清晰） | 中高，工程与 iOS 移植成本另计 |

### 2.3 二进制分发的法定义务

#### 2.3.1 "不随 IPA 打包、由用户按需下载"是否豁免？——**不豁免**

GPLv2 §0 涵盖"copying, distribution and modification"；把二进制放在自己的服务器/Release 页供不特定用户下载，即属 distribution/conveying，§1/§2/§3 义务全部触发。GPLv2 §3 末段专门规定："If distribution of executable or object code is made by offering access to copy from a designated place, then offering equivalent access to copy the source code from the same place counts as distribution of the source code..."；FSF GPLv2 FAQ 亦明确"如果通过下载分发二进制，必须提供下载源代码的'等价访问'"。

#### 2.3.2 GPLv2 具体义务清单

| 条款 | 义务 | 对本项目 JRE 的具体含义 |
|---|---|---|
| §1 | 每份副本显著发布适当版权声明与免责声明；保持所有涉及本许可及无担保的声明完整；随附 GPLv2 全文 | 随 JRE 分发包附带 `LICENSE`（GPLv2+CPE 全文）、`ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README`、上游版权与无担保声明；**不得删改 Oracle/上游文件头**（OpenJDK 文件头含 "DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER"） |
| §2(a) | 修改文件须带显著声明，标明改动及日期 | Pojav 的 `jdk8u_ios.diff`、`jdk8u_ios_fix_clang.diff`、`jre_override/**` 以及本项目任何后续改动均须逐条列明；若打包改动文件，需在相应文件头/变更日志标注 |
| §2(b) | 含或派生自程序的整体须无偿以 GPLv2 许可全体第三方 | 对**JRE 自身及其修改**以 GPLv2+CPE（及 Assembly Exception）提供；不等于把本项目 GPL-3.0 启动器降为 GPLv2（前提是不构成单一组合作品，见 2.2） |
| §3(a)/(b)/(c) | 二进制分发三选一：**(a)** 随附完整对应机器可读源码；**(b)** 附**至少 3 年有效**的书面要约，向**任何第三方**以不超过物理分发成本提供完整对应源码；**(c)** 仅**非商业分发**且自己收到的二进制附带 §3(b) 要约时，可转附该要约信息 | 本项目非商业社区版可评估 §3(c)，但**实测 Pojav release 资产未附带任何书面源码要约**，故 §3(c) 前提不成立；**必须选择 §3(a) 或自行出具 §3(b) 书面要约**。Debian《License Information for CD vendors》明确指出："Pointing them only to an FTP server from a third party (i.e. the Debian project) is not sufficient!"——仅链接到 Pojav/Oracle 仓库不足以履行义务 |
| §3 源码定义 | 修改的优选形式 + 全部模块源码 + 接口定义文件 + 控制编译与安装的脚本 | 对本资产至少包括：精确上游 commit 的完整 OpenJDK 森林（`openjdk-multiarch-jdk8u@99f3f8b` 或经核实的实际基线）、`patches/*.diff`、`jre_override/**`、全部 `*.sh` 构建脚本、以及二进制内嵌第三方库（Freetype 2.10.4、CUPS 2.2.4、libffi、libjpeg、lcms、zlib 等）对应源码与许可 |
| §3 末段 | 网络下载二进制须在**同一地点**提供源码等价访问 | 若 JRE 下载走自有服务器/Release，须在同站点/同 Release 提供对应源码包或可复现构建包（含补丁与脚本），且下载源码不得比下载二进制更困难或收费更高 |

**CPE 与声明附带**：CPE 并非"免除 GPL 义务"，而是额外权限；分发时必须**随附 CPE 全文**（通常在 `LICENSE` 末尾）以及 OpenJDK `ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README`（OpenJDK 官方许可页的 "ADDITIONAL INFORMATION ABOUT LICENSING" 明确警告："Failing to distribute notices associated with some files may also create unexpected legal consequences."）。

#### 2.3.3 OpenJDK 官方构建二进制 vs 第三方发行版（Pojav 系）构建：义务差异

| 维度 | OpenJDK 官方构建（jdk.java.net / Oracle OpenJDK） | 第三方发行版构建（Pojav 系本资产） |
|---|---|---|
| 许可证与声明 | 发布页明示 "GNU General Public License, version 2, with the Classpath Exception"；上游分发包内含 `LICENSE`（GPLv2+CPE）、`ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README` | 构建仓库根**无 LICENSE**；release tarball **0 个许可/声明/要约文件**（实测） |
| 源码与要约 | 官方提供源码 tag / Mercurial 仓库（`jdk.java.net/archive/` Notes）；Oracle 另有《Source Code Offer for Open Source Components》书面要约，明确 **3 年内**可书面索取 GPL/LGPL 组件对应源码，仅收介质与分发成本 | Pojav 公开了 `openjdk-multiarch-jdk8u` 与 `android-openjdk-build-multiarch`，但**未随二进制附带 §3(b) 书面要约**，且上游基线存在矛盾（见 2.4） |
| 再分发者可援引的路径 | 原样再分发时较易满足 §3(c)（非商业 + 转附收到的书面要约信息）或自行给 §3(b) 要约 / §3(a) 同地点源码 | §3(c) 前提不满足；须**自行**提供完整对应源码或 3 年书面要约，并自行补齐全部声明、CPE 全文、修改点与内部第三方库清单；**不能仅以"上游开源"为由免责** |
| iOS arm64 可用性 | 官方 GA 构建仅 Linux/macOS/Windows，**不包含 arm64 iOS Mach-O 目标**，无法直接用于本项目 | 唯一已实测可产 arm64 iOS Mach-O 的真实资产，但附带下述全部合规缺口 |

> 附注：即便选择"自行从官方源码构建"以成为自身二进制的第一分发者，也仍需履行 §1/§2/§3 全部义务，并额外承担自身 iOS 移植补丁的开源与声明义务。

#### 2.3.4 二进制内部隐藏的额外第三方组件（实测发现）

从 `jre8-zero-aarch64-ios.tar.xz` 132 条目中识别出的非 OpenJDK 核心内容：
- **第三方动态库**：`libfreetype.dylib`（FreeType：FTL 或 GPLv2 双许可；FTL 与 GPL-2.0 **不兼容**）、`libjpeg.dylib`、`liblcms.dylib`、`libzip.dylib`、`libffi.8.dylib`（MIT）、`libsunec.dylib` 等，共 33 个 `.dylib`；
- **1 个残留 Android ELF**：`java-8-openjdk/lib/libawt_headless.so`（跨平台打包残留，需清理并核实来源）；
- **8 个 Lucida 字体**：`lib/fonts/Lucida*.ttf`，来自 `jre_override/lib/fonts`——**非 OpenJDK 上游自带**。`openjdk/jdk8u` 与 `corretto/corretto-8` 均无此文件；OpenJDK 社区（JDK-8191522 等）确认 Lucida 字体从未属于 OpenJDK，Oracle JDK 曾凭 OEM 许可分发；Bigelow & Holmes 官方 Lucida EULA 明确禁止未经单独书面许可复制、再分发或嵌入移动 App（明确点名 iOS/Android）。**该字体构成本项目独立于 GPL 的最高 severity 风险，必须剔除或取得书面授权。**

### 2.4 PojavLauncherTeam/android-openjdk-build-multiarch 真实来源与许可核实

#### 2.4.1 证据链

| 核实项 | 一手证据与结果 |
|---|---|
| 构建脚本仓库 | `PojavLauncherTeam/android-openjdk-build-multiarch`，默认分支 `buildjre8`，描述 "Build and packaging script for building OpenJDK, used for PojavLauncher"；README 标题 `mobile-openjdk8-build-multiarch`，称 "Based on http://openjdk.java.net/projects/mobile/android.html"；**GitHub API `license: null`、根目录无 LICENSE/NOTICE** |
| 上游克隆脚本 | `clonejdk.sh`：`TARGET_JDK=arm` → `openjdk/aarch32-port-jdk8u`；**`BUILD_IOS=1` → `corretto/corretto-8`**；其他 → `openjdk/jdk8u`（均 `--depth 1`） |
| 补丁集 | `patches/` 含 `jdk8u_android.diff`(2,383,172 B)、`jdk8u_android_aarch32.diff`、`jdk8u_android_main.diff`、`jdk8u_android_page_trap_fix.diff`、**`jdk8u_ios.diff`(76,663 B)**、**`jdk8u_ios_fix_clang.diff`(6,100 B)**；`buildjdk.sh` 在 `BUILD_IOS=1` 分支应用后两个 iOS 补丁 |
| 外部依赖与覆盖 | `getlibs.sh` 下载 FreeType `$BUILD_FREETYPE_VERSION`（默认 2.10.4）与 CUPS 2.2.4；`jre_override/lib/` 含 `fonts/`（8 个 Lucida TTF）与 fontconfig 配置；`tarjdk.sh` 在 Android 路径使用 `termux/termux-elf-cleaner` v2.2.0，iOS 路径打包 `jre8-${TARGET_SHORT}-*.tar.xz` |
| CI 实际路径 | `.github/workflows/build.yml` 的 `build_iosport` job（MacStadium）设 `BUILD_IOS=1` 后执行 `ci_build_arch_aarch64.sh` → `ci_build_global.sh` → `clonejdk.sh` → `buildjdk.sh` → `tarjdk.sh` |
| Release 说明 | tag `jre8-99f3f8b`（pre-release "JRE8 for sandboxed iOS"）写明：**Zero VM built from `PojavLauncherTeam/openjdk-multiarch-jdk8u@99f3f8b`**；Half-JIT 为 `@83db4a1`；并说明 Zero 无 JIT、Half-JIT 需 `-Xint` |
| 上游 fork 真实性质 | `PojavLauncherTeam/openjdk-multiarch-jdk8u`（Public archive）：README 称 "Mirror of jdk8u mercurial forest at OpenJDK, with patches to allow building for aarch32, aarch64, Android, and iOS"，About 指向 `hg.openjdk.java.net/aarch64-port/jdk8u-shenandoah`；GitHub 标注 **GPL-2.0 license**；根目录含 `LICENSE`（GPLv2+CPE 全文）、`ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README`，**无顶层 NOTICE** |
| 实测资产 | `jre8-zero-aarch64-ios.tar.xz`：43,884,960 字节，SHA-256 `d1ab7ea3...a72559`（与任务给定值逐位一致）；132 条目、33 个 `.dylib`、1 个 `.so`、8 个 Lucida TTF；**`licen|notice|assembly|copyright|readme|release` 匹配数 = 0** |

#### 2.4.2 诚实边界：需在引入前进一步核实的事项

1. **上游基线矛盾**：Release notes 指向 `openjdk-multiarch-jdk8u@99f3f8b`，但当前 `buildjre8` 的 iOS CI 通过 `clonejdk.sh` 克隆 `corretto/corretto-8`。二者源码森林不同（Corretto 含 Amazon 补丁与版权署名），**在没有该 release 的实际构建日志、commit 与补丁清单前，不能断定 43,884,960 字节资产究竟以哪一棵源码树为基线**，从而无法完整界定"对应源码"与署名义务。
2. **补丁许可与作者署名**：`patches/*.diff` 与 `jre_override/**` 未附单独 LICENSE/NOTICE 或作者署名清单；需确认补丁作者授权链（按 GPLv2 §2，其贡献随整体 GPLv2 分发，但署名与修改点须完整登记）。
3. **内部第三方库精确版本与许可**：需逐个从二进制符号/构建日志确认 FreeType、libjpeg、LittleCMS、zlib、libffi、CUPS 等的精确版本与许可文本，汇入 `THIRD_PARTY_README` 等效清单。
4. **Lucida 字体授权链**：需向 Pojav 侧核实其字体分发依据，或**直接删除 `lib/fonts/Lucida*.ttf` 并从上游重新构建**（最稳妥）。
5. **Half-JIT 变体**：`jre8-halfjit-aarch64-ios.tar.xz`（44,683,860 字节，SHA-256 待实测）来源为 `openjdk-multiarch-jdk8u@83db4a1`，若未来考虑引入须单独复核，不得沿用本轮结论。

### 2.5 下游其他 Vendor 组件许可证核对（M4/M5 合规边界表）

所有许可证均于 2026-12-25 从上游仓库/官网一手文件核实：

| 组件 | 实测许可证（SPDX） | 一手依据 | 与 GPL-3.0 兼容 | 集成与义务要点 |
|---|---|---|---|---|
| **GL4ES** | **MIT** | `ptitSeb/gl4es/LICENSE`（Copyright 2016-2018 Sébastien Chevalier；2013-2016 Ryan Hileman） | ✅ 兼容（permissive） | 静态链接 OK；保留版权声明与 MIT 全文；修改点标注 |
| **MetalANGLE / ANGLE** | **BSD-3-Clause** | `kakashidinho/metalangle/LICENSE`（Copyright 2018 The ANGLE Project Authors；含 TransGaming/Google/3DLabs 非背书条款） | ✅ 兼容（permissive） | ⚠️ **修正 T03 §5.1**：其记载 "Pojav 标 BSD-2.0" 与上游实际 **BSD-3-Clause** 不符；须按 BSD-3-Clause 登记，保留三条款与非背书声明 |
| **MoltenVK** | **Apache-2.0** | `KhronosGroup/MoltenVK/LICENSE` | ✅ 兼容 GPL-3.0（**单向**；Apache-2.0 与 GPL-2.0 不兼容，但本项目为 GPL-3.0） | 保留 `LICENSE` + `NOTICE` + 专利授权/终止条款；标注 Khronos 已弃用、社区维护风险 |
| **LWJGL / LWJGL3** | **BSD-3-Clause** | `LWJGL/lwjgl3/LICENSE.md`（Copyright 2012-present Lightweight Java Game Library） | ✅ 兼容 | 保留版权、条件列表与免责声明；不得用 LWJGL 名称背书 |
| **OpenAL Soft** | **LGPL-2.0-or-later**（默认 HRTF 数据集 Apache-2.0） | `kcat/openal-soft/README.md`："LGPL 2 or later (see COPYING)"；`COPYING` 为 GNU Library GPL v2.0；`LICENSE.Apache-2.0.txt` | ✅ 兼容（LGPL-2.0 §3 允许转换为 GPL-2.0 或任何更新版本；FSF 确认 LGPLv2.0/2.1 与 GPLv3 兼容） | **见下方静态 vs 动态专项分析**；另须附 Apache-2.0 HRTF 声明 |
| **SDL** | **zlib** | `libsdl-org/SDL/LICENSE.txt`（Copyright 1997-2026 Sam Lantinga） | ✅ 兼容 | 保留声明；不得歪曲来源；修改版须显著标注；不得删改源码分发中的声明 |
| **libffi**（JRE 内部） | **MIT** | `libffi/libffi/LICENSE`（Copyright 1996-2026 Anthony Green, Red Hat, Inc and others） | ✅ 兼容 | 保留版权与许可全文 |
| **freetype**（JRE 内部） | **FTL 或 GPL-2.0（双许可）** | `freetype.org/license.html` | ⚠️ **选 FTL 才兼容 GPL-3.0**：官网明确 "The FreeType License (FTL) ... is compatible with the GNU Public License (GPL) version 3, **but not with the GPL version 2**" | 本项目 GPL-3.0 应选 FTL；但 OpenJDK 8 内部组合可能选 GPLv2 条款并依赖 Assembly Exception，须按实际构建核实 |
| **Lucida TTF**（Pojav 资产内） | **专有（Bigelow & Holmes EULA）** | `lucidafonts.com/pages/eula`；OpenJDK JDK-8191522 邮件；`jre_override/lib/fonts` 实测 | ❌ **不兼容，禁止未授权再分发** | **必须剔除或取得书面授权**；不得随 JRE 或 IPA 分发 |

#### LGPL 组件（OpenAL Soft）静态 vs 动态链接的差异

依据 LGPL-2.0 原文（`gnu.net.cn/licenses/old-licenses/lgpl-2.0.html`）§3、§5、§6：

- **动态链接**：§6 允许把"使用该库的作品"与库链接后**按自己选择的条款分发**（须允许客户自行修改以供使用、允许逆向工程以调试此类修改），条件是：显著声明使用了该库并附 LGPL 全文；并满足 §6(a) 随附库完整对应源码 + 使用者的目标代码和/或源码以便重新链接，或 §6(b) **≥3 年书面要约（对象为"同一用户"，注意与 GPLv2 §3(b) 的"任何第三方"不同）**，或 §6(c) 同地点等价访问，或 §6(d) 验证用户已收到。动态链接下用户替换 `.dylib` 即可重链接，合规成本最低。
- **静态链接**：仍受 §6 约束，但因无独立 `.dylib` 可替换，**必须额外提供"使用该库的作品"的完整机器可读目标文件和/或源码**（即 `.o` / 可重链接目标文件 + 链接脚本），使用户能修改库并重新链接生成修改后的可执行文件；否则违反 §6(a)。这正是 T03 §5.2 "静态 + 可替换目标文件"方案的法理依据，但工程上须真实可复现，不能仅口头承诺。
- **对 T03 §5.2 "iOS 禁用动态库"的修正**：就**真机侧载**而言该表述不严谨——侧载 IPA 可内嵌动态库（本 JRE 资产自身即含 33 个 `.dylib`）；**App Store 审核**则有 Apple App Store Review Guideline 2.5.2 与 Apple Developer Program License Agreement §3.3.1(B) 对下载/安装/执行代码及 `dlopen` 加载远程动态库的严格限制。因此应区分「侧载真机（动态链接可行）」与「App Store（不得下载可执行代码）」两种分发场景，且**本项目为社区非官方侧载版，不应以"iOS 禁用动态库"作为唯一合规理由**。

### 2.6 明确的可执行结论

#### 2.6.1 本轮 M4/M5 是否可以在 IPA 内打包任何第三方二进制？

**明确结论：不可以。** 双重独立理由：

1. **产品/技术约束**：既定策略为「不随包塞 44MB JRE」，JRE 由用户在真机侧载环境按需获取；M4/M5 的 IPA 应保持零第三方二进制基线（当时 `THIRD_PARTY_NOTICES.md` 与 `Runtime/Vendor/README.md` 均记载"未引入任何第三方运行时依赖，未打包任何二进制"）。**※ v0.3.4 R1 变更（2026-12-26）：已按用户决定改为随 IPA 内置 JRE/渲染库，本条仅作当时法务记录保留，见 §6。**
2. **法务义务与风险**：打包即触发 (a) GPL-2.0-only/GPL-3.0 单一组合作品冲突（2.2）；(b) GPLv2 §1/§2/§3 全套声明与源码/3 年要约义务，而资产本身 0 声明文件、§3(c) 前提不成立（2.3）；(c) Lucida 专有字体侵权风险（2.3.4）；(d) 上游基线矛盾导致对应源码范围无法确定（2.4）。同时，当前 `THIRD_PARTY_NOTICES.md` 与 `Runtime/Vendor/JRE/*` 均为占位骨架，不满足"先登记、后合入"的硬性规则。
3. **延伸约束**：若 M4/M5 因渲染/音频需要引入任何 permissive 第三方库（如 GL4ES、SDL、MoltenVK），亦须先完成 `LICENSE` + `VERSION` + `SOURCE_URL` + `NOTICE` 四件套与登记表更新，并经合规检查，**不得"先塞后补"**。

#### 2.6.2 若未来真机阶段引入，必须补齐的合规文件与动作（清单化）

见第三节《合规清单表格》，按「引入前（Gate 1）→ 分发前（Gate 2）→ 持续（Gate 3）」三阶段执行，**任一 Gate 未通过不得合入或对外分发**。

#### 2.6.3 现有 `docs/THIRD_PARTY_NOTICES.md` 与 `Runtime/Vendor/JRE/*` 骨架应如何更新

| 文件 | 当前状态 | 合规更新建议（**本轮仅提出建议，不修改文件**） |
|---|---|---|
| `docs/THIRD_PARTY_NOTICES.md` | "未引入任何第三方依赖"模板态；登记表「预期 GPL-2.0+CPE」；合规说明仅一句"GPL 组件须随分发提供对应源码或获取途径" | ① **当前维持"未引入"事实陈述不变**（因确实未引入）；② 增加「T03 法务复核结论」段，明确 **JRE 不进 IPA、用户按需独立下载** 的分发边界；③ 修正登记表"预期许可证"为更精确的 `GPL-2.0-only WITH Classpath-exception-2.0` + `OpenJDK Assembly Exception` + `THIRD_PARTY_README`，并新增 Lucida 字体「禁止引入」红线与 MetalANGLE「BSD-3-Clause」、freetype「FTL（选 FTL 条款）」；④ 补充「GPL-2.0-only 与 GPL-3.0 兼容性判定与架构隔离要求」及「LGPL 静态链接需可重链接目标文件」条款；⑤ 补充「§3 源码等价访问 / 3 年书面要约」登记列；⑥ 保留"社区非官方版、与 FCL-Team 官方无关、保留 FCL-Team 署名"表述 |
| `Runtime/Vendor/JRE/README.md` | 占位骨架，写"优先选择带 Classpath Exception 的分支，避免链接专有代码时的许可冲突" | 将合规要点改为准确版本：**CPE 只覆盖带指定声明的类库文件、不覆盖 HotSpot `libjvm`；GPL-2.0-only 与 GPL-3.0 的冲突须靠架构隔离（独立程序/独立分发）或许可调整解决，而非依赖 CPE**；明确"禁止把 JRE 二进制合入 IPA"；列出引入前必办的 Lucida 剔除、来源基线核实、§3 要约/源码同地点提供 |
| `Runtime/Vendor/JRE/NOTICE` | 占位，"发行方 / 版权：待填" | 引入时按实测逐条登记：Oracle and/or its affiliates（GPLv2+CPE）、PojavLauncherTeam 及其补丁作者（如可考）、Corretto/Amazon（若基线确为 Corretto）、内嵌第三方库清单与各自版权、显式标注"本发行版为修改版"及改动日期、CPE 与 Assembly Exception 附带位置、3 年书面源码要约全文或源码同地点 URL；**当前保持占位，不得预填未经核实的信息** |
| `Runtime/Vendor/JRE/VERSION` | `PENDING` | 引入时填精确上游 commit / release tag / 资产 SHA-256 / 补丁集 commit；**当前不得改成 `jre8-99f3f8b`**，因来源基线尚未核实且本轮未引入 |
| `Runtime/Vendor/JRE/` 缺失文件 | 无 `LICENSE`、`SOURCE_URL`、`patches/` | 按 `Runtime/Vendor/README.md` 硬性规则补齐：`LICENSE`（GPLv2+CPE 全文）、`ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README`（等效）、`SOURCE_URL`（源码 + 可复现构建步骤 + 源码要约）、`patches/`（全部本地补丁）；另建议 `WRITTEN_OFFER.md`（§3(b) 要约正文）与 `SBOM`/清单 |

---

## 三、合规清单表格（Gate 1 / Gate 2 / Gate 3）

| Gate | # | 动作 / 交付物 | 适用对象 | 验收标准 | 负责方 | 状态 |
|---|---|---|---|---|---|---|
| **Gate 1：引入前（未过不得合入）** | 1.1 | 法务律师复核 GPL-2.0-only/HotSpot 与 GPL-3.0 启动器集成形态 | JRE ↔ 启动器 | 书面意见明确"独立程序/独立分发"或许可调整路径 | 主理人 + 律师 | ⬜ 待办 |
| | 1.2 | 核实 `jre8-99f3f8b` 实际构建基线（`openjdk-multiarch-jdk8u` vs `corretto/corretto-8`）与补丁集 | JRE | 取得构建日志/commit 证据，锁定精确上游 | 工程 + 合规 | ⬜ 待核实 |
| | 1.3 | **剔除 `lib/fonts/Lucida*.ttf` 8 个专有字体**（或取得 Bigelow & Holmes 书面授权） | JRE | 二进制清单内 0 个 Lucida TTF / 有书面授权文件 | 工程 | ⬜ 待办（红线） |
| | 1.4 | 清理 `libawt_headless.so` 等 Android 残留并核实内嵌第三方库版本（FreeType/libjpeg/lcms/zlib/libffi/CUPS） | JRE | 形成完整组件与版本清单 | 工程 | ⬜ 待办 |
| | 1.5 | 确认架构边界：JRE **不进 IPA**，进程/分发隔离，不以 JNI 把 `libjvm.dylib` 链入启动器 Mach-O | IPA / JRE | IPA 内 0 个第三方二进制；调用经独立进程/接口 | 架构 + 工程 | ⬜ 待办 |
| | 1.6 | 落实 LGPL 策略：OpenAL Soft 优先动态链接；若静态则提供可重链接目标文件 | OpenAL Soft | `.o` + 链接脚本可复现重链接 | 工程 | ⬜ 待办 |
| | 1.7 | 修正 T03 §5.1/§5.2 与 `THIRD_PARTY_NOTICES.md`、`Runtime/Vendor/JRE/*` 骨架（按 2.6.3） | 文档 | 四处文档表述一致、无"CPE 万能论"/"BSD-2.0"/"iOS 禁用动态库"误述 | 文档 + 合规 | ⬜ 待办 |
| **Gate 2：对外分发前（未过不得发布）** | 2.1 | 备齐法律文本：`LICENSE`（GPLv2+CPE 全文）、`ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README`、`NOTICE` | JRE 分发包 | 全部全文随包发布，无删改上游版权头 | 合规 | ⬜ 待办 |
| | 2.2 | 满足 GPLv2 §3：提供完整对应源码（含上游森林/commit、补丁、构建脚本、内嵌第三方库源码），**或**出具 ≥3 年、面向任何第三方、成本价的书面源码要约 | JRE 分发包 | 源码包与二进制**同一地点**可下载，或书面要约随附 | 合规 + 工程 | ⬜ 待办 |
| | 2.3 | 标明修改点与日期：逐条列出 iOS 补丁、覆盖文件、本项目改动 | `NOTICE` / 变更日志 | 与 §2(a) 一致，可追溯到具体文件 | 工程 | ⬜ 待办 |
| | 2.4 | 更新 `docs/THIRD_PARTY_NOTICES.md` 登记表（名称/版本/许可证/源码地址/修改点/目录）与 `VERSION`/`SOURCE_URL` | 全项目 | 与 `Runtime/Vendor/**` 四件套完全一致 | 文档 | ⬜ 待办 |
| | 2.5 | 逐项附齐其他 Vendor 许可全文：GL4ES(MIT)、MetalANGLE(BSD-3)、MoltenVK(Apache-2.0+NOTICE)、LWJGL3(BSD-3)、OpenAL Soft(LGPL-2.0+HRTF Apache-2.0)、SDL(zlib)、libffi(MIT)、freetype(FTL) | IPA / 分发包 | 每个实际引入组件均有 `LICENSE` + 声明 | 合规 | ⬜ 待办 |
| | 2.6 | 保留 FCL-Team 及所有上游署名，维持"社区非官方版、与 FCL-Team 官方无关"表述 | 全项目 | 无删改、无误导性"移植自某启动器"表述 | 主理人 | ⬜ 待办 |
| **Gate 3：持续** | 3.1 | 上游补丁/二进制更新时重跑 Gate 1–2，保存历史版本源码与要约记录 ≥3 年 | 全项目 | 版本可追溯、要约持续有效 | 合规 | ⬜ 待办 |
| | 3.2 | 商用或 App Store 上架前取得专业开源律师书面意见 | 全项目 | 签署的律师意见书 | 主理人 | ⬜ 待办 |

---

## 四、权威来源链接与访问日期

> 全部来源访问日期：**2026-12-25**（除个别标注外，均为一手官方文档/仓库/实测资产）。

### 4.1 OpenJDK 许可证与 CPE
| 来源 | URL | 用途 |
|---|---|---|
| OpenJDK 官方 GPLv2 + CPE 全文页 | https://openjdk.org/legal/gplv2+ce.html | GPLv2 全文、CPE 原文、Additional Information About Licensing |
| OpenJDK Designated Exception Modules | https://openjdk.org/legal/exception-modules-2007-05-08.html | Assembly Exception 中的指定例外模块定义 |
| OpenJDK 官方 GA 发布页（含许可声明与源码获取说明） | https://jdk.java.net/27/ ；https://jdk.java.net/archive/ | 官方构建 GPLv2+CPE 表述与源码 tag |
| Oracle《Source Code Offer for Open Source Components》（3 年书面要约范本） | https://docs.oracle.com/cd/E36133_01/en/821_1957_10/821_1957_10.pdf | 官方二进制的 3 年书面源码要约实践 |
| Oracle Java SE Licensing FAQ | https://www.oracle.com/technetwork/java/javase/overview/oracle-jdk-faqs.html | "Oracle OpenJDK releases ... GPLv2+CPE" |
| SPDX `GPL-2.0-with-classpath-exception`（已弃用，应使用 WITH 表达式） | https://spdx.org/licenses/GPL-2.0-with-classpath-exception.html | CPE 标准文本与 SPDX 表达 |
| GNU Classpath 许可页 / COPYING | https://www.gnu.org/software/classpath/license.html ；https://git.savannah.gnu.org/cgit/classpath.git/tree/COPYING | 对照：GNU Classpath 为 GPL-2.0-or-later + CPE |
| OpenJDK discuss 邮件列表：Volker Simonis 解读 CPE 覆盖范围 | https://mail.openjdk.org/archives/list/discuss@openjdk.org/message/XRBMGN6AFBVCARM5OFUWNBM6E77SZKI3 | "most of the HotSpot sources ... only covered by the GPL (without CPE)" |
| OpenJDK build-dev 邮件列表：GPL version 2 only 与 GPLv3 不兼容实例 | https://mail.openjdk.org/archives/list/build-dev@openjdk.org/message/JOYR47H6HKEGYWGV5G6KW5IFSHMDGCOF | 援引 FSF 名单确认 OpenJDK 为 GPLv2-only |
| OpenJDK ASSEMBLY_EXCEPTION（webrev 原文） | https://cr.openjdk.org/~iris/8166799/webrev/hotspot/ASSEMBLY_EXCEPTION.sdiff.html | GPL2-only + Assembly Exception 原文 |

### 4.2 FSF / 兼容性权威解释
| 来源 | URL | 用途 |
|---|---|---|
| GNU GPL FAQ `#v2v3Compatibility` 与 `#WhatIsCompatible` | https://www.gnu.org/licenses/gpl-faq.html#v2v3Compatibility | GPLv2 与 GPLv3 不兼容；独立程序聚合 |
| FSF《License Compatibility and Relicensing》（RMS） | https://www.gnu.org/licenses/license-compatibility.html | "This is why GPL version 2 is incompatible with GPL version 3" |
| FSF《For Clarity's Sake, Please Don't Say "Licensed under GNU GPL 2"!》 | https://www.gnu.org/licenses/identify-licenses-clearly.html | GPL-2.0-only vs GPL-2.0-or-later 与 SPDX 标识 |
| FSF《Various Licenses and Comments about Them》 | https://fsf.org/copyleft ；镜像 https://gnu.net.cn/licenses/license-list.en.html | GPLv2/GPLv3/LGPLv2.1/Apache-2.0 兼容性 |
| FSF GPLv3 讨论草案 FAQ（兼容矩阵） | https://gplv3.fsf.org/dd3-faq/ | "GPLv2 only" 并入 "GPLv3 or later" = NO |
| GNU GPL v3.0 §7 Additional Terms | https://www.gnu.org/licenses/gpl-3.0.html | 额外权限框架 |
| FSF《Opinion on Additional Terms》 | https://gplv3.fsf.org/additional-terms-dd2.html/ | §7 与 GPLv2+exception 的关系 |
| GNU GPL v2.0 全文与 GPLv2 FAQ（含下载二进制的等价源码访问、§3 要约） | https://openjdk.org/legal/gplv2+ce.html ；https://gnu.net.cn/licenses/old-licenses/gpl-2.0-faq.html | §1/§2/§3 义务 |
| Debian《License Information for CD vendors》 | https://salsa.debian.org/webmaster-team/webwml/-/blob/7e479776eb4a10b9a0f5c54e861e9fe2b9ea4e26/english/CD/vendors/legal.wml | "仅指向第三方 FTP/仓库不够"、3 年要约解释 |
| GNU LGPL 2.0 全文（§3、§5、§6） | https://gnu.net.cn/licenses/old-licenses/lgpl-2.0.html | LGPL 转 GPL 与静态/动态链接义务 |
| GCC 邮件列表：RMS 同意的 Classpath/LibGCJ 例外澄清 | https://gcc.gnu.org/legacy-ml/java/2002-01/msg00105.html | 例外不免除被链接独立模块自身许可证义务 |

### 4.3 Pojav 构建仓库与实测资产
| 来源 | URL | 用途 |
|---|---|---|
| 构建脚本仓库（README / 文件树 / 无 LICENSE） | https://github.com/PojavLauncherTeam/android-openjdk-build-multiarch | 构建来源、补丁、无顶层许可 |
| `clonejdk.sh` / `buildjdk.sh` / `ci_build_global.sh` / `tarjdk.sh` / `getlibs.sh` / `jre_override` | https://github.com/PojavLauncherTeam/android-openjdk-build-multiarch/blob/buildjre8/clonejdk.sh （其余同目录） | 上游克隆、iOS 补丁、外部依赖、字体覆盖 |
| Release tag `jre8-99f3f8b`（"JRE8 for sandboxed iOS"） | https://github.com/PojavLauncherTeam/android-openjdk-build-multiarch/releases/tag/jre8-99f3f8b | Zero/Half-JIT 上游 commit 说明 |
| 实测资产下载与校验 | https://github.com/PojavLauncherTeam/android-openjdk-build-multiarch/releases/download/jre8-99f3f8b/jre8-zero-aarch64-ios.tar.xz | 43,884,960 B；SHA-256 `d1ab7ea3...a72559`；132 条目；0 声明文件 |
| 上游 fork `openjdk-multiarch-jdk8u@99f3f8b`（LICENSE / ASSEMBLY_EXCEPTION / THIRD_PARTY_README / 源码头） | https://github.com/PojavLauncherTeam/openjdk-multiarch-jdk8u/tree/99f3f8bf37150677058ab00b76f9b17a1ab23a70 | 实际源码许可、GPL-2.0-only 文件头、CPE 指定声明 |
| PojavLauncher 自身许可与依赖清单 | https://github.com/PojavLauncherTeam/PojavLauncher/blob/v3_openjdk/LICENSE ；README.md | 行业实践参考（LGPLv3 + OpenJDK GPLv2+CPE） |
| Lucida 字体 EULA / OpenJDK 不含 Lucida 的证据 | https://lucidafonts.com/pages/eula ；https://mail.openjdk.java.net/pipermail/build-dev/2018-May/022106.html | 专有字体禁用/移除依据 |

### 4.4 下游组件一手许可
| 组件 | URL |
|---|---|
| GL4ES | https://github.com/ptitSeb/gl4es/blob/master/LICENSE |
| MetalANGLE | https://github.com/kakashidinho/metalangle/blob/master/LICENSE |
| MoltenVK | https://github.com/KhronosGroup/MoltenVK/blob/main/LICENSE |
| LWJGL3 | https://github.com/LWJGL/lwjgl3/blob/master/LICENSE.md |
| OpenAL Soft | https://github.com/kcat/openal-soft/blob/master/README.md ；`COPYING` ；`LICENSE.Apache-2.0.txt` |
| SDL | https://github.com/libsdl-org/SDL/blob/main/LICENSE.txt |
| libffi | https://github.com/libffi/libffi/blob/master/LICENSE |
| FreeType | https://freetype.org/license.html |
| Eclipse OpenJ9（备选路径 C 参考） | https://github.com/eclipse-openj9/openj9/blob/main/LICENSE |
| Apple App Store Review Guideline 2.5.2 / DPLA §3.3.1(B) | https://developer.apple.com/app-store/review/guidelines/ |

---

## 五、诚实边界与需主理人注意的待核实项

1. **本报告非正式法律意见**。以上结论基于 FSF、OpenJDK、Debian、上游仓库与实测资产的一手资料，不构成对具体法域（含中国、美国、欧盟）下版权法适用性的正式判断；**商用、上架、对外发布或引入 JRE 二进制之前，必须咨询专业开源律师**。
2. **未在真实设备上验证运行行为**。本轮仅做合规研究与静态资产核验，未执行 JRE 侧载、JNI 集成或性能/稳定性测试；"独立程序"架构能否在 iOS 侧载下满足功能需求需工程实测。
3. **需主理人特别关注的待核实项（按优先级）**：
   - 🔴 **Lucida 专有字体**：资产内 8 个 Lucida TTF，必须剔除或取得书面授权，否则构成独立版权风险；
   - 🔴 **发布资产真实上游基线矛盾**：Release notes 指向 `openjdk-multiarch-jdk8u@99f3f8b`，当前 iOS CI 克隆 `corretto/corretto-8`，须取得构建日志锁定完整对应源码范围；
   - 🔴 **GPL-2.0-only/HotSpot 与 GPL-3.0 集成形态**：须律师结合最终进程/链接架构给出书面意见；
   - 🟡 **Half-JIT 资产**（`jre8-halfjit-aarch64-ios.tar.xz`，44,683,860 B）未纳入本轮实测，若未来考虑须单独复核；
   - 🟡 **内嵌第三方库清单与精确版本**：FreeType（FTL vs GPLv2 选择）、libjpeg、LittleCMS、zlib、libffi、CUPS 等需从二进制/构建日志逐项确认；
   - 🟡 **T03 文档已有误述需更正**：MetalANGLE 实为 BSD-3-Clause（非 BSD-2.0）、"iOS 禁用动态库"对侧载不准确、"CPE 使静态 libjvm 与 GPL-3.0 兼容"过于乐观。
4. **本轮严格未触碰**：任何源码、版本号、`Runtime/Vendor/**` 骨架文件、Android 仓库与 Git 提交；仅新增本报告文件 `docs/legal-openjdk-review.md`。

---

## 六、v0.3.4 R1 变更记录（2026-12-26）

> 本节为**事后变更记录**，不改动上文第三节 Gate 判定与第五节结论；上文结论仍然有效，仅 Gate 1.5 一项被下述产品决定覆盖。

### 6.1 事实变更：JRE 与渲染器已随 IPA 内置

按**用户的明确决定**（2026-12-26：「JRE 与渲染器全部内置」），v0.3.4 R1 起 IPA 内**已内置**以下 12 项第三方运行时资产（此前为「不打包任何第三方二进制」）：

| 类别 | 数量 | 版本 | 落点 |
|---|---:|---|---|
| OpenJDK 派生 JRE | 4 | 8u472 / 17.0.20 / 21.0.8 / 25.0.4（来源 `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108`，逐项固定 SHA-256） | `Runtime/java_runtimes/java-{8,17,21,25}-openjdk/` |
| LWJGL | 3 | 3.3.3 / 3.3.6 / 3.4.1（jar + iOS natives） | `Runtime/lwjgl/<ver>/` |
| 渲染库 | 5 | GL4ES 1.1.4、MetalANGLE (fork)、MoltenVK（Amethyst snapshot `f98c413`）、Mesa OSMesa/Zink、virglrenderer | `Runtime/renderers/` |

配套改动：`.github/workflows/build-ios.yml`（固定 SHA-256 下载校验 + 解压 + Lucida 强制剔除 + 许可文本落盘 + `runtime-manifest.json` 生成 + 打包后校验：`JAVA_VERSION` / `libjvm` / `libjli` / jar 与 natives / 渲染器文件 / arm64 / 无 Lucida / `ldid -S`）、`Runtime/EmbeddedRuntimeInventory.swift`（12 项静态清单与只读清点）、`docs/RUNTIME_ASSETS.md`（本文件同批新增）、`FCL-CE.entitlements`（新增 `com.apple.developer.kernel.extended-virtual-addressing`、`com.apple.developer.kernel.increased-memory-limit`）、`App/Info.plist`（0.3.4 / 36）、自检断言 +4（合计 175）。

### 6.2 Gate 1.5 被覆盖（本节唯一被改判的 Gate 项）

- **Gate 1.5「JRE 不进 IPA（最高优先级红线）」→ 已被用户决定覆盖**。即：内置 JRE 是**产品层面的明确选择**，取代了第三节中以「架构隔离 / 独立程序 / 独立分发」规避 GPL-2.0-only 冲突的技术路径。
- **覆盖 ≠ 合规放行**：本条记录只是如实记载「谁在什么时候做了什么决定」，**不构成任何法律结论**。上文第 2.2 节「GPL-2.0-only 与 GPL-3.0 严格不兼容、CPE 不能自动消解」的结论**依然成立且现在被直接触发**。
- 连带后果：由于 IPA 内已含 JRE 二进制，**GPLv2 §1/§2/§3 全套分发义务现在已被实际触发**——包括随附许可全文（已落盘 `Runtime/licenses/`）、标注修改点与日期、提供完整对应源码**或**「≥3 年、面向任何第三方、成本价的书面源码要约」、网络下载须在**同一地点**提供源码等价访问。**目前仅完成许可文本落盘，源码/要约尚未落实。**第三方构建的分发义务仍不能靠指向其 GitHub 仓库免除。

### 6.3 Gate 1–3 其余项仍待办（风险未消除）

| Gate | 状态 | 待办要点 |
|---|---|---|
| Gate 1.5（JRE 不进 IPA） | **被用户决定覆盖** | 记录在案；不再作为技术约束执行 |
| Gate 1 其余项 | **仍待办** | 律师对 GPL-2.0-only/HotSpot 与 GPL-3.0 集成形态出具书面意见；锁定 4 套 JRE 的完整对应源码基线（上游森林 commit / 补丁集 / 构建脚本，「`jre-runtimes-20261108`」的构建来源尚未核实）；逐文件核实渲染库许可（Mesa 多许可、FreeType 是否走 FTL、`libopenal.dylib` 的 LGPL 版本）；清理 Android 残留产物；LGPL 策略落文 |
| Gate 2（对外分发前） | **仍待办** | GPLv2 §3 源码等价访问或 ≥3 年书面要约；标明修改点与日期；补齐 `THIRD_PARTY_README` / MoltenVK `NOTICE`；更新登记表；保留署名 |
| Gate 3（持续） | **仍待办** | 上游更新后重跑 Gate 1–2；历史源码与要约保存 ≥3 年；商用/上架前取得律师书面意见 |
| Lucida 专有字体（第 4 条红线） | **R1 已技术处置，仍须复核** | CI 在打包前 `find -delete` 全部 `Lucida*.ttf`，打包后再校验数量为 0、残留即中止构建；但仍须在一个真实构建产物上确认删除后字体回退行为可接受，并保留删除证据 |

### 6.4 分发范围

- 本产物**仅侧载**（TrollStore / AltStore，ad-hoc 签名 + `get-task-allow`），不进 App Store；App Store 侧另有 Review Guideline 2.5.2 与 DPLA §3.3.1(B) 的独立障碍，与本次决定无关。
- **结论**：v0.3.4 R1 把「不打包」变成了「打包」，把「潜在义务」变成了「已触发义务」。**风险未消除，反而更实在**；对外发布/商用前必须完成 Gate 2 并取得专业开源律师的书面意见。同时功能侧也未接通：R1 只完成打包，JLI 启动、图形桥、输入桥均未接通，本版不能进游戏、未真机验证（详见 `docs/RUNTIME_ASSETS.md` §6）。

---

## 七、v0.3.6 R2.2 变更记录（2026-12-27）

> 本节为**事后变更记录**，仅在文末追加，不改动上文第三节 Gate 判定、第五节结论与第六节 R2.1/R1 记录；上述结论**全部继续有效**，风险未消除。

### 7.1 第一方 JNI 桥为原创代码，未新增第三方二进制

- 新增 `Tools/graphics-bridge/**`（`src/fclce_bridge.m`、`src/fclce_graphics.m`、`include/fclce_bridge.h` + `java/fclce/bridge/{NativeBridge,InputSink,GraphicsBridgeProbe}.java`）为**本项目原创**的 Objective-C / C / Java 8 源码，随仓库以 GPL-3.0 分发；编译产物 `Runtime/bridge/libfclcebridge.dylib` 由 CI 从上述源码构建，**不是第三方二进制**，不新增第三方资产条目。
- 该桥**只做**：7 个内置图形库的只读 `dlopen`/`dlsym`/`dlclose` 探测、EGL 初始化探测（`eglGetDisplay` / `eglGetPlatformDisplayEXT` → `eglInitialize` → `eglQueryString` → `eglTerminate`）、JNI 输入事件回环（`fclce/bridge/InputSink`）。**不做**：不创建游戏表面、不创建 GL/EGL 上下文用于渲染、不绑定 `UIView`/`CAMetalLayer`、不注入/不启动游戏。

### 7.2 构建期使用 OpenJDK 8u JNI 头文件（仅编译期，不进 IPA）

- 为使第一方 ObjC 桥在编译期获得与 HotSpot 一致性更高的 JNI 类型定义，`Tools/graphics-bridge/include/` 引入上游 **OpenJDK 8u** 的 `jni.h` 与 `jni_md.h`（原样保留版权头），许可为 **GPL-2.0-only + Classpath-exception-2.0**（CPE 仍只覆盖源文件头含指定声明的类库文件，不覆盖 HotSpot 核心——与第 2.2 节结论一致，本次引入并不改变该边界）。
- 该两个头文件**仅用于编译期**，**不随 IPA 分发**（不进入 App bundle，CI 打包后校验不包含它们）；来源 URL、许可与「仅编译期」声明见 `Tools/graphics-bridge/include/PROVENANCE.md`，并已在 `docs/THIRD_PARTY_NOTICES.md` 新增「构建期使用的 OpenJDK JNI 头文件（不进 IPA）」条目登记。
- 仅复制头文件不构成对 OpenJDK 源码的本地修改，本项目未修改 `jni.h` / `jni_md.h` 任何字节（SHA-256 可复算）。

### 7.3 既有 12 项内置资产与其义务未变

- v0.3.4 R1 起随 IPA 内置的 **12 项**第三方资产（4 套 JRE + 3 套 LWJGL + 5 类渲染库）的版本、来源 URL、落点与固定 SHA-256 **本轮未变**；`docs/RUNTIME_ASSETS.md` 的清单与校验口径除新增第一方桥条目外未改动第三方项。
- **GPLv2 §1/§2/§3 义务仍已被触发、仍未落实**（源码/要约未提供）；Gate 1 其余项、Gate 2、Gate 3 状态**与第六节一致，未推进**；律师书面意见**仍未取得**；Lucida 专有字体 CI 强制剔除与打包后 0 残留校验**继续生效**。

### 7.4 新增的技术事实（不构成法律结论）

- 内置 LWJGL 3.3.3/3.3.6/3.4.1 的 natives 中，`libglfw*`、`libopenal`、`libfreetype`、`libspirv-cross`（以及 3.3.3/3.3.6 的 `libshaderc`）经 Mach-O `LC_BUILD_VERSION` 判定为 **macOS 构建，iOS 不可加载**；R2.2 在自检页与 `docs/RUNTIME_ASSETS.md` §2.4 如实标注（`GraphicsBridge.swift` 的 `LwjglNativePlatformStatus`）。即内置资产中相当一部分**在 iOS 上无法被加载**，这既不是合规放行，也不是「图形链路可用」的证据。
- 第三方库（GL4ES / MetalANGLE / OSMesa）之间存在 `@rpath/libEGL`、`@rpath/libGLESv2`、`@rpath/libglapi.0.dylib`、`@loader_path/libMoltenVK.dylib` 等加载依赖；R2.2 **未改动任何第三方库二进制**，而是在 App 主二进制新增 `LC_RPATH @executable_path/Runtime/renderers`（`project.yml` 的 `OTHER_LDFLAGS`，CI 打包后以 `otool -l` 校验）。若后续决定改动第三方库的 install name / 依赖，须重新评估对应许可与修改点公开义务（GPLv2 §1/§2）。
- **功能侧结论不变**：R2.2 只把「图形桥只读探测 / EGL 初始化自检 / JVM 内 native→Java 输入回环自检（Swift 侧推送本轮未启用）」接入用户触发的自检代码路径，**未真机验证**；游戏启动、游戏表面、GL 上下文、渲染到画面、输入注入到游戏均**未接通**，**本版仍不能进游戏**。
