# Runtime 层说明（M2 + M3 本体 + M4/M5 代码链路 + v0.3.4 R1 内置运行时资产 + v0.3.5 R2.1 内置 JRE 自检链路）

本目录是**运行时封装层**，由 Swift 侧独立设计，向上（`Features` / `Core`）暴露稳定协议，向下隔离 `Runtime/Vendor/**` 的第三方基础设施。

## 当前状态（M2/M3/M4/M5 代码链路已实现 + v0.3.4 R1 起运行时二进制由 CI 注入 IPA）

> **v0.3.4 R1 变更（2026-12-26）**：按用户明确决定（「JRE 与渲染器全部内置」，覆盖既有 Gate 1.5「JRE 不进 IPA」），4 套 JRE（8/17/21/25）、3 套 LWJGL（3.3.3/3.3.6/3.4.1）、5 类渲染库（GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virglrenderer）共 12 项由 **CI 按固定 SHA-256 下载并注入 IPA 的 `Runtime/` 目录**（仓库不存二进制）。清单/落点/校验值见 `docs/RUNTIME_ASSETS.md`，法务变化见 `docs/THIRD_PARTY_NOTICES.md` 与 `docs/legal-openjdk-review.md` 第六节。
>
> **v0.3.5 R2.1 变更**：**内置 JRE 真正进入可执行的自检代码路径**——新增 `BundledJavaRuntime.swift`（8/17/21/25 元数据、内置部署计划、JVM/JLI 纯函数参数）与 `JliLauncher.swift`（`dlopen(libjli, RTLD_GLOBAL)` → `JLI_Launch` → 最小主类 `fclce.Bootstrap`，stdout/stderr 临时文件捕获，单进程仅一次）；`RuntimeBridge` 的 JNI 自检/静态探测改用内置部署计划；自检页新增「内置 JRE 启动自检（R2.1）」卡片。**代码路径会 `dlopen` 内置 `libjli`/`libjvm`，但仅限用户触发自检、未真机验证**（模拟器/无 JIT 会失败，真机需侧载并开启 JIT/TX）；**游戏启动、图形转译桥、输入注入桥仍未接通**，`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`isGameRuntimeReady()` 仍恒 `false`，**本版仍不能进游戏、未真机验证**。

以下文件均为**纯原创 Swift 代码 + Apple 系统公开 API**，云端编译验证 iOS 15 / Swift 5.9 兼容，**不启动任何游戏进程、不宣称游戏可玩、不 dlopen 任何图形渲染库（GL4ES/MetalANGLE/MoltenVK/OSMesa·Zink/virgl）或 LWJGL**；**仅 v0.3.5 R2.1 起用户触发的内置 JRE 自检代码路径会 `dlopen` 内置 `libjli.dylib` / `libjvm.dylib`**（未真机验证，游戏启动/图形/输入桥仍未接通）：

| 文件 | 职责 | 当前行为 |
|---|---|---|
| `EmbeddedRuntimeInventory.swift` | **R1 新增**：内置运行时资产清单 + 只读清点 | `EmbeddedRuntimeCatalog` 恰好 12 项（4 JRE + 3 LWJGL + 5 渲染器，含 id / 版本 / 许可证 / 类别 / 落点 / 必备路径 / 来源 URL）；`EmbeddedRuntimeInventoryInspector.inspect()` 递归统计文件数与字节数、校验必备路径、解析 JRE `release` 的 `JAVA_VERSION` 并判定一致性；**只读，不 dlopen、不启动任何进程**；摘要文案声明「内置 JRE 已进入 JNI/JLI 自检链路（R2.1），但游戏启动/图形/输入桥未接通，本版不能进游戏、未真机验证」 |
| `BundledJavaRuntime.swift` | **R2.1 新增**：内置 JRE 主版本目录 + 部署计划 + 参数纯函数 | `BundledJavaMajor`（8/17/21/25，默认 21）、`BundledJavaRuntime`、`BundledJavaRuntimeCatalog.runtimes/runtime(for:)/locate/deploymentPlan(for:)`（`assetIdentifier=bundled-java-<major>`、`requiresJIT=true`、`keyDylibURLs` 含 `libjvm`+`libjli`）、`jvmArguments`、`jliLaunchArguments`（不含 argv[0]）、`jliArgv`；纯路径拼接与存在性检查，不 dlopen |
| `JliLauncher.swift` | **R2.1 新增**：JLI 最小启动链路 | `JliLaunchError`（7 类中文诚实原因）、`JliSymbolTable.open`（`dlopen(RTLD_NOW \| RTLD_GLOBAL)` + `dlsym("JLI_Launch")`）、`JliLauncher.shared.runBootstrapSelfCheck`（后台队列、信号恢复 `SIG_DFL`、stdout/stderr 重定向临时文件、超时、单进程仅允许一次 `JLI_Launch`、主队列回调）；`JliSelfCheckResult`（javaVersion/realJavaHome/vmName/rawOutput≤2000/returnCode/error/timestamp）；仅返回码 0 且输出含 `FCLCE_BOOTSTRAP_OK` 才判成功；**未真机验证** |
| `RuntimeBridge.swift` | 运行时启停协议 `RuntimeBridging` + 错误模型 `RuntimeUnavailability` | `status()` 恒 `.notIntegrated`；`start()` 恒返回 `.failure(FclError RUNTIME_NOT_INTEGRATED)` 并附真实能力摘要；`probeM4Chain()` / `probeM5Chain()`；`probeJniChain(javaMajor:)` 与 `runJniSelfCheck(request:completion:)` 改用内置 JRE 部署计划；新增 `runJliBootstrapSelfCheck(javaMajor:completion:)` 转发 `JliLauncher`（仅日志，不更新 `lastVerifiedJniResult`）；`capability()` 聚合探测证据（`gameplaySubsystemsReady=false`，`isGameRuntimeReady()` 恒 false） |
| `RuntimeCapability.swift` | 能力快照 + `JniChainStatus` + `SubsystemChainStatus` | 新增 `displayChainStatus` / `minecraftChainStatus`（本轮恒 `.codeReadyUnverified`）与 `displayDetail` / `minecraftDetail`；严格区分「代码链路已实现未真机验证」与「真机已验证」；`isGameRuntimeReady()` 恒 false |
| `DisplayBridge.swift` | **M4 新增**：显示桥契约 + 输入转发契约 + `IntegrationStatus` | 纯声明与纯值类型：`DisplaySurfaceHandle`（不透明 token）、`DisplayBindingContract`（`integrationStatus=.notIntegrated`）、`DisplayBridge` 协议、`DisplayBridgeProposal`、`DisplayInputForwardingContract`（`injectionEnabled=false`，仅 `KeycodeMap` 契约映射）；**不 dlopen、不 dlsym、不调用 native、不注入游戏** |
| `RendererPolicy.swift` | 渲染后端选择策略 + **M4 结构化图形转译链** | `recommended(for:hint:)` 保持既有行为；新增 `GraphicsTranslationChain` / `GraphicsChainNode` / `VendorComponentRequirement` 与 `chain(for:)`：OpenGL → GL4ES(MIT) → MetalANGLE(BSD-3-Clause) / MoltenVK(Apache-2.0) → Metal 节点树，实测 SPDX 登记，`integrated=.notIntegrated`、`anyBinaryBundled=false`；`note(for:)` 同步诚实文案 |
| `BlockScene.swift` | **M4 新增**：立方体顶点/索引数据 + 列主序 MVP 纯函数 | 6 面 24 顶点（position+color，stride 24B）+ 36 个 UInt16 索引；`mvpColumnMajor(timeSeconds:aspectRatio:)` 纯函数；`honestLabel()` 明确「M4 几何自检立方体（非 MC 方块 / 非游戏画面）」 |
| `CubeRenderer.swift` | **M4 新增**：最小立方体 Metal 渲染编码 | 内联 shader `fcl_cube_vertex`/`fcl_cube_fragment`、顶点/索引缓冲、`makeDepthStencilState`（`.less` + 深度写入）、`.depth32Float` 深度纹理、`drawIndexedPrimitives`；所有资源创建失败抛错并保守降级，不静默成功 |
| `MetalSurface.swift` | Metal 画面承载 + 真实成帧 + 静态探测 + 遥测 | 新增 `renderMode`（`.colorFrame` 默认保持 M2 全屏三角形纯色帧；`.cubeSelfCheck` 委托 `CubeRenderer` 画带深度测试的自转立方体）；深度纹理随 `drawableSize` 重建；`accessibilityLabel` 与日志明确「M4 几何自检，非游戏画面 / 非 MC 方块」；失败一律 `.pipelineFailed` + error 日志 |
| `GameSurfaceHostingView.swift` | `UIViewRepresentable` 桥接 MetalSurface | 同步 `renderMode` 透传；`dismantleUIView` 调用 `stop()` |
| `MinecraftDirectoryLayout.swift` | **M5 新增**：`.minecraft` 沙盒布局 | 基于 `Paths.applicationSupportRoot/.minecraft` 计算 `versions`/`libraries`/`assets`/`saves`/`mods` 与 `versionJsonURL`/`versionJarURL`/`libraryJarURL`/`assetObjectURL`；纯函数，不改 `Paths.swift` |
| `MinecraftVersionManifest.swift` | **M5 新增**：版本 JSON 模型 + `VersionJsonLoader` | 完整建模 `arguments`（字符串/规则对象混合）、`natives`、`rules`、`javaVersion`、`assetIndex`、`mainClass`；`load(from:)` 与 `MinecraftDataError` 纯函数解析，不改 `ManifestParser` |
| `ClasspathBuilder.swift` | **M5 新增**：classpath / natives 规则展开 | `PlatformContext.iosBeta`（`osName="osx"` Beta 近似）、`resolve(manifest:layout:platform:)` 规则过滤 → 主 artifact + natives classifier → 相对路径拼接 → 去重 + 字典序排序；输出 `ClasspathResolution` 与 Beta 近似告警 |
| `AssetIndexLoader.swift` | **M5 新增**：assetIndex + 资源闭包与校验规则 | `load(from:)` 纯函数解析；`closure(from:layout:)` 计算 `assets/objects/<hash前2位>/<hash>` 并按 key 排序；`verify(entry:dataProvider:)` 注入字节闭包校验 size 与 `Hashing.sha1Hex`（大小写不敏感） |
| `InputBridge.swift` | 触摸 / 键盘 / 手柄 / 陀螺仪 → 事件分发管线 | `PassthroughSubject` + 监听注册/注销 + Combine + 统计快照；新增 `forwardingContract()` / `map(_:)` 仅契约映射；**仍不注入游戏** |
| `KeycodeMap.swift` | 自研键码映射表（逻辑键符 ↔ GLFW 公开键码） | 纯数据映射，不注入 |
| `JniAbi.swift` | **M3 本体**：JNI 1.8 ABI 纯 Swift 原创声明 | 不依赖任何 `jni.h` / bridging header / 构建配置改动；`MemoryLayout` 运行时断言锁死布局；`dlopen`/`dlsym`/`dlclose`/`dlerror` 解析 `JNI_CreateJavaVM` |
| `JvmLauncher.swift` | **M3 本体**：JNI 拉起 JVM 并执行最小 Java 字节码 | 专有串行后台队列编排；`JNI_CreateJavaVM` → `GetVersion` 自证门控 → 最小 JDK 引导类字节码自检 → `DestroyJavaVM`；所有失败路径显式返回 `JniLaunchError`。**R2.1 起部署计划与参数来自 `BundledJavaRuntimeCatalog`（内置 `Runtime/java_runtimes/java-*-openjdk` + `-Djava.home`）**，静态探测会真实检查包内 dylib，但仍不等同真机已验证 |
| `JitManager.swift` | JIT 真实探测与引导 | `probeDetailed()` 用 `sysctl` + `mmap(MAP_JIT)`/`mprotect` 可执行页探测，失败保守降级 |
| `JreAssetCatalog.swift` | JRE 运行时资产清单 + SHA-256 校验 + 部署路径规划（**历史 M3 前置，保留为参考**） | 收录 `jre8-99f3f8b` 的 Zero / Half-JIT 元数据；`verify(data:matches:)` 纯函数校验；**不下载、不解压、不加载任何 dylib**。R1 起 4 套 JRE 已随 IPA 内置，实际清点见 `EmbeddedRuntimeInventory.swift`；R2.1 起内置 JRE 的部署计划/自检走 `BundledJavaRuntime.swift` + `JliLauncher.swift`（不再用本文件的 Documents 部署路径） |

`Core/Services/LaunchService.swift` 新增 `previewGameCommand(...)` / `LaunchPreview`（纯函数衔接 `assembleJvmArguments` + M5 classpath/主类/游戏参数占位符展开，认证占位符一律 `<REDACTED_AT_LAUNCH>`），`launch()` 仍返回 `.runtimeNotIntegrated`。

`Runtime/Vendor/**` 仍只建立 JRE / GL4ES / MoltenVK / SDL / OpenALSoft 五类组件的规范骨架（`README.md` / `VERSION` / `NOTICE`），**仓库内不含任何二进制或源码**；R1 起实际二进制由 CI 按固定 SHA-256 下载注入 IPA 的 `Runtime/`（不入库、不落在 `Runtime/Vendor/**`）。

## M3 本体关键 ABI 事实与更正（洁净室原创）

- **不引入第三方头文件**：iOS SDK 无 `jni.h`，本轮不改 `project.yml`（无 bridging header / module map），按 Oracle JNI 1.8 规范以纯 Swift 独立声明结构体与 `@convention(c)` 函数指针，运行时以 `MemoryLayout` 断言锁死字段布局，任何 ABI 漂移立即返回 `.invalidAbiLayout` 而非静默错位。
- **`JNIEnv *` / `JavaVM *` 双指针约定**：`JNI_CreateJavaVM` 通过 `void **p_env` 写回 `JNIEnv` 函数表指针（`envTablePtr`）；调用任意 `JNIEnv` 函数时第一参数必须传 `&envTablePtr`。
- **4 个 reserved 槽位**：`JNINativeInterface_` 前 4 槽为 `reserved0..reserved3`，故 `GetVersion = 4`；`JNIInvokeInterface_` 有 3 个 reserved，`DestroyJavaVM = 3`、`GetEnv = 6`。
- **只用 `...A` 非变参变体**：Swift `@convention(c)` 无法表达 C 变参函数，故统一使用 `CallStaticObjectMethodA` / `CallStaticVoidMethodA`。
- **`process handle -s false` 的事实更正**：它是 **LLDB 调试器命令**，不是 JVM 启动参数，绝不写入 `JavaVMInitArgs.options`；`ignoreUnrecognized = JNI_FALSE`，禁止静默吞掉。
- **单进程单 VM 与 dlclose 时机**：`JvmProcessGate.shared` 进程级门闩由 `JvmLauncher`（`JNI_CreateJavaVM`）与 `JliLauncher`（`JLI_Launch`）共享，只在真正调用创建入口前置位、失败后不重置（单进程仅支持一个 JVM）；仅当 `JNI_CreateJavaVM` 从未成功创建 VM 时才 `dlclose`。

## M4/M5 代码链路诚实边界（V7–V11 真机验证前均为设计假设）

- **M4 几何自检 ≠ MC 方块渲染**：`CubeRenderer` 只绘制带深度测试的自转单色立方体，证明「Metal 管线可画带深度的几何体」，**不是** Minecraft 方块、不是游戏画面。UI、日志、`accessibilityLabel` 均如实标注「M4 几何自检，非游戏画面 / 非 MC 方块」。真机 V7 验收的是 GL4ES→MetalANGLE 转译路径下的立方体，与本轮纯 Metal 几何自检是**两条不同链路**，不可混淆。
- **M5 纯函数 ≠ 已加载 `.minecraft`**：自检页用内置最小样例 JSON 演示 `VersionJsonLoader` → `ClasspathBuilder` → `AssetIndexLoader` → `LaunchService.previewGameCommand` 输出确定性结果；不读真实 `.minecraft`、不下载、不进入主菜单；样例数据一律标注「样例数据，非真实 .minecraft，未启动游戏」。iOS 无官方 natives classifier，`PlatformContext.iosBeta` 按 `osx` Beta 近似并在告警中标注须 V9 真机校验。
- **合规红线（历史记录，其中「IPA 内不打包第三方二进制」已被覆盖）**：`docs/legal-openjdk-review.md` §2.6.1 曾明确否定 IPA 内打包任何第三方二进制；**2026-12-26 用户明确选择「JRE 与渲染器全部内置」，覆盖了 Gate 1.5（JRE 不进 IPA）**，因此 M4/M5 当时的约束口径不再是现在的约束口径。**当前事实**：原生库已随包内置（`GraphicsTranslationChain.anyBinaryBundled` 如实改为 `true`），但 `DisplayBindingContract.integrationStatus` 仍 `.notIntegrated`、`GraphicsTranslationChain.integrated` 仍 `.notIntegrated`，**仍然不 `dlopen` 任何一个已内置图形库 / `libjvm` / `libjli`**；Vendor 依赖清单按实测 SPDX 登记（MetalANGLE=BSD-3-Clause、freetype 须选 FTL、OpenAL Soft=LGPL-2.0-or-later、Lucida 字体禁止引入且已由 CI 强制剔除）。**GPL-2.0-only 与 GPL-3.0 的兼容风险、GPLv2 §3 义务均未消除。**
- **禁止静默成功不变量**：`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`；`RuntimeCapability.isGameRuntimeReady()` 因 `gameplaySubsystemsReady=false` 恒 `false`；`displayChainStatus` / `minecraftChainStatus` 恒 `.codeReadyUnverified`，只有真机 V7–V11 通过后才能由真机证据驱动为 `.verifiedOnDevice`；Metal 资源创建/深度纹理失败一律 `.pipelineFailed` + error 日志；JSON 解析失败显式返回 `MinecraftDataError`。
- **自检页区分两级状态**：`Features/Settings/RuntimeSelfCheckView.swift` 提供「M4 渲染链路」（M2/M4 模式切换、显示桥契约、转译链节点、输入转发契约）与「M5 .minecraft 加载」（目录布局、样例链路、命令行预览）卡片；**不提供假的「一键运行游戏」按钮**。

## 后续里程碑待办（M3/M4/M5 真机验证 + 法务 Gate 1–3）

1. **V4（真机动态库加载）**：R2.1 代码链路已改为直接指向 IPA 内置 `Runtime/java_runtimes/java-*-openjdk`（含 `-Djava.home`），**仍待真机侧载环境验证** `dlopen(libjvm/libjli)` 是否成功。
2. **V5（JVM 启动 + 最小字节码）**：真机/调试器环境按需配置 `process handle -s false SIGSEGV/SIGBUS`；JNI 自检（`JNI_CreateJavaVM == JNI_OK` + `System.out.println`）与 JLI 最小主类自检（`JLI_Launch` → `fclce.Bootstrap` 输出 `FCLCE_BOOTSTRAP_OK`）的代码路径已实现（R2.1），**真机是否可运行未验证**（模拟器/无 JIT 会失败）。
3. **Half-JIT 资产补齐可信 SHA-256** 后再纳入校验；真机 TrollStore / AltJIT 验证 JIT 获取（V1/V2）与 `MetalSurface` 纯色帧可见（V3）。
4. **V7（图形转译）**：真机部署合规 JRE + 图形库后 GL4ES→MetalANGLE 跑最小 OpenGL 立方体；切换 MoltenVK 后端；与 M4 纯 Metal 几何自检明确区分。
5. **V8（输入注入）**：触摸/外接键鼠/手柄 → `InputBridge` → `DisplayBridge` 契约对应的 native 注入接口，验证 `KeycodeMap` 映射与角色响应；V8 前 `injectionEnabled=false`。
6. **V9（文件系统权限）**：`.minecraft` 落在 `Application Support/FCL-CE/.minecraft`，JVM `-Duser.home/-Duser.dir` 重定向；核实 `osx` natives 近似是否可用。
7. **V10（音频，可选）**：OpenAL-soft CoreAudio 后端初始化。
8. **V11（.minecraft 加载）**：放真实版本（如 1.12.2）→ 解析版本 JSON / Classpath / Asset 闭包 → 进入主菜单并能新建世界。
9. **法务 Gate 1–3**（`docs/legal-openjdk-review.md` 第三节 + 第六节）：~~JRE 不进 IPA、用户按需独立下载~~（**Gate 1.5 已被 2026-12-26 用户决定覆盖，R1 起 JRE 随 IPA 内置**）；剔除 Lucida 专有字体（R1 已由 CI 强制删除并校验为 0）；核实上游基线（R1 用的 `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108` 的对应源码范围仍未锁定）；满足 GPLv2 §1/§2/§3 与 ≥3 年书面要约（**未落实**）；商用/上架前取得专业开源律师书面意见（**未取得**）。

> 未通过真机 V1–V11 与法务 Gate 1–3 前，不宣称游戏运行时可用。当前交付为「M2 底层能力真实实现 + M3 前置资产清单与参数拼装 + M3 本体 JNI ABI 代码链路 + M4/M5 纯原创代码链路 + **v0.3.4 R1 内置运行时资产（12 项）** + **v0.3.5 R2.1 内置 JRE 进入 JNI/JLI 自检链路（未真机验证）**」：`RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 恒 `false`、`displayChainStatus`/`minecraftChainStatus` 恒 `.codeReadyUnverified`；能力位 ≠ 可运行，禁止静默成功。**R2.1 之后仍然没有接通游戏启动、图形转译桥与输入注入桥，本版不能进游戏、未真机验证。** GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创。
