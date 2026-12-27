# JRE（规范骨架；二进制由 CI 注入 IPA 的 `Runtime/`）

arm64 / arm64e 开源 Java 运行时（OpenJDK 派生），用于承载 Minecraft Java 版字节码。

> **当前状态（v0.3.4 R1 起）**：**本目录仍只有规范骨架，无任何二进制、源码或补丁**；但 **JRE 二进制已随 IPA 内置**——由 CI 按固定 SHA-256 从 `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108` 下载 4 套 JRE（8u472 / 17.0.20 / 21.0.8 / 25.0.4），注入 `FCL-CE.app/Runtime/java_runtimes/java-{8,17,21,25}-openjdk/`（见 `docs/RUNTIME_ASSETS.md`）。**仓库不存二进制。**
>
> 历史约束说明：`docs/legal-openjdk-review.md` §2.6.1 曾给出「禁止把 JRE 二进制合入 IPA」的结论、产品约束曾是「不随包塞 44MB JRE，JRE 由用户在真机侧载环境按需独立下载」。**2026-12-26 用户明确选择「JRE 与渲染器全部内置」，覆盖了该 Gate 1.5 约束**，因此上述历史约束不再作为当前执行口径（保留为语境记录）。**但这不是合规放行**：GPL-2.0-only 与 GPL-3.0 的兼容风险、GPLv2 §1/§2/§3 义务均未消除（见下文合规要点）。
>
> **功能侧仍不可用**：v0.3.5 R2.1 起内置 JRE 已进入 JNI/JLI 自检代码路径（`JliLauncher` 会 `dlopen` 包内 `libjli.dylib` 并 `JLI_Launch` 最小主类 `fclce.Bootstrap`；`JvmLauncher` 使用内置部署计划），但**未真机验证**（真机需侧载并开启 JIT/TX，模拟器/无 JIT 会失败）；**v0.3.6 R2.2 起同一 `JLI_Launch` 链路新增图形桥模式（主类 `fclce.bridge.GraphicsBridgeProbe` → 只读 `dlopen` 内置 7 个图形库并做 `eglInitialize` 探测 + JVM 内 `nativeInputSelfTest` 输入回环自检；Swift 侧推送接口已导出但本轮未启用（JLI 返回前 JVM 已销毁），未真机验证）**；游戏启动、游戏表面/GL 上下文、图形转译到可渲染、输入注入到游戏均未接通，本版**仍不能进游戏**。
>
> **R2.2 提示**：内置 LWJGL natives 中 `libglfw*` / `libopenal` / `libfreetype` / `libspirv-cross`（以及 3.3.3/3.3.6 的 `libshaderc`）为 **macOS 构建，iOS 不可加载**（由 `GraphicsBridge.swift` 读 Mach-O `LC_BUILD_VERSION` 判定并在自检页明示），因此内置资产不等于「可在 iOS 上运行的 GLFW/音频链路」。详见 `docs/RUNTIME_ASSETS.md` §2.4。

## 引入时必办清单

> **R1 已内置，但以下 6 项均未完成**（`VERSION` 仍 `PENDING`、`NOTICE` 仍占位、`LICENSE`/`SOURCE_URL` 未落本目录、`patches/` 与修改点清单未建）；随包已落盘的只是通用许可文本副本（`Runtime/licenses/`，来源 `docs/runtime-assets/`），不等于本清单已履行。

1. 在 `VERSION` 填入经核实的精确版本与 commit hash（来源基线未核实前保持 `PENDING`）。
2. 在 `NOTICE` 写明发行方版权、许可证类型、本地补丁与构建脚本位置（当前保持占位，不得预填未核实信息）。
3. 将上游完整 `LICENSE`（GPLv2+CPE 全文）、`ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README` 原文放入本目录（当前 `Runtime/licenses/` 已有 GPLv2 全文与 `ASSEMBLY_EXCEPTION` 副本，**`THIRD_PARTY_README` 仍缺**）。
4. 在 `SOURCE_URL` 记录源码地址与可复现的构建步骤；落实 GPLv2 §3「同地点完整对应源码」**或**「≥3 年、面向任何第三方、成本价的书面源码要约」（`WRITTEN_OFFER.md`），且不得仅以指向第三方 GitHub 仓库免除义务。
5. 补齐 `patches/`（全部本地补丁）与逐条修改点/日期清单。
6. 同步更新 `docs/THIRD_PARTY_NOTICES.md` 的组件登记表（R1 已登记 12 项内置资产，但基线/源码/要约列仍为待办）。

## 合规要点（按 2026-12-25 法务复核更正）

- **CPE 的准确边界**：`Classpath-exception-2.0` **只覆盖源文件头含 Oracle 指定声明的类库文件**，**不覆盖 HotSpot VM（`libjvm.dylib` 核心）**——后者为 **GPL-2.0-only 且不带 CPE**。因此「优先选择带 CPE 的分支即可避免许可冲突」的表述**不成立**。
- **GPL-2.0-only 与 GPL-3.0 冲突**：两者严格不兼容，CPE 不能自动消解，也不能把 "only" 升级为 "or later"。若 JRE 与启动器构成单一组合作品并以 GPL-3.0 分发，在律师复核前不得认定合法。历史合规路径是**架构隔离**（独立程序 / 独立分发、JRE 不进 IPA）或**许可调整**（全体权利人同意改为 GPL-2.0-or-later / 替换 JVM），而非依赖 CPE；其中「JRE 不进 IPA」这条**已被 2026-12-26 用户决定覆盖（R1 起 JRE 随 IPA 内置）**，因此**现在只剩「许可调整」或「取得专业开源律师书面意见」两条路**，且 GPLv2 §1/§2/§3 的分发义务已被实际触发。
- **Lucida 专有字体（红线，必须剔除）**：实测上游 iOS JRE 资产内含 8 个 `lib/fonts/Lucida*.ttf`，来自 `jre_override/lib/fonts`、非 OpenJDK 上游；Bigelow & Holmes EULA 禁止未经书面许可再分发或嵌入移动 App（含 iOS），必须剔除或取得书面授权。**R1 处置：CI 在打包前 `find -type f -iname 'Lucida*.ttf' -delete`，打包后复查数量必须为 0（残留即中止构建）**；删字体后的字体回退行为仍待真机确认。
- **来源基线核实**：历史资产（`jre8-99f3f8b`）的 Release notes 指向 `openjdk-multiarch-jdk8u@99f3f8b`，而 `buildjre8` 的 iOS CI 克隆 `corretto/corretto-8`。**R1 实际使用的 4 套 JRE 来自 `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108`（逐项固定 SHA-256 已登记），其构建来源与完整对应源码范围同样尚未核实**；锁定前不得预填任何 commit。
- **内嵌第三方库**：逐项核实 FreeType（须选 FTL 条款才兼容 GPL-3.0）、libjpeg、LittleCMS、zlib、libffi（MIT）、CUPS 等精确版本与许可文本，并清理残留 Android ELF `libawt_headless.so`。
- **§3 源码等价访问**：若由本项目服务器/Release 提供下载即构成分发，须满足 GPLv2 §1/§2/§3 与网络下载同地点源码等价访问；第三方构建的分发义务不能靠指向其 GitHub 免除。
- 任何本地修改都必须公开源码并保留上游署名。
- 本目录属 `Runtime/Vendor/**`，`Features/**` 与 `Core/**` 禁止直接引用。
