# Runtime 层说明（M2 + M3 本体：真实 Metal 成帧 + 真实 JIT 探测 + 真实输入事件管线 + JRE 资产清单 + 真实 JNI 1.8 ABI 代码链路）

本目录是**运行时封装层**，由 Swift 侧独立设计，向上（`Features` / `Core`）暴露稳定协议，向下隔离 `Runtime/Vendor/**` 的第三方基础设施。

## 当前状态（M2 已实现 + M3 前置已实现 + M3 本体已实现）

以下文件均为**纯原创 Swift 代码 + Apple 系统公开 API**，云端编译验证 iOS 15 / Swift 5.9 兼容，但**不启动任何游戏进程、不宣称游戏可玩、不随包附带任何 JRE 二进制**：

| 文件 | 职责 | 当前行为 |
|---|---|---|
| `RuntimeBridge.swift` | 运行时启停协议 `RuntimeBridging` + 错误模型 `RuntimeUnavailability` | `status()` 恒 `.notIntegrated`；`start()` 恒返回 `.failure(FclError RUNTIME_NOT_INTEGRATED)` 并附真实能力摘要；新增 `probeJniChain()`（静态链路探测）、`runJniSelfCheck(request:completion:)`（真实 JNI 自检，仅 `.succeeded` 才缓存真机证据）；`capability()` 聚合三路探测 + JNI 证据（`gameplaySubsystemsReady=false`，`isGameRuntimeReady()` 恒 false） |
| `RuntimeCapability.swift` | 运行时能力快照 + `JniChainStatus` | 新增 `jniChainStatus`（`.codeReadyUnverified` / `.failedOnDevice` / `.verifiedOnDevice`）与 `gameplaySubsystemsReady=false`；`jvmIntegrated` 仅在真机真实执行过一次 Java 字节码且成功后置 true；`isGameRuntimeReady()` 恒 false |
| `JniAbi.swift` | **M3 本体**：JNI 1.8 ABI 纯 Swift 原创声明 | 不依赖任何 `jni.h` / bridging header / 构建配置改动；声明 `JniVMOption`(16B)、`JniVMInitArgs`(24B)、`JniCreateJavaVM`（`@convention(c)` 非变参）；`MemoryLayout.size/stride/alignment/offset(of:)` 运行时断言锁死布局；`JniNativeSlot`（4 个 reserved，`GetVersion=4`、`FindClass=6`、`GetStaticMethodID=113`、`CallStaticObjectMethodA=116`、`CallStaticVoidMethodA=143`、`GetStringUTFChars=169`、`ReleaseStringUTFChars=170` 等）与 `JniInvokeSlot`（3 个 reserved，`DestroyJavaVM=3`、`GetEnv=6`）；`dlopen`/`dlsym`/`dlclose`/`dlerror` 解析 `JNI_CreateJavaVM` |
| `JvmLauncher.swift` | **M3 本体**：JNI 拉起 JVM 并执行最小 Java 字节码 | 专有串行后台队列编排：部署与归档校验 → `dlopen(lib/server/libjvm.dylib, RTLD_NOW\|RTLD_LOCAL)` → `dlsym("JNI_CreateJavaVM")` → `JniVMInitArgs`（`JNI_VERSION_1_8`、`ignoreUnrecognized=JNI_FALSE` 禁止静默吞参数）→ `JNI_CreateJavaVM` → `GetVersion()` 自证门控 → 仅用 JDK 引导类执行 `System.getProperty("java.version")` 与 `System.out.println(message)`（全部使用 `...A` 非变参变体，每步检查空句柄与 `ExceptionOccurred`，`defer` 释放局部引用与 UTF 缓冲）→ `DestroyJavaVM`；仅从未成功创建 VM 时才 `dlclose`；所有失败路径显式返回 `JniLaunchError` |
| `JitManager.swift` | JIT 真实探测与引导 | `probeDetailed()` 用 `sysctl` + `mmap(MAP_JIT)`/`mprotect` 可执行页探测（只申请与释放，绝不写/执行），失败保守降级；`openSystemJITGuide()` 仅做 URL scheme 跳转 |
| `MetalSurface.swift` | Metal 画面承载 + 真实成帧 + 静态图形探测 + 遥测 | `MTLCreateSystemDefaultDevice()` + `CAMetalLayer` + `MTLCommandQueue` + 内联 shader 编译 render pipeline；`CADisplayLink(target:selector:)` 每帧清屏为固定色并绘制全屏三角形后 `commit()` |
| `GameSurfaceHostingView.swift` | `UIViewRepresentable` 桥接 MetalSurface | `makeUIView` 绑定 `rendererName`/`telemetry` 并 `start()`；`dismantleUIView` 调用 `stop()` |
| `InputBridge.swift` | 触摸 / 键盘 / 手柄 / 陀螺仪 → 事件分发管线 | `PassthroughSubject` + `ListenerID` 闭包监听注册/注销 + Combine `eventPublisher` + 统计快照；**仍不注入游戏** |
| `KeycodeMap.swift` | 自研键码映射表（逻辑键符 ↔ GLFW 公开键码） | 纯数据映射，不注入 |
| `RendererPolicy.swift` | 渲染后端选择策略 | 按能力位给推荐，不创建渲染资源 |
| `JreAssetCatalog.swift` | JRE 运行时资产清单 + SHA-256 校验 + 沙盒部署路径规划 | 收录 `jre8-99f3f8b` 的 Zero / Half-JIT 两条真实 arm64 iOS 资产；`verify(data:matches:)` 用 `CryptoKit.SHA256` 纯函数校验；`deploymentPlan(for:)` 规划 `<support>/runtimes/<asset-id>/`；**不下载、不解压** |

`Runtime/Vendor/**` 已建立 JRE / GL4ES / MoltenVK / SDL / OpenALSoft 五类组件的规范骨架，**不含任何二进制**，本轮未改动。

## M3 本体关键 ABI 事实与更正（洁净室原创）

- **不引入第三方头文件**：iOS SDK 无 `jni.h`，本轮不改 `project.yml`（无 bridging header / module map），按 Oracle JNI 1.8 规范以纯 Swift 独立声明结构体与 `@convention(c)` 函数指针，运行时以 `MemoryLayout` 断言锁死字段布局，任何 ABI 漂移立即返回 `.invalidAbiLayout` 而非静默错位。
- **`JNIEnv *` / `JavaVM *` 双指针约定**：`JNI_CreateJavaVM` 通过 `void **p_env` 写回 `JNIEnv` 函数表指针（`envTablePtr`）；调用任意 `JNIEnv` 函数时第一参数必须传 `&envTablePtr`，函数指针从 `envTablePtr` 表中按槽位读取，等价于 C 的 `(*env)->FindClass(env, name)`。
- **4 个 reserved 槽位**：`JNINativeInterface_` 前 4 槽为 `reserved0..reserved3`，故 `GetVersion = 4`（不是旧版资料的 3）；先用 `GetVersion()` 校验返回 `JNI_VERSION_1_8 = 0x00010008` 再解引用其余槽位。`JNIInvokeInterface_` 有 3 个 reserved，`DestroyJavaVM = 3`、`GetEnv = 6`。
- **只用 `...A` 非变参变体**：Swift `@convention(c)` 无法表达 C 变参函数，故统一使用 `CallStaticObjectMethodA` / `CallStaticVoidMethodA` / `CallVoidMethodA`，参数经 `const jvalue *`（LP64 下 8 字节 `UInt64`）传递。
- **`process handle -s false` 的事实更正**：它是 **LLDB 调试器命令**（`process handle -s false SIGSEGV` / `SIGBUS`，来源 OpenJDK iOS 官方页 Known Issues #1 / JDK-8165063），用于让调试器把 HotSpot 的 SIGSEGV/SIGBUS 透传给 JVM 自身信号处理器，**不是 JVM 启动参数**，绝不写入 `JavaVMInitArgs.options`；仅作为真机调试前置条件在 `JniAbi.iosDebuggerPreconditions`、自检页与结果中如实展示。`ignoreUnrecognized = JNI_FALSE`，任何无法识别的 JVM 选项会立即失败，禁止静默吞掉。
- **单进程单 VM 与 dlclose 时机**：`DestroyJavaVM` 记录返回码但不强求卸载成功（JNI 规范不支持 VM 卸载与单进程多 VM）；**仅当 `JNI_CreateJavaVM` 从未成功创建 VM 时才 `dlclose`**，避免卸载仍含活跃线程的 dylib。

## 诚实边界（V4/V5 真机验证前均为设计假设）

- **代码链路 ≠ 真机已执行**：本沙箱（Linux）无 Xcode / 无真机；云端 `macos-latest` 仅能验证「Swift 5.9 / iOS 15 编译通过、ABI 布局断言在 arm64 下成立」，**不能验证 dlopen 成功、Java 字节码真正执行或 W^X 合规**。真机执行过一次 Java 字节码且无异常返回前，`jvmIntegrated` 恒为 false、`jniChainStatus == .codeReadyUnverified`。
- **自检页区分两级状态**：`Features/Settings/RuntimeSelfCheckView.swift` 的「JNI / JVM 链路」卡片展示 dlopen 目标路径、JNI 函数在位状态、参数数量、执行追踪与 LLDB 前置，提供「静态链路探测」与「执行 JNI 字节码自检（须已部署 JRE）」两个明确区分的按钮；**不提供假的「一键运行游戏」按钮**。
- **最小字节码自检范围**：仅调用 JDK 引导类 `java/lang/System.getProperty("java.version")` 与 `java/lang/System.out` → `java/io/PrintStream.println(String)`，零外部 class 文件；`-Djava.class.path` 与自定义主类须真机确认/提供，本版不臆造路径（`.customMainClass` 明确返回 `.customClassRequiresDevice`）。
- **禁止静默成功不变量不变**：`RuntimeBridge.start()` 恒 `.failure`、`status()` 恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 因 `gameplaySubsystemsReady == false` 恒 `false`；M4（GL4ES/MetalANGLE 方块渲染与输入注入）、M5（`.minecraft` 版本 JSON / jar classpath / assets / 世界加载）仍未集成，本版仍不能进游戏。

## 后续里程碑待办（M3 真机验证 + M4/M5）

1. **V4（真机动态库加载）**：真机侧载环境在 `Application Support/FCL-CE/runtimes/jre8-zero-aarch64-ios/java-8-openjdk/` 部署校验后的 JRE，执行 JNI 自检，验证 `dlopen(lib/server/libjvm.dylib, RTLD_NOW|RTLD_LOCAL)`、`dlsym("JNI_CreateJavaVM")` 与 `GetVersion()==0x00010008`；受 iOS 沙盒约束，非侧载环境如实返回 `.dlopenFailed`。
2. **V5（JVM 启动 + 最小字节码）**：真机/调试器环境按需配置 `process handle -s false SIGSEGV/SIGBUS` 与 `-Djava.class.path`，确认 `JNI_CreateJavaVM == JNI_OK`、输出 `java.version` 与 HelloWorld，无 SIGBUS/SIGSEGV、无 W^X 违规；通过后 `jvmIntegrated` 才置 true、`jniChainStatus == .verifiedOnDevice`。
3. **Half-JIT 资产补齐可信 SHA-256** 后再纳入校验；真机 TrollStore / AltJIT 验证 JIT 获取（V1/V2）与 `MetalSurface` 纯色帧可见（V3）。
4. **M4**：接入 GL4ES / MoltenVK → Metal 帧提交（显示桥），用 `KeycodeMap` 把 `InputEvent` 转换为运行时键码并注入 native 输入接口，将 `gameplaySubsystemsReady` 置 true。
5. **M5**：接入 `.minecraft` 版本 JSON / jar classpath / assets / 世界加载，展开真实主类入口；令牌交换 / 刷新联调后按 JRE 启动约定对齐认证参数。
6. **最小闭环验收**：真机（TrollStore）跑通「空白 Java 窗口 → Metal 呈现 → 触摸有响应」。

> 未通过真机 V1–V5 验证前，不宣称游戏运行时可用。当前交付为「M2 底层能力真实实现 + M3 前置资产清单与参数拼装 + M3 本体 JNI ABI 代码链路」：`RuntimeBridge.start()` 恒失败、`status()` 恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 恒 `false`；能力位 ≠ 可运行，禁止静默成功。GPL-3.0；保留 FCL-Team 署名；社区非官方版；洁净室原创。
