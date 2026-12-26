# 内置运行时资产清单（RUNTIME_ASSETS）

| 项目 | 内容 |
|---|---|
| 版本 | v0.3.5 R2.1（对应 IPA `0.3.5` / 构建 `37`；内置资产清单自 v0.3.4 R1 起未变） |
| 日期 | 2026-12-26 |
| 适用范围 | 随 IPA 内置到 `FCL-CE.app/Runtime/` 的 12 项第三方运行时资产（4 JRE + 3 LWJGL + 5 渲染器组件） |
| 事实来源 | `.github/workflows/build-ios.yml`（下载/解压/清理/manifest/打包后校验）与 `Runtime/EmbeddedRuntimeInventory.swift`（静态清单与只读清点）；本文件与该两处一致，**不含任何臆造值** |
| 二进制托管 | 仓库不存二进制。全部资产由 CI 按固定 URL + 固定 SHA-256 下载、校验、解压后注入 IPA |

> **一句话结论**：R1 把运行时资产按固定校验值打进 IPA；v0.3.5 R2.1 起**内置 JRE 已进入可执行的 JNI/JLI 自检链路**（用户触发自检才会 `dlopen` 内置 `libjli`/`libjvm`，含最小主类 `fclce.Bootstrap`，单进程一次，**未真机验证**：模拟器/无 JIT 会失败，真机需侧载并开启 JIT/TX）。但**游戏启动、图形转译桥、输入注入桥、真实 `.minecraft` 安装仍未接通**——本版**不能进游戏**，也**未在任何真机验证**。

---

## 1. 许可文本落点

随包落盘的许可/声明文本来自仓库 `docs/runtime-assets/`（8 个文件），CI 整体拷入 `Runtime/licenses/`，另外再拷 `docs/THIRD_PARTY_NOTICES.md` 与本文件：

| 文件（`Runtime/licenses/`） | 覆盖资产 |
|---|---|
| `GPLv2-OpenJDK.txt` | JRE ×4（OpenJDK GPLv2 全文） |
| `ASSEMBLY_EXCEPTION.txt` | JRE ×4（OpenJDK Assembly Exception） |
| `FTL.txt` | JRE ×4 内嵌 FreeType（按 FTL 才与 GPL-3.0 兼容，待逐项核实实际构建选择） |
| `LWJGL-BSD-3-Clause.txt` | LWJGL ×3（jar + natives，含 `libopenal.dylib` / `libglfw.dylib`） |
| `GL4ES-MIT.txt` | GL4ES |
| `MetalANGLE-BSD-3-Clause.txt` | MetalANGLE（`libEGL` / `libGLESv2` framework） |
| `Apache-2.0.txt` | MoltenVK |
| `LGPL-2.0.txt` | LGPL-2.0 全文，随包落盘备查（LWJGL natives 的 `libopenal.dylib` 等 LGPL 依赖的精确版本与许可文本仍待逐项核实） |
| `THIRD_PARTY_NOTICES.md` | 全部 12 项 + 未内置组件的登记表 |
| `RUNTIME_ASSETS.md` | 本文件 |

> 许可文本清单以仓库 `docs/runtime-assets/` 的实际文件为准（当前 8 个）。Mesa（OSMesa / Zink / virglrenderer）实际含多许可文件，本表按上游打包方（Amethyst-iOS）声明登记为 MIT，**逐文件许可核实仍是 Gate 1 待办项**（见 §7）。

---

## 2. 12 项资产清单

统一上游地址前缀（CI 中 `RELEASE_BASE`）：
`https://github.com/Witch-Launcher/JDK-Java_iOS/releases/download/jre-runtimes-20261108/`

渲染库地址前缀（CI 中 `RENDERER_BASE`，固定 commit `f98c4133c72d39e06ceac42b57cc4477c52105fc`）：
`https://raw.githubusercontent.com/AngelAuraMC/Amethyst-iOS/f98c4133c72d39e06ceac42b57cc4477c52105fc/Natives/resources/Frameworks/`

### 2.1 JRE（4 项）

| id | 版本（`release` / JAVA_VERSION） | 来源 URL（`RELEASE_BASE` 之后） | 固定 SHA-256 | 许可证 | IPA 内落点 |
|---|---|---|---|---|---|
| `jre8` | 8u472（`JAVA_VERSION="1.8.0_472"`） | `jre8-ios-aarch64.tar.xz` | `0fae0b3a231346ed5bd846a480cfbe3fe41fb614216275098a1239d95581e34c` | GPL-2.0-only + Classpath Exception | `Runtime/java_runtimes/java-8-openjdk/` |
| `jre17` | 17.0.20 | `jre17-ios-aarch64.tar.xz` | `83e996e5ba057fee5895309b353f06d60f415834b63a2598f2f981e84432b7f0` | GPL-2.0-only + Classpath Exception | `Runtime/java_runtimes/java-17-openjdk/` |
| `jre21` | 21.0.8 | `jre21-ios-aarch64.tar.xz` | `6fdcde7dd0b86076fb19f2e95f6638413659478246a2a41880e110445bf8df83` | GPL-2.0-only + Classpath Exception | `Runtime/java_runtimes/java-21-openjdk/` |
| `jre25` | 25.0.4 | `jre25-ios-aarch64.tar.xz` | `7abb374cd1c2c32d92daf0ac4bd2b87825663f9f2802543de227e6c4aa6dbdf7` | GPL-2.0-only + Classpath Exception | `Runtime/java_runtimes/java-25-openjdk/` |

解压约定：tar 归档顶层直接是 `conf/`、`lib/`、`release`，整体解到 `Runtime/java_runtimes/java-<主版本>-openjdk/`。关键文件：`lib/server/libjvm.dylib`；`libjli` 在 jre8 为 `lib/jli/libjli.dylib`，在 jre17/21/25 为 `lib/libjli.dylib`（与 `PortingSelfCheck` 断言 13.3 一致）。

### 2.2 LWJGL（3 项）

| id | 版本 | 来源 URL（`RELEASE_BASE` 之后） | 固定 SHA-256 | 许可证 | IPA 内落点 |
|---|---|---|---|---|---|
| `lwjgl333` | 3.3.3 | jar：`lwjgl-3.3.3.jar`<br>natives：`lwjgl33-natives.tar.xz` | jar：`ab3e13e25892037fcf98364c58b97fd8b6cade66e19d4c9ad3cee69f1180e460`<br>natives：`4d7cf72e0bba34b8dc0bf0b1ceaf603347c52841b6e6fa092b663c3ecc80e57d` | BSD-3-Clause | `Runtime/lwjgl/3.3.3/` |
| `lwjgl336` | 3.3.6 | jar：`lwjgl-3.3.6.jar`<br>natives：`lwjgl36-natives.tar.xz` | jar：`cbd9acee8b8c74425577b962239467725b948144aba27e84b96e689362e111ad`<br>natives：`54e08a4593f3e9ca98903b653fc602c304564235ad811559bbe6e74ffe7a78df` | BSD-3-Clause | `Runtime/lwjgl/3.3.6/` |
| `lwjgl341` | 3.4.1 | jar：`lwjgl-3.4.1.jar`<br>natives：`lwjgl41-natives.tar.xz` | jar：`b99ebbeab70e92024c5db1a861bebf44d9d29895bd0d0b24bb82839ce4e7b410`<br>natives：`32630a702140696271e588827dd233ca9c9bff8f1adc2b236ea587b1a150e7a0` | BSD-3-Clause | `Runtime/lwjgl/3.4.1/` |

解压约定：natives 归档先解到临时目录，再把其中**所有 `.dylib` 平铺**到 `Runtime/lwjgl/<ver>/natives/`（不假设归档内层级）。打包后校验要求这 4 个文件存在：`liblwjgl.dylib`、`libglfw.dylib`、`liblwjgl_opengl.dylib`、`libopenal.dylib`。

### 2.3 渲染器组件（5 项，共享 `Runtime/renderers/`）

| id | 版本 | 来源 URL（`RENDERER_BASE` 之后，逐文件固定 SHA-256） | 许可证 | IPA 内落点 |
|---|---|---|---|---|
| `gl4es` | 1.1.4 | `libgl4es_114.dylib` → `23f44c1ca548ef536b65961731673b794fd2258b7d2892675326b644c0778792` | MIT | `Runtime/renderers/libgl4es_114.dylib` |
| `metalangle` | MetalANGLE (fork) | `libEGL.framework/libEGL` → `1b8f503d302ede6dd10ae992ee3d906b082b4d5511ca613657d1065434098fbe`<br>`libEGL.framework/Info.plist` → `53305111ec38a2412f95bed46196e22d948d7d5418519649e408db5b495c4fdf`<br>`libGLESv2.framework/libGLESv2` → `eaad1bbdaccaf7c66138623833d5692e311856d8fedcc21a973ab709212d5593`<br>`libGLESv2.framework/Info.plist` → `43e8ee06b8ce76531974252a71e96ccb94c7eb3b4d28672043088ece4dec2ea2` | BSD-3-Clause | `Runtime/renderers/libEGL.framework/`、`Runtime/renderers/libGLESv2.framework/` |
| `moltenvk` | Amethyst snapshot (f98c413) | `libMoltenVK.dylib` → `3f7c86723de929d276a136f8dbc43158b061b81cdcd2da48e7fa40aabe7c3543` | Apache-2.0 | `Runtime/renderers/libMoltenVK.dylib` |
| `osmesa_zink` | Amethyst snapshot (f98c413) | `libOSMesa.8.dylib` → `4f0d130c8a175b327f10e0eb64b69ea4e3a8da2d403074b0ff284888b5bcf131`<br>`libglapi.0.dylib` → `091b6216406cbe3f6e5569691b8c117eff9ab40a98ebff6ee8cfab22e4d30f6f` | MIT | `Runtime/renderers/libOSMesa.8.dylib`、`Runtime/renderers/libglapi.0.dylib` |
| `virglrenderer` | Amethyst snapshot (f98c413) | `libvirgl_test_server.dylib` → `4c0a81dbd79c77e633b42e4d2a47956fea00f4b599a7a2d40640ba5c823502c7` | MIT | `Runtime/renderers/libvirgl_test_server.dylib` |

> 说明：`runtime-manifest.json` 中 `metalangle` 的 `sha256` 记为 `libEGL` 二进制的校验值（`1b8f503d…`），`osmesa_zink` 记为 `libOSMesa.8.dylib` 的校验值（`4f0d130c…`）；该 4 + 2 个 framework 文件与 `libglapi.0.dylib` 的固定校验值在上表逐条给出，与 CI 下载时的比对值完全一致（**不存在未校验的文件**）。

---

## 3. IPA 内目录布局

```
FCL-CE.app/
└── Runtime/                                  # 由 runtime-build/runtime 整体拷入（先 rm -rf 再 cp -R）
    ├── java_runtimes/
    │   ├── java-8-openjdk/                   # jre8：conf/ lib/ release
    │   ├── java-17-openjdk/                  # jre17
    │   ├── java-21-openjdk/                  # jre21
    │   └── java-25-openjdk/                  # jre25
    ├── lwjgl/
    │   ├── 3.3.3/{lwjgl-3.3.3.jar, natives/*.dylib}
    │   ├── 3.3.6/{lwjgl-3.3.6.jar, natives/*.dylib}
    │   └── 3.4.1/{lwjgl-3.4.1.jar, natives/*.dylib}
    ├── renderers/
    │   ├── libgl4es_114.dylib
    │   ├── libMoltenVK.dylib
    │   ├── libOSMesa.8.dylib
    │   ├── libglapi.0.dylib
    │   ├── libvirgl_test_server.dylib
    │   ├── libEGL.framework/{Info.plist, libEGL}
    │   └── libGLESv2.framework/{Info.plist, libGLESv2}
    ├── licenses/                            # 8 个 docs/runtime-assets + THIRD_PARTY_NOTICES.md + RUNTIME_ASSETS.md
    └── runtime-manifest.json                # schemaVersion=1，release="v0.3.5-R2.1"
```

`runtime-manifest.json` 结构（由 CI 的 python3 脚本生成）：

```json
{
  "schemaVersion": 1,
  "release": "v0.3.5-R2.1",
  "note": "R1 完成资产随 IPA 内置；R2.1 起内置 JRE 进入 JNI/JLI 自检链路；游戏启动/图形/输入桥未接通，未真机验证，本版仍不能进游戏。",
  "assets": [
    { "id": "jre8", "version": "8u472", "relativePath": "java_runtimes/java-8-openjdk",
      "sha256": "0fae0b3a…", "fileCount": 0, "totalBytes": 0 }
  ],
  "renderersTotal": { "fileCount": 0, "totalBytes": 0 }
}
```

- `assets` 恰好 12 条，顺序固定：4 JRE → 3 LWJGL → 5 渲染器。
- `fileCount` / `totalBytes`：JRE 与 LWJGL 按各自目录（含 jar 与 natives）递归统计；5 个渲染器共享 `renderers/` 目录，为避免重复计数，逐条记 0，整目录汇总记在 `renderersTotal`。
- 该 manifest **只做打包事实登记**，App 内不做任何「按 manifest 自动加载」的行为。
- App 侧只读清点在 `Runtime/EmbeddedRuntimeInventory.swift`（`EmbeddedRuntimeCatalog` 12 项静态清单 + `EmbeddedRuntimeInventoryInspector.inspect()` 递归统计与 `release` 解析），自检页 `Features/Settings/RuntimeSelfCheckView.swift` 的「内置运行时资产」卡片展示其结果；清点过程**不 dlopen、不启动任何进程**。

体积：4 套 JRE + 3 套 LWJGL（jar + natives）+ 渲染库解压后合计约 **500MB 量级**（解压态），已压缩的 IPA 增量小于该值。精确数字以 CI 末尾「汇总」步骤打印的 `Runtime 解压大小` / `IPA（Payload）大小` 为准，本文件不预填未实测值。产物名不变：artifact `FCL-CE-IPA`，包内 `FCL-CE.ipa`。

---

## 4. CI 校验项

### 4.1 下载阶段（`Fetch embedded runtime assets (pinned SHA-256)`）

1. `curl -fL --retry 3` 拉取 → `shasum -a 256` 与固定值逐字节比对，**不匹配立刻 `exit 1`**（`fetch_verified` 函数，共 19 次调用：4 JRE + 3 LWJGL jar + 3 LWJGL natives 归档 + 9 个渲染器文件）。
2. natives 平铺 `.dylib` 后删除临时目录。
3. 清理：`Lucida*.ttf` 删除、`.DS_Store` 删除、`._*` 删除；若仍存在 Lucida 字体则中止构建。
4. 拷贝许可文本（`docs/runtime-assets/*` + `THIRD_PARTY_NOTICES.md` + 本文件）到 `licenses/`。
5. 生成 `runtime-manifest.json`，打印资产条数。

### 4.2 打包后校验（`Verify embedded runtime in IPA payload`，对 `Payload/FCL-CE.app/Runtime` 实测）

| 校验 | 具体断言 |
|---|---|
| JRE `release` 版本一致性 | 4 套都必须有 `release`，`^JAVA_VERSION=` 解析后必须等于 `1.8.0_472` / `17.0.20` / `21.0.8` / `25.0.4` |
| JRE 关键库 | 每套必须有 `lib/server/libjvm.dylib`；`libjli.dylib` 路径为 jre8 `lib/jli/libjli.dylib`、jre17/21/25 `lib/libjli.dylib` |
| JRE 套数 | `java_runtimes/` 下一级目录数**恰好 4** |
| LWJGL jar | `lwjgl/<ver>/lwjgl-<ver>.jar` 存在（3 套） |
| LWJGL natives | `natives/` 下 `liblwjgl.dylib`、`libglfw.dylib`、`liblwjgl_opengl.dylib`、`libopenal.dylib` 存在（每套 4 个） |
| 渲染器文件 | 9 个文件逐一存在：`libgl4es_114.dylib`、`libMoltenVK.dylib`、`libOSMesa.8.dylib`、`libglapi.0.dylib`、`libvirgl_test_server.dylib`、`libEGL.framework/libEGL`、`libEGL.framework/Info.plist`、`libGLESv2.framework/libGLESv2`、`libGLESv2.framework/Info.plist` |
| 架构 | 遍历 `Runtime/**` 所有 Mach-O，`lipo -archs` 必须为 `arm64` 或 `arm64e`（lipo 不可用时退回 `file` 判定 arm64）；`Runtime/` 下至少要找到 1 个 Mach-O，否则判失败 |
| Mach-O 权限（可执行位） | 打包步骤（`Package unsigned IPA with ldid`）在 `cp -R runtime-build/runtime "$APP/Runtime"` 之后、`ldid` 签名循环之前，对 `$APP/Runtime` 下所有 `file -b` 判定为 `*Mach-O*` 的文件统一 `chmod 755`（`case` 匹配，不用 `file -b \| grep -q`，避免 `set -o pipefail` 下 SIGPIPE 误判），并打印处理个数；打包后校验再遍历 `Runtime/**` 所有 Mach-O，若任一 `[ ! -x "$f" ]` 则打印该文件路径与权限并 `exit 1`，全部可执行时打印 `OK  <N> 个 Mach-O 文件全部可执行`（修复背景：云端复核发现 170 个 Mach-O 中 117 个为 `0644`，如 `java-21-openjdk/lib/server/libjvm.dylib`、`renderers/libgl4es_114.dylib`，而 LWJGL natives 为 `0755`） |
| Lucida | `find -iname 'Lucida*.ttf'` 必须为空，否则 `exit 1` |
| 签名 | 主二进制 `ldid -SFCL-CE.entitlements`；`Runtime/` 下每个 Mach-O 逐一 `ldid -S`（ad-hoc，不注入主 entitlement），并打印签名个数 |
| 汇总 | 打印 JRE 套数、renderers 顶层条目数、`Runtime` 总文件数、`Runtime` 解压大小、`Payload` 大小 |

### 4.3 单元自检（`Core/Utils/PortingSelfCheck.swift` 第 13 节，4 条纯函数断言）

| # | 断言 |
|---|---|
| 13.1 | 清单恰好 12 项，且 4 JRE + 3 LWJGL + 5 渲染器 |
| 13.2 | id 唯一、license / source / relativePath 非空、requiredPaths 非空；4 套 JRE 均含 `lib/server/libjvm.dylib` 与 `release` |
| 13.3 | `libjli` 路径（jre8 用 `lib/jli`，17/21/25 用 `lib`）与 `expectedJavaVersion` = `[1.8.0_472, 17.0.20, 21.0.8, 25.0.4]` |
| 13.4 | `parseRelease` 解析 `KEY="VALUE"`、无引号值，忽略注释与空行（样例解析结果恰好 3 个键） |

> 断言总数：**186 条**（成功路径实执行口径：`UIScale` 11 + `PortingSelfCheck` 175；`PortingSelfCheck` 共 183 个 `check(` 调用点，其中 8 个失败兜底分支正常不执行；其中 v0.3.5 R2.1 第 14 节新增 11 条：BundledJavaRuntime 元数据/部署计划/JLI 与 JVM 参数/JLI 错误模型/输出解析/结果模型）。

### 4.4 JLI 最小自检主类（`fclce.Bootstrap`）源码位置与编译

- 源码：`Tools/jli-selfcheck/Bootstrap.java`（仓库保留源码，**不进 app 包**——`Tools/` 不被 `project.yml` 任何 target 引用）。
- 编译产物：`Resources/JliSelfCheck/fclce/Bootstrap.class`（Java 8 字节码，major version 52），由 `project.yml` 以 `folder` 引用拷入 `FCL-CE.app/JliSelfCheck/`；该目录下**只含** `fclce/Bootstrap.class`（不再拷入 `.java` 源码）。
- 重新编译命令（在仓库根目录执行，需 JDK 8 或更高版本的 `javac` 支持 `--release 8`）：

```bash
javac --release 8 -d Resources/JliSelfCheck Tools/jli-selfcheck/Bootstrap.java
```

- CI 打包后校验（`Verify embedded runtime in IPA payload`）断言 `$APP/JliSelfCheck/fclce/Bootstrap.class` 存在且非空并打印字节数；不校验源码是否随包（源码不进包属预期）。

---

## 5. 剔除 Lucida 专有字体（法务红线）

- **原因**：上游 iOS JRE 资产内含 `lib/fonts/Lucida*.ttf`（来自 `jre_override/lib/fonts`，**非 OpenJDK 上游**）；Bigelow & Holmes EULA 禁止未经书面许可再分发或嵌入移动 App（含 iOS）。这是独立于 GPL 的版权侵权风险（见 `docs/legal-openjdk-review.md` 与 `docs/THIRD_PARTY_NOTICES.md`）。
- **做法**：CI 在解压后执行 `find "$RUNTIME_DIR" -type f -iname 'Lucida*.ttf' -print -delete`，随后再检查一次——仍有残留就 `exit 1` 中止构建；打包后又对 `Payload` 内的 `Runtime/` 复查一次（校验项「Lucida 字体剔除校验」）。
- **残留影响（如实说明）**：字体被删除后，AWT/Swing 类的字体回退行为未在真机验证；本版本来也没有接通 JLI/JVM 启动，因此该影响**当前不可观测**，但后续接通渲染/字体链路时必须真机确认字体回退是否可用（必要时改用系统字体或取得授权）。

---

## 6. 诚实边界（R1 做到什么、没做到什么）

**做到**：把 12 项资产按固定 SHA-256 校验后打进 IPA，并在 CI 里对版本、关键库、架构、Lucida、签名、manifest 做可复现校验；App 内有一个只读清点页面能看到 IPA 里到底有什么、缺什么。

**没做到（本版不能进游戏）**：

1. **JLI 最小自检链路已实现（R2.1），但游戏启动链未接通且未真机验证**：v0.3.5 R2.1 起 `JliLauncher` 会对内置 `libjli.dylib` 执行 `dlopen(RTLD_NOW | RTLD_GLOBAL)` + `dlsym("JLI_Launch")` 并以最小主类 `fclce.Bootstrap` 启动（stdout/stderr 重定向临时文件、单进程仅一次）；`JvmLauncher` 的 JNI 自检改为使用内置 `Runtime/java_runtimes/java-*-openjdk` 部署计划并追加 `-Djava.home`。**以上均为代码路径，未真机验证**：模拟器/无 JIT 环境会失败，真机需侧载（TrollStore/StikDebug）并开启 JIT/TX；`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 仍恒 `false`，游戏启动、图形桥、输入桥未接通，本版仍不能进游戏。
2. **图形桥未接通**：`RendererPolicy` 的转译链 `integrated` 仍为 `.notIntegrated`（仅把 `anyBinaryBundled` 如实改为 `true`）；GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virgl 的**任何符号都没有被 `dlopen` / `dlsym`**（R2.1 的 `dlopen` 只发生在用户触发的内置 JRE 自检链路，不涉及图形库）；M4 的立方体自检是纯 Metal 代码路径，与「游戏画面」无关（非 MC 方块 / 非游戏画面）。
3. **输入桥未接通**：`InputBridge` 只有事件分发管线与契约映射，`DisplayInputForwardingContract.injectionStatus` 仍为未注入，`injectionEnabled=false`。
4. **真实 `.minecraft` 安装未接通**：`MinecraftDirectoryLayout` / `VersionJsonLoader` / `ClasspathBuilder` / `AssetIndexLoader` 都是纯函数与样例数据；版本安装链路本身仍是占位（V-03/V-04 缺口），没有真的装出过一个可启动版本。
5. **未真机验证**：本开发环境为 Linux，无 macOS / Xcode / iOS SDK，**IPA 未在本地编译**，R1 的全部结论都来自「代码 + CI 工作流」层面；`FCL-CE.entitlements` 新增的 `com.apple.developer.kernel.extended-virtual-addressing` 与 `com.apple.developer.kernel.increased-memory-limit` 是否被侧载环境内核接受、JVM 是否能真的申请到堆，都**未在真机验证**。
6. **未做**：arm64e 单独切片（当前按打包结果原样保留）、按版本按需裁剪（4 套 JRE 全量打包，未做运行时按版本挑选）、IPA 瘦身、下载断点续传。

---

## 7. 法务记录（2026-12-26）

1. **用户明确决定（覆盖既有 Gate 1.5）**：2026-12-26，用户明确选择「**JRE 与渲染器全部内置**」，即以「随 IPA 内置 4 套 JRE + 5 类渲染库 + 3 套 LWJGL」为 v0.3.4 R1 的产品形态。该决定**覆盖**此前 Gate 1.5 的「JRE 不进 IPA（最高优先级红线）」结论（见 `docs/THIRD_PARTY_NOTICES.md` T03 结论第 1 条、`docs/legal-openjdk-review.md`）。文档按此如实记录，不再声称「IPA 内零第三方二进制」。
2. **风险未消除，反而直接触发分发义务**：内置即构成 GPLv2 意义上的分发，因此 OpenJDK 侧的 GPLv2 §1/§2/§3 义务（保留版权与免责声明、随附 `LICENSE` + `ASSEMBLY_EXCEPTION` + `THIRD_PARTY_README`、标明修改点与日期、提供完整对应源码**或** ≥3 年面向任何第三方成本价的书面源码要约、网络下载须同地点提供源码等价访问）**已经在被触发**。目前只落了许可文本（`Runtime/licenses/`），**源码/要约尚未落实**（对应 Gate 2 待办）。
3. **GPL-2.0-only 与 GPL-3.0 的兼容风险仍在**：OpenJDK 8 核心 HotSpot（`libjvm.dylib`）为 **GPL-2.0-only**（**不带 CPE**），与本项目 GPL-3.0 严格不兼容；CPE 不能自动消解冲突，也不能把 "only" 升级为 "or later"。**必须由专业开源律师结合最终进程/链接架构出具书面意见**，在此之前不得认定合法、不得对外宣称合规。
4. **上游基线仍未核实**：R1 的 4 套 JRE 来自 `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108`（每项已固定 SHA-256）；其完整对应源码范围（上游森林 commit、补丁集、构建脚本）**尚未锁定**，是 Gate 1/2 的硬待办。
5. **仅侧载**：本产物不通过 App Store 分发（JIT、模拟器执行、GPL 三重障碍；App Store Review Guideline 2.5.2 亦不允许下载/执行代码）。对外分发前必须先过律师复核与 Gate 2。
6. **Gate 状态总表**：Gate 1.5（JRE 不进 IPA）→ **已被用户决定覆盖**；Gate 1 其余项（律师复核 GPL-2.0-only 与 GPL-3.0 集成形态、核实基线、剔除 Lucida（R1 已由 CI 强制剔除）、清理 Android 残留、LGPL 策略、逐文件许可核实）→ **仍待办**；Gate 2（GPLv2 §3 源码等价访问 / ≥3 年书面要约、标明修改点、补全其他组件许可全文、更新登记表、保留署名）→ **仍待办**；Gate 3（上游更新重跑 Gate 1–2、保存历史源码与要约 ≥3 年、商用/上架前律师意见）→ **持续待办**。**风险未因 R1 内置而消除。**
7. **本项目自身许可**：GPL-3.0；社区非官方版，与 FCL-Team 官方无关；原项目署名 FCL-Team（<https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5>）。

---

## 8. 复现与核对方式

```bash
# 1) 看 CI 固定了什么（来源 URL / SHA-256 / 清理 / 校验）
sed -n 37,237p .github/workflows/build-ios.yml     # 下载 + 解压 + Lucida 清理 + licenses + manifest
sed -n 335,490p .github/workflows/build-ios.yml    # 打包后校验（JRE / LWJGL / 渲染器 / arm64 / 可执行位 / Lucida / 签名）

# 2) 看 App 侧静态清单与只读清点
cat Runtime/EmbeddedRuntimeInventory.swift

# 3) 看自检断言（第 13 节 4 条 + R2.1 第 14 节 11 条）
grep -n "13\." Core/Utils/PortingSelfCheck.swift
grep -n "14\." Core/Utils/PortingSelfCheck.swift
```

> 本文档与 `docs/THIRD_PARTY_NOTICES.md`、`docs/legal-openjdk-review.md`（末节「v0.3.4 R1 变更记录」）、`docs/ios-parity-checklist.md` §17.5 口径一致；任何一项变更（新增/替换资产、改 SHA-256、接通 JLI/图形/输入桥）都必须同步更新这四处。
