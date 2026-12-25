# Runtime 层说明（M2 + M3 本体 + M4/M5 代码链路：真实 Metal 成帧 + JIT 探测 + JNI 1.8 ABI + 显示桥/转译链/几何自检 + `.minecraft` 纯函数解析）

本目录是**运行时封装层**，由 Swift 侧独立设计，向上（`Features` / `Core`）暴露稳定协议，向下隔离 `Runtime/Vendor/**` 的第三方基础设施。

## 当前状态（M2 已实现 + M3 前置已实现 + M3 本体已实现 + M4/M5 代码链路已实现）

以下文件均为**纯原创 Swift 代码 + Apple 系统公开 API**，云端编译验证 iOS 15 / Swift 5.9 兼容，但**不启动任何游戏进程、不宣称游戏可玩、不随包附带任何第三方二进制、不 dlopen 真实 GL4ES/MetalANGLE/MoltenVK/LWJGL/libjvm**：

| 文件 | 职责 | 当前行为 |
|---|---|---|
| `RuntimeBridge.swift` | 运行时启停协议 `RuntimeBridging` + 错误模型 `RuntimeUnavailability` | `status()` 恒 `.notIntegrated`；`start()` 恒返回 `.failure(FclError RUNTIME_NOT_INTEGRATED)` 并附真实能力摘要；新增 `probeM4Chain()` / `probeM5Chain()`；保留 `probeJniChain()` / `runJniSelfCheck(request:completion:)`；`capability()` 聚合探测证据（`gameplaySubsystemsReady=false`，`isGameRuntimeReady()` 恒 false） |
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
| `JvmLauncher.swift` | **M3 本体**：JNI 拉起 JVM 并执行最小 Java 字节码 | 专有串行后台队列编排；`JNI_CreateJavaVM` → `GetVersion` 自证门控 → 最小 JDK 引导类字节码自检 → `DestroyJavaVM`；所有失败路径显式返回 `JniLaunchError` |
| `JitManager.swift` | JIT 真实探测与引导 | `probeDetailed()` 用 `sysctl` + `mmap(MAP_JIT)`/`mprotect` 可执行页探测，失败保守降级 |
| `JreAssetCatalog.swift` | JRE 运行时资产清单 + SHA-256 校验 + 部署路径规划 | 收录 `jre8-99f3f8b` 的 Zero / Half-JIT 元数据；`verify(data:matches:)` 纯函数校验；**不下载、不解压、不打包** |

`Core/Services/LaunchService.swift` 新增 `previewGameCommand(...)` / `LaunchPreview`（纯函数衔接 `assembleJvmArguments` + M5 classpath/主类/游戏参数占位符展开，认证占位符一律 `<REDACTED_AT_LAUNCH>`），`launch()` 仍返回 `.runtimeNotIntegrated`。

`Runtime/Vendor/**` 已建立 JRE / GL4ES / MoltenVK / SDL / OpenALSoft 五类组件的规范骨架，**不含任何二进制**；本轮仅按法务复核更新合规文本，未改动任何符号引用。

## M3 本体关键 ABI 事实与更正（洁净室原创）

- **不引入第三方头文件**：iOS SDK 无 `jni.h`，本轮不改 `project.yml`（无 bridging header / module map），按 Oracle JNI 1.8 规范以纯 Swift 独立声明结构体与 `@convention(c)` 函数指针，运行时以 `MemoryLayout` 断言锁死字段布局，任何 ABI 漂移立即返回 `.invalidAbiLayout` 而非静默错位。
- **`JNIEnv *` / `JavaVM *` 双指针约定**：`JNI_CreateJavaVM` 通过 `void **p_env` 写回 `JNIEnv` 函数表指针（`envTablePtr`）；调用任意 `JNIEnv` 函数时第一参数必须传 `&envTablePtr`。
- **4 个 reserved 槽位**：`JNINativeInterface_` 前 4 槽为 `reserved0..reserved3`，故 `GetVersion = 4`；`JNIInvokeInterface_` 有 3 个 reserved，`DestroyJavaVM = 3`、`GetEnv = 6`。
- **只用 `...A` 非变参变体**：Swift `@convention(c)` 无法表达 C 变参函数，故统一使用 `CallStaticObjectMethodA` / `CallStaticVoidMethodA`。
- **`process handle -s false` 的事实更正**：它是 **LLDB 调试器命令**，不是 JVM 启动参数，绝不写入 `JavaVMInitArgs.options`；`ignoreUnrecognized = JNI_FALSE`，禁止静默吞掉。
- **单进程单 VM 与 dlclose 时机**：仅当 `JNI_CreateJavaVM` 从未成功创建 VM 时才 `dlclose`。

## M4/M5 代码链路诚实边界（V7–V11 真机验证前均为设计假设）

- **M4 几何自检 ≠ MC 方块渲染**：`CubeRenderer` 只绘制带深度测试的自转单色立方体，证明「Metal 管线可画带深度的几何体」，**不是** Minecraft 方块、不是游戏画面。UI、日志、`accessibilityLabel` 均如实标注「M4 几何自检，非游戏画面 / 非 MC 方块」。真机 V7 验收的是 GL4ES→MetalANGLE 转译路径下的立方体，与本轮纯 Metal 几何自检是**两条不同链路**，不可混淆。
- **M5 纯函数 ≠ 已加载 `.minecraft`**：自检页用内置最小样例 JSON 演示 `VersionJsonLoader` → `ClasspathBuilder` → `AssetIndexLoader` → `LaunchService.previewGameCommand` 输出确定性结果；不读真实 `.minecraft`、不下载、不进入主菜单；样例数据一律标注「样例数据，非真实 .minecraft，未启动游戏」。iOS 无官方 natives classifier，`PlatformContext.iosBeta` 按 `osx` Beta 近似并在告警中标注须 V9 真机校验。
- **合规红线（最高优先级）**：`docs/legal-openjdk-review.md` §2.6.1 明确否定 IPA 内打包任何第三方二进制。本轮 `DisplayBindingContract.integrationStatus = .notIntegrated`、`GraphicsTranslationChain.anyBinaryBundled = false`，不打包 JRE/GL4ES/MetalANGLE/MoltenVK/LWJGL 任何一个二进制，不 `dlopen` 真实图形库；Vendor 依赖清单按实测 SPDX 登记（MetalANGLE=BSD-3-Clause、freetype 选 FTL、OpenAL Soft=LGPL-2.0-or-later、Lucida 字体禁止引入）。
- **禁止静默成功不变量**：`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`；`RuntimeCapability.isGameRuntimeReady()` 因 `gameplaySubsystemsReady=false` 恒 `false`；`displayChainStatus` / `minecraftChainStatus` 恒 `.codeReadyUnverified`，只有真机 V7–V11 通过后才能由真机证据驱动为 `.verifiedOnDevice`；Metal 资源创建/深度纹理失败一律 `.pipelineFailed` + error 日志；JSON 解析失败显式返回 `MinecraftDataError`。
- **自检页区分两级状态**：`Features/Settings/RuntimeSelfCheckView.swift` 提供「M4 渲染链路」（M2/M4 模式切换、显示桥契约、转译链节点、输入转发契约）与「M5 .minecraft 加载」（目录布局、样例链路、命令行预览）卡片；**不提供假的「一键运行游戏」按钮**。

## 后续里程碑待办（M3/M4/M5 真机验证 + 法务 Gate 1–3）

1. **V4（真机动态库加载）**：真机侧载环境在 `Application Support/FCL-CE/runtimes/jre8-zero-aarch64-ios/java-8-openjdk/` 部署校验后的 JRE，执行 JNI 自检。
2. **V5（JVM 启动 + 最小字节码）**：真机/调试器环境按需配置 `process handle -s false SIGSEGV/SIGBUS` 与 `-Djava.class.path`，确认 `JNI_CreateJavaVM == JNI_OK` 并输出 HelloWorld。
3. **Half-JIT 资产补齐可信 SHA-256** 后再纳入校验；真机 TrollStore / AltJIT 验证 JIT 获取（V1/V2）与 `MetalSurface` 纯色帧可见（V3）。
4. **V7（图形转译）**：真机部署合规 JRE + 图形库后 GL4ES→MetalANGLE 跑最小 OpenGL 立方体；切换 MoltenVK 后端；与 M4 纯 Metal 几何自检明确区分。
5. **V8（输入注入）**：触摸/外接键鼠/手柄 → `InputBridge` → `DisplayBridge` 契约对应的 native 注入接口，验证 `KeycodeMap` 映射与角色响应；V8 前 `injectionEnabled=false`。
6. **V9（文件系统权限）**：`.minecraft` 落在 `Application Support/FCL-CE/.minecraft`，JVM `-Duser.home/-Duser.dir` 重定向；核实 `osx` natives 近似是否可用。
7. **V10（音频，可选）**：OpenAL-soft CoreAudio 后端初始化。
8. **V11（.minecraft 加载）**：放真实版本（如 1.12.2）→ 解析版本 JSON / Classpath / Asset 闭包 → 进入主菜单并能新建世界。
9. **法务 Gate 1–3**（`docs/legal-openjdk-review.md` 第三节）：JRE 不进 IPA、用户按需独立下载；剔除 8 个 Lucida 专有字体；核实上游基线冲突；满足 GPLv2 §1/§2/§3 与 ≥3 年书面要约；商用/上架前取得专业开源律师书面意见。

> 未通过真机 V1–V11 与法务 Gate 1–3 前，不宣称游戏运行时可用。当前交付为「M2 底层能力真实实现 + M3 前置资产清单与参数拼装 + M3 本体 JNI ABI 代码链路 + M4/M5 纯原创代码链路」：`RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 恒 `false`、`displayChainStatus`/`minecraftChainStatus` 恒 `.codeReadyUnverified`；能力位 ≠ 可运行，禁止静默成功。GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创。
