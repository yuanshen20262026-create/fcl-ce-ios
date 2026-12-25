# JRE（占位骨架，未集成）

arm64 / arm64e 开源 Java 运行时（OpenJDK 派生），用于承载 Minecraft Java 版字节码。

> **当前状态：未集成。** 本目录只有规范骨架，无任何二进制、源码或补丁。
> **禁止把 JRE 二进制合入 IPA**（`docs/legal-openjdk-review.md` §2.6.1 明确否定结论）：
> 产品约束为「不随包塞 44MB JRE」，JRE 由用户在真机侧载环境按需独立下载，
> 启动器与 JRE 保持独立程序 / 独立分发；本轮 M4/M5 不引入任何第三方二进制。
> 在真机 spike 与法务 Gate 1–3 全部通过之前，不得把任何 JRE 产物合入本目录。

## 引入时必办清单

1. 在 `VERSION` 填入经核实的精确版本与 commit hash（来源基线未核实前保持 `PENDING`）。
2. 在 `NOTICE` 写明发行方版权、许可证类型、本地补丁与构建脚本位置（当前保持占位，不得预填未核实信息）。
3. 将上游完整 `LICENSE`（GPLv2+CPE 全文）、`ASSEMBLY_EXCEPTION`、`THIRD_PARTY_README` 原文放入本目录。
4. 在 `SOURCE_URL` 记录源码地址与可复现的构建步骤；落实 GPLv2 §3「同地点完整对应源码」**或**「≥3 年、面向任何第三方、成本价的书面源码要约」（`WRITTEN_OFFER.md`），且不得仅以指向第三方 GitHub 仓库免除义务。
5. 补齐 `patches/`（全部本地补丁）与逐条修改点/日期清单。
6. 同步更新 `docs/THIRD_PARTY_NOTICES.md` 的组件登记表。

## 合规要点（按 2026-12-25 法务复核更正）

- **CPE 的准确边界**：`Classpath-exception-2.0` **只覆盖源文件头含 Oracle 指定声明的类库文件**，**不覆盖 HotSpot VM（`libjvm.dylib` 核心）**——后者为 **GPL-2.0-only 且不带 CPE**。因此「优先选择带 CPE 的分支即可避免许可冲突」的表述**不成立**。
- **GPL-2.0-only 与 GPL-3.0 冲突**：两者严格不兼容，CPE 不能自动消解，也不能把 "only" 升级为 "or later"。若 JRE 与启动器构成单一组合作品并以 GPL-3.0 分发，在律师复核前不得认定合法；须靠**架构隔离（独立程序 / 独立分发，JRE 不进 IPA、不以 JNI 把 libjvm 链入启动器 Mach-O）**或**许可调整**（全体权利人同意改为 GPL-2.0-or-later / 替换 JVM）解决，而非依赖 CPE。
- **Lucida 专有字体（红线，必须剔除）**：实测 `jre8-zero-aarch64-ios.tar.xz` 内含 8 个 `lib/fonts/Lucida*.ttf`，来自 `jre_override/lib/fonts`、非 OpenJDK 上游；Bigelow & Holmes EULA 禁止未经书面许可再分发或嵌入移动 App（含 iOS），必须剔除或取得书面授权。
- **来源基线核实**：Release notes 指向 `openjdk-multiarch-jdk8u@99f3f8b`，但 `buildjre8` 的 iOS CI 克隆 `corretto/corretto-8`；取得构建日志锁定精确上游与补丁集前，不得预填 `jre8-99f3f8b`。
- **内嵌第三方库**：逐项核实 FreeType（须选 FTL 条款才兼容 GPL-3.0）、libjpeg、LittleCMS、zlib、libffi（MIT）、CUPS 等精确版本与许可文本，并清理残留 Android ELF `libawt_headless.so`。
- **§3 源码等价访问**：若由本项目服务器/Release 提供下载即构成分发，须满足 GPLv2 §1/§2/§3 与网络下载同地点源码等价访问；第三方构建的分发义务不能靠指向其 GitHub 免除。
- 任何本地修改都必须公开源码并保留上游署名。
- 本目录属 `Runtime/Vendor/**`，`Features/**` 与 `Core/**` 禁止直接引用。
