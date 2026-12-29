# FCL-CE iOS「IPA 真正进游戏」原生桥移植方案 + 任务分解

| 字段 | 值 |
|---|---|
| 文档角色 | 架构师（高见远 / FCL-CE） |
| 基准版本 | v0.3.6 R2.2（`App/Info.plist`：`CFBundleShortVersionString=0.3.6`、`CFBundleVersion=38`；CI 打包后校验断言 206 条，Runtime Mach-O 171 个） |
| 目标版本 | v0.3.7 R2.3（阶段一）/ v0.3.7+ R3（阶段二），`CFBundleVersion=39` |
| 固定上游 | `AngelAuraMC/Amethyst-iOS` @ `f98c4133c72d39e06ceac42b57cc4477c52105fc`（GPL-3.0，`LICENSE` 35156 B；README 明确基于 `zhuowei/Boardwalk`，为 PojavLauncher 的 iOS 移植） |
| 移植来源路径 | `/tmp/amethyst/`（主理人已下载的核心原生源码 10 个文件 + `JavaApp/Makefile`） |
| 文档性质 | **只读设计 / 代码与云端编译前的方案**；本轮不修改任何源码、CI、版本文件，不提交 git，不打印令牌 |

---

## 1. 目标与诚实边界

### 1.1 目标

把 Amethyst-iOS / PojavLauncher 的原生桥按**最小可运行闭环**移植进现有 FCL-CE SwiftUI 启动器，产出具备**真实进游戏链路**的侧载 IPA：

- **R2.3（先出代码 + 云端编译可校验 IPA）**：常驻 JVM（14 参数 `JLI_Launch` 在后台线程阻塞运行，JVM 在游戏期间存活）+ `CAMetalLayer` ↔ `eglCreateWindowSurface` ↔ `eglCreateContext` 真实表面/上下文 + `org.lwjgl.glfw.GLFW` GLFW 兼容（绕开 macOS `libglfw.dylib`）+ Swift 输入事件到 `GLFW_invoke_*` 回调的桥；自检页新增**真实 `eglCreateWindowSurface` + `eglCreateContext` + `glGetString`** 自检（不创建 JVM，不碰 `JvmProcessGate`）。
- **R3**：Java 侧 `net.kdt.pojavlaunch.PojavLauncher` + patched `org.lwjgl.glfw.GLFW` + `.minecraft` 版本/资源/账户协同，点击「启动游戏」→ 进入 Minecraft 世界；Swift `InputBridge` 事件真正驱动游戏内移动/视角/快捷键。

### 1.2 诚实边界（红线，不可越过）

1. **在用户真机验证前，不得声称「已验证可进游戏」**。云端 CI 只能证明「源码编译通过、导出符号齐全、包结构与 `LC_RPATH` 正确、许可文本随包」；运行时行为一律标注「代码就绪、未真机验证」。
2. **R2.3 与 R3 的产出边界不同**：R2.3 只证明 JVM 常驻 + EGL 上下文/表面真实可用（`glGetString` 有真实 OpenGL 版本串），**仍不能进游戏**；只有 R3 真机跑通「点击启动 → 看到主菜单/世界 → 输入可移动」才允许把 `RuntimeBridge.start()` 与 `isGameRuntimeReady()` 置为真实可用。
3. **所有历史文档段只在末尾追加变更记录**，不改写 v0.3.4–v0.3.6 的历史口径（175 / 186 / 206 断言、170 / 171 Mach-O、R1/R2.1/R2.2 状态）。
4. **GPL-3.0 与全部上游署名必须保留**：本方案引入 Amethyst GPL-3.0 源码后，衍生部分须以 GPL-3.0 开源并保留上游版权头；不得删除任何 `LICENSE` / `NOTICE` / 版权注释。
5. **仅侧载 + JIT**：TrollStore（自动 JIT / 更高内存上限）或 AltStore + StikDebug（外接设备附加调试开启 JIT）；App Store 不可行（JIT + GPL + 内置 JRE 三重障碍）。模拟器与无 JIT 环境必然失败。
6. **绝不打印/落盘明文令牌**：`Account.accessToken` 只通过 0600 权限的本地配置文件或 JVM 参数传递，日志与 `latestlog.txt` 必须过滤 Session ID 与 token（复用 Amethyst `main.m:init_redirectStdio` 的 `(Session ID is <censored>)` 过滤思路并扩展到 `accessToken`）。

### 1.3 许可与署名清单（移植后必须随包/随仓库保留）

| 组件 | 许可证 | 本方案引入形态 | 合规动作 |
|---|---|---|---|
| **Amethyst-iOS** @ `f98c413` | **GPL-3.0**（`LICENSE` 35156 B，README 声明基于 Boardwalk） | 移植 `.m` / `.h` / `JavaApp/src/**` | 随仓库与 IPA 附 `AMETHYST-GPL-3.0.txt`；保留每个移植文件的原始版权头并标注「移植自 Amethyst-iOS commit f98c413，修改点见本方案」；衍生代码 GPL-3.0 |
| **PojavLauncher** | **LGPL-3.0**（见 `docs/legal-openjdk-review.md` §2.2） | 通过 Amethyst 的 `JavaApp/src/{lwjgl,launcher}` 间接进入 | 保留 PojavLauncherTeam 署名与 LGPL-3.0 声明；动态库形态保持可替换性 |
| **Boardwalk** (`zhuowei/Boardwalk`) | **Apache-2.0** | Amethyst 上游继承 | 保留 Apache-2.0 全文 + NOTICE + 专利条款 |
| **GL4ES** 1.1.4 | **MIT** | 已内置 `Runtime/renderers/libgl4es_114.dylib` | `docs/runtime-assets/GL4ES-MIT.txt` 已落盘；保留版权与修改点 |
| **MetalANGLE** (`khanhduytran0/metalangle`) | **BSD-3-Clause**（实测更正；Amethyst README 记为 BSD-2.0，以随包实测文本为准） | 已内置 `libEGL.framework/libEGL`、`libGLESv2.framework/libGLESv2` | 保留三条款与非背书声明 |
| **MoltenVK** | **Apache-2.0**（Khronos 已弃用、社区维护） | 已内置 `Runtime/renderers/libMoltenVK.dylib` | 保留 LICENSE + NOTICE + 专利条款（NOTICE 待补） |
| **LWJGL 3.3.3 / 3.3.6 / 3.4.1** | **BSD-3-Clause** | 已内置 jar + natives；本方案以 patched `GLFW.java` 覆盖窗口路径 | 保留版权、条件列表与非背书声明 |
| **Caciocavallo** | **GPL-2.0** | 若 JRE 未自带，从 pinned commit 补 `libs_caciocavallo*` 与 `awt_xawt/xawt_fake.m` | 保留 GPL-2.0 全文；与本项目的 GPL-3.0 兼容性同 OpenJDK 风险一并交律师复核 |
| **fishhook**（若引入 `main_hook.m`） | **BSD-3-Clause** | `Natives/external/fishhook/{fishhook.c,fishhook.h}` | 保留 Facebook BSD-3 声明 |
| **OpenJDK / JRE ×4** | **GPL-2.0-only WITH Classpath-exception-2.0 + Assembly Exception**；**HotSpot `libjvm.dylib` 为 GPL-2.0-only 且不带 CPE** | 已内置 `Runtime/java_runtimes/java-{8,17,21,25}-openjdk` | ⚠️ **与项目 GPL-3.0 严格不兼容（CPE 不消解冲突）；GPLv2 §1/§2/§3 源码或 ≥3 年书面要约义务未落实；须专业开源律师书面复核后方可对外发布/商用**。已剔除 Lucida*.ttf 红线保持不变 |
| 其余（Mesa/OSMesa MIT、OpenAL Soft LGPL-2.0-or-later、shaderc Apache-2.0、freetype FTL/GPL-2.0、libffi MIT） | 见 `docs/THIRD_PARTY_NOTICES.md` | 已内置资产 | 逐项核实待办延续，不因本方案消除 |

### 1.4 侧载与 JIT 前提

- 主二进制 `FCL-CE.entitlements` 现含 `get-task-allow`、`com.apple.developer.kernel.extended-virtual-addressing`、`com.apple.developer.kernel.increased-memory-limit`；**不含** `com.apple.private.security.no-sandbox`。
- 因无 `no-sandbox` 且 IPA 为 ad-hoc 签名（`ldid`），R2.3 只加载**随包且已 `ldid -S` 签名**的 Mach-O；外部未签名 dylib（JNA `libjnidispatch.dylib`、模组原生库）在 R3 才通过 `dyld_bypass_validation.m` / `dyld_patch_platform.m` 处理，且 iOS 26 PPL 分支在本方案裁掉（目标 iOS 15–18）。
- 用户侧准备：TrollStore 或 AltStore+StikDebug 开启 JIT；可访问 `.minecraft`（版本 jar、libraries、assets、saves）与账户（离线或微软 token）。

---

## 2. 现状差距表（v0.3.6 R2.2 → 可进游戏）

| 层 | v0.3.6 R2.2 实际状态（已核实代码） | 进游戏所需 | 差距 / 关键事实 |
|---|---|---|---|
| **常驻 JVM** | `Runtime/JliLauncher.swift` 用 14 参数 `JLI_Launch` 同步阻塞并执行 `fclce.Bootstrap` / `fclce.bridge.GraphicsBridgeProbe`；`capture.restore()` 在返回后立即恢复 stdio；探针 `main` 返回前调 `NativeBridge.nativeShutdown()`；`JvmProcessGate` 单次门闩 | `JLI_Launch` 在后台线程阻塞运行整个游戏期间；不调用 `nativeShutdown`；输出重定向到持久 `latestlog.txt`（脱敏）；保留 `JvmProcessGate` 防重复创建 | **JVM 生命周期语义完全不同**：R2.2 返回即 `DestroyJavaVM`；R2.3 必须把「一次性自检执行体」拆成「常驻游戏执行体」 |
| **表面 / EGL 上下文** | `MetalSurface` 是 `CAMetalLayer` 承载的纯色帧 / M4 立方体自检（自有 `CADisplayLink` + Metal pipeline）；R2.2 只在 JVM 内调 `eglGetDisplay` / `eglInitialize` / `eglQueryString` / `eglTerminate` | `eglCreateWindowSurface(display, config, (__bridge EGLNativeWindowType)CAMetalLayer*, NULL)` + `eglCreateContext` + `eglMakeCurrent` + `eglSwapBuffers`；MetalANGLE/Metal 拥有呈现，Swift 不再跑自己的 `CADisplayLink` | **从未创建过 window surface / GL context / 调用过任何 `gl*` 绘制**；无 Swift → ObjC 的 layer 注册器 |
| **EGL / GL 库组合** | `libgl4es_114.dylib`（1225 个 `gl*` 符号 + `gl4es_GetProcAddress`）、`libEGL.framework/libEGL`、`libGLESv2.framework/libGLESv2` 已内置；主二进制 `LC_RPATH @executable_path/Runtime/renderers`；Amethyst 用的是自编译 `libtinygl4angle.dylib`（含 EGL 入口） | `gl_bridge.m` 的 `dlsym_EGL()` 改为 `dlopen("@rpath/libEGL.framework/libEGL", RTLD_GLOBAL)`；`org.lwjgl.opengl.libname` 设为 `libgl4es_114.dylib`；`glfwGetProcAddress` → `gl4es_GetProcAddress` → `eglGetProcAddress` → `dlsym` | **无 `libtinygl4angle.dylib`**；EGL `dlopen` 目标与 `EGL_RENDERABLE_TYPE` / `eglBindAPI` 必须按本项目库组合重写；MC 1.17+ 的 OpenGL 3.2 core 需 R3 补 `tinygl4angle` shim |
| **GLFW 兼容** | 3 套 LWJGL 的 `libglfw.dylib`、`libglfw_async.dylib`、`libopenal.dylib`、`libfreetype.dylib`、`libspirv-cross.dylib`（3.3.x 含 `libshaderc.dylib`）为 **macOS 构建（Cocoa/AppKit）**，iOS 不可加载；`liblwjgl.dylib`、`liblwjgl_opengl.dylib` 等为 iOS 构建 | patched `org.lwjgl.glfw.GLFW` Java 类 + 原生桥 `RegisterNatives` 提供 `pojav*` / `GLFW_invoke_*`；`-Djava.library.path` 指向仅含 iOS 安全 dylib 的目录，**绝不加载 macOS `libglfw.dylib`** | 需从 pinned commit 取 patched `GLFW.java` 等 7 个类并用 JDK 8 编译覆盖；Amethyst `CallbackBridge.java` 与 `input_bridge_v3.m` 存在 JNI 签名不一致（见 §3.4） |
| **输入桥** | `Runtime/InputBridge.swift` + `KeycodeMap.swift` 只做事件分发与契约映射（`injectionEnabled=false`）；R2.2 `fclce_bridge_input_push` 因 JVM 销毁而 Swift 侧不可达 | Swift 手势/键盘/手柄 → `fclce_amethyst_input_*` → `CallbackBridge_nativeSendKey/MouseButton/CursorPos/Scroll/ScreenSize` → `GLFW_invoke_*` 函数指针 → `CGraphics`/`GLFW.pollEvents()` → LWJGL 事件队列 | `KeycodeMap.glfwCode(for:)` 对入参 `lowercased()` 但表内含 camelCase 键（如 `shiftLeft`），会返回 nil，接入前须修正；`fclce.bridge` 自检桥需保留但不参与游戏输入 |
| **caciocavallo AWT** | 未接入；`Witch-Launcher/JDK-Java_iOS` JRE 是否含 Caciocavallo 未经核实 | `-Djava.awt.headless=false`、`-Dcacio.font.fontmanager=sun.awt.X11FontManager`、`-Dawt.toolkit=...CTCToolkit`、`-Xbootclasspath/a:libs_caciocavallo17/*.jar`、`--add-exports/--add-opens` 列表、`libawt_xawt.dylib` 拷入 `$JAVA_HOME/lib/` | 需在 CI 对 4 套 JRE 做存在性预检；缺则从 pinned commit 取 `JavaApp/libs/caciocavallo*` 与 `Natives/awt_xawt/{empty.m,xawt_fake.m}` 编译 stub |
| **`.minecraft` / 版本 / 资源 / 账户** | `MinecraftDirectoryLayout.defaultLayout` = `Paths.applicationSupportRoot/.minecraft`（纯路径规划）；`MinecraftLocalScanner`、`AssetIndexLoader`、`ClasspathBuilder`、`VersionInstallService` 已存在；`LaunchService.previewGameCommand` 的认证占位符恒为 `<REDACTED_AT_LAUNCH>` | `-Duser.home=Paths.applicationSupportRoot`、`-Duser.dir=<.minecraft>`、`AME_HOME` / `GAME_DIR` 环境变量、`Library/Application Support/minecraft` 软链；`PojavLauncher <username> <versionId>` 取 Amethyst 格式账户 JSON；真实 `accessToken` 仅启动时注入 | 须把 Swift `Account` 映射为 Amethyst `MinecraftAccount.load(args[0])` 可识别的 `accounts/<username>.json`，并确认 `Tools.DIR_GAME_NEW` 指向同一 `.minecraft` |
| **启动参数** | `LaunchService.assembleJvmArguments` 只拼沙盒系统属性与 `-Dfclce.*` 诊断；无 `-cp`、无主类、无版本参数 | Amethyst `JavaLauncher.m` 全套参数：`-XstartOnFirstThread`、`-Djava.system.class.loader=net.kdt.pojavlaunch.PojavClassLoader`、`-XX:+DisablePrimordialThreadGuardPages`、`-XX:-UseCompressedClassPointers`、`-Dorg.lwjgl.glfw.checkThread0=false`、`-Dorg.lwjgl.system.allocator=system`、`-Dorg.lwjgl.opengl.libname=libgl4es_114.dylib`、`-javaagent:patchjna_agent.jar=`（R3）、版本 `arguments.jvm_processed` | 需把 Swift 的 `ClasspathBuilder.resolve` / `MinecraftVersionManifest` 与 Amethyst `Tools.launchMinecraft` 对接，避免两套 classpath 语义冲突 |
| **dyld / 信号 / 内存** | 仅 `JliLauncher` 复位 5 个信号；无 `validateVirtualMemorySpace`、无 `open` hook、无 dyld bypass | `validateVirtualMemorySpace(allocmem)` mmap 探针；`hooked_open` 重定向 `/etc/resolv.conf`；R3 按需 `dyld_bypass_validation.m` / `dyld_patch_platform.m` | R2.3 不需要 dyld bypass（全部库随包签名）；R3 引入 JNA/外部原生库时再评估 |

---

## 3. 最小可运行移植方案（关键决策）

### 3.1 决策总览

| 决策点 | 结论 |
|---|---|
| 原生桥承载形式 | 编译为**独立第一方 dylib** `FCL-CE.app/Runtime/bridge/libfclceamethyst.dylib`（`-install_name @rpath/libfclceamethyst.dylib`），与 R2.2 `libfclcebridge.dylib` 并存；各自保留独立 `JNI_OnLoad`（HotSpot 按 library handle 分别调用，互不冲突） |
| Swift ↔ ObjC 通信 | **不引入 Xcode bridging header**；Swift 侧用 `dlopen("@rpath/libfclceamethyst.dylib", RTLD_NOW\|RTLD_GLOBAL)` + `dlsym` 取得 4 个 C 注册/输入函数（沿用 R2.2 `JniBridge.swift` 已验证模式），保证现有 `project.yml` 零改动即可接入 |
| 表面所有权 | Swift `MetalSurface` 增加 `.nativeBridgeGame` 模式：只配置 `CAMetalLayer`（`device` / `pixelFormat=.bgra8Unorm` / `drawableSize` / `contentsScale`），**停掉自有 `CADisplayLink` 与 shader pipeline**，由 MetalANGLE + `eglSwapBuffers` 独占呈现 |
| EGL `dlopen` 目标 | `gl_bridge.m` 的 `dlsym_EGL()` 从 `@rpath/libtinygl4angle.dylib` 改为 `@rpath/libEGL.framework/libEGL`（`RTLD_GLOBAL`），并预载 `@rpath/libGLESv2.framework/libGLESv2` 与 `@rpath/libgl4es_114.dylib`（`RTLD_GLOBAL`） |
| GL 渲染 API | `EGL_OPENGL_ES_API` + `EGL_OPENGL_ES3_BIT` + `EGL_CONTEXT_CLIENT_VERSION=3`；`org.lwjgl.opengl.libname = "libgl4es_114.dylib"`；LWJGL `glfwGetProcAddress` → `gl4es_GetProcAddress` → `eglGetProcAddress` → `dlsym(RTLD_DEFAULT)`。**R2.3 目标版本锁定 Minecraft ≤1.16.5（Java 8 + GL4ES 路径）**；1.17+ 需 R3 编译 `tinygl4angle.c` shim |
| GLFW 兼容 | **patched `org.lwjgl.glfw.GLFW` Java 类 + 原生桥 `RegisterNatives`**，不提供 iOS 版 `libglfw.dylib`；`-Djava.library.path` 指向仅含 iOS 安全 dylib 的目录，屏蔽 macOS `libglfw/libglfw_async/libopenal/libfreetype/libspirv-cross` |
| `SurfaceViewController.m` | **不整体移植**（43,503 B）；只把「触摸/键盘/手柄 → `CallbackBridge_nativeSend*`」约 300–400 行等价逻辑用 Swift `GameSurfaceInputController` 重写，避免拖入 `ControlLayout` / `CustomControls` / `PLLogOutputView` / `LauncherSplitViewController` 等 40+ UI 文件 |
| `dyld_bypass_validation.m` / `dyld_patch_platform.m` | **R2.3 不需要**（随包库已 `ldid -S`）；**R3 按需引入**（JNA / 模组外部 dylib）+ `fishhook.c` + `mach_excServer.c`，裁掉 iOS 26 PPL 分支 |
| `main_hook.m` | R2.3 只移植裁剪版 `fclce_hook_min.m`（`hooked_open` 的 resolv.conf 重定向 + `hooked_abort/exit` 日志，约 80 行，依赖 fishhook）；`hooked_dlopen` 与 `hooked_dlopen_26_ppl` 留到 R3 |
| `fclce.bridge` 自检桥 | **保留且不改导出**（R2.2 10 个符号校验继续通过）；游戏路径不调用 `NativeBridge.nativeShutdown()`；游戏输入走 `libfclceamethyst.dylib` 的 `CallbackBridge_nativeSend*`，与 `fclce.bridge.InputSink` 互不干扰 |

### 3.2 精确文件清单与规模估算

#### A. 必须移植 / 适配的 Amethyst 原生文件（`/tmp/amethyst/Natives/` 已下载，共 7 个文件 ≈ 70 KB）

| # | 上游文件（大小） | 移植产物（`Tools/native-bridge/src/`） | 保留 / 改造要点 |
|---|---|---|---|
| A1 | `Natives/JavaLauncher.m`（19,288 B） | `fclce_java_launcher.m`（≈ 11 KB） | **保留**：`validateVirtualMemorySpace`、`init_loadDefaultEnv`（`LD_LIBRARY_PATH=""`、`LIBGL_NOINTOVLHACK=1`、`LIBGL_NORMALIZE=1`、`MESA_GL_VERSION_OVERRIDE=4.1`、`HACK_IGNORE_START_ON_FIRST_THREAD=1`）、`libjli` 探测（Java 8 `lib/jli/libjli.dylib` vs 17+ `lib/libjli.dylib`）、14 参数 `JLI_Launch`、5 个 `signal(..., SIG_DFL)`、Caciocavallo 参数与 `--add-exports/--add-opens`、`-XX:-UseCompressedClassPointers`、`-Dorg.lwjgl.opengl.libname`。**改造**：删除 `DeviceGetJITFlags` / `JIT26*` / `init_bypassDyldLibValidation` / `LiveContainer` / `PLProfiles` / `showDialog` / `init_loadCustomJvmFlags`，改由 `fclce_launch_config.h` 结构体接收 Swift 传入的 `javaHome` / `gameDir` / `ameHome` / `renderer` / `allocmem` / `jvmArgs` / `mainClass` / `appArgs` |
| A2 | `Natives/egl_bridge.m`（3,649 B） | `fclce_egl_bridge.m`（≈ 4 KB） | **保留**：`JNI_LWJGL_changeRenderer`（加 `runtimeJavaVMPtr == NULL` 时改 `setenv("FCLCE_LWJGL_LIBNAME", ...)` 以支持无 JVM 的 R2.3 EGL 自检）、`pojavInit` / `pojavInitOpenGL` / `pojavSetWindowHint` / `pojavSwapBuffers` / `pojavMakeCurrent` / `pojavCreateContext` / `pojavSwapInterval` / `pojavTerminate`。**改造**：`RENDERER` 仅支持 `libgl4es_114.dylib`（R2.3）与 `libOSMesa.8.dylib`（R3 备选）；`dlopen("@rpath/%@", RTLD_GLOBAL)` 预载实际库；`clientAPI == GLFW_NO_API` 返回 `(__bridge void *)fclce_current_surface()`；`pojavInitOpenGL` 固定 `EGL_OPENGL_ES_API` 语义并调用 `gl4es_GetProcAddress` 校验 |
| A3 | `Natives/ctxbridges/gl_bridge.m`（6,093 B） | `fclce_gl_bridge.m`（≈ 6 KB） | **保留**：`eglGetDisplay(EGL_DEFAULT_DISPLAY)` → `eglInitialize` → `eglChooseConfig`（RGBA8888 + DEPTH24，`EGL_SURFACE_TYPE=EGL_WINDOW_BIT\|EGL_PBUFFER_BIT`）→ `eglGetConfigAttrib` → `eglBindAPI` → `eglCreateWindowSurface` → `eglCreateContext`（`EGL_CONTEXT_CLIENT_VERSION=3`）→ `eglMakeCurrent` / `eglSwapBuffers` / `eglSwapInterval` / `eglDestroy*` / `set_gl_bridge_tbl`。**改造**：① `dlsym_EGL()` 目标改 `dlopen("@rpath/libEGL.framework/libEGL", RTLD_GLOBAL)`；② `EGL_RENDERABLE_TYPE` 固定 `EGL_OPENGL_ES3_BIT`、`eglBindAPI(EGL_OPENGL_ES_API)`；③ `eglCreateWindowSurface` 的 `EGLNativeWindowType` 改 `(__bridge EGLNativeWindowType)fclce_current_surface()`，空则直接返回 NULL 并写 `gLastError`；④ 增加 `fclce_egl_selftest()` 导出（见 §3.8） |
| A4 | `Natives/input_bridge_v3.m`（22,494 B） | `fclce_input_bridge_v3.m`（≈ 15 KB） | **保留**：`JNI_OnLoad`（保存 `runtimeJavaVMPtr` + `JNI_OnLoadGLFW`）、`ADD_CALLBACK_WWIN` ×10、`handleFramebufferSizeJava`、`pojavPumpEvents` / `pojavRewindEvents`、`sendData` / `sendDataFloat`、`CallbackBridge_nativeSetInputReady` / `nativeSendChar` / `nativeSendCharMods` / `nativeSendCursorPos` / `nativeSendKey` / `nativeSendMouseButton` / `nativeSendScreenSize` / `nativeSendScroll`、`Java_org_lwjgl_glfw_CallbackBridge_nativeClipboard` / `nativeSetGrabbing` / `nativeIsGrabbing`、`Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos` / `nglfwGetCursorPosA` / `glfwSetCursorPos` / `nglfwSetShowingWindow`。**裁剪**：`registerOpenHandler`（forkAndExec / ProcessHandleImpl / CTCClipboard / CTCDesktopPeer）与 `hackFix18LWJGL` 在 R2.3 移除；`openURLGlobal` / `processPath` 移除；保留 `isGrabbing` 与 `keyDownBuffer` |
| A5 | `Natives/ios_uikit_bridge.m`（6,682 B） | `fclce_uikit_bridge.m`（≈ 2 KB） | **仅保留** `Java_net_kdt_pojavlaunch_uikit_UIKit_showError`（改为调用 Swift 日志/弹窗回调 C 函数 `fclce_show_error(title, message)`）与 `UIKit_accessClipboard`（`UIPasteboard.generalPasteboard`）；删除 `UIKit_launchMinecraftSurfaceVC` / `UIKit_returnToSplitView` / `launchInitialViewController` / `internal_showDialog` |
| A6 | `Natives/ctxbridges/osm_bridge.m`（4,015 B） | `fclce_osm_bridge.m`（≈ 4 KB，R3 可选） | 保留 `dlsym_OSMesa` / `osm_init_context` / `osm_make_current` / `osm_swap_buffers` / `set_osm_bridge_tbl`；`SurfaceViewController.surface.layer.contents` 改 `(__bridge id)fclce_current_surface()`；R2.3 不编入 dylib，避免无谓依赖 |
| A7 | `Natives/main_hook.m`（7,911 B） | `fclce_hook_min.m`（≈ 2 KB） | 仅 `hooked_open`（`/etc/resolv.conf` → `$AME_HOME/resolv.conf`）+ `hooked_abort` / `hooked_exit` 结构化日志；依赖 `fishhook.c`（BSD-3）。不含 `hooked_dlopen` / `hooked_dlopen_26_ppl` / `mach_excServer.c` |

> 已下载但不整体移植：`Natives/SurfaceViewController.m`（43,503 B，见 §3.1）、`Natives/main.m`（12,268 B，SwiftUI `@main` 已是入口，仅抽取 `init_setupMultiDir` 软链与 `init_redirectStdio` 脱敏管道到 Swift）、`Natives/CMakeLists.txt`（6,518 B）、`Makefile`（17,706 B，CI 改直调 `xcrun clang`）。

#### B. 必须从 pinned commit `f98c413` 拉取的头文件与辅助源码（本地 `/tmp/amethyst/` 未下载）

CI 用固定 commit 的源码归档 tarball + **SHA-256 锁定**一次拉取（不要逐文件 curl，也不要假设 Amethyst CI 可用）：

```
Natives/utils.h                       # RENDERER_NAME_*、runtimeJavaVMPtr/runtimeJNIEnvPtr、GLFW_invoke_*、events/eventCounter、ACTION_*/EVENT_TYPE_*
Natives/environ.h                     # egl_library 等结构定义
Natives/config.h.in                   # 仅需确认宏名，实际用第一方 fclce_native_config.h 替代
Natives/glfw_keycodes.h               # GLFW_KEY_* / GLFW_MOUSE_BUTTON_* / GLFW_MOD_* / GLFW_NO_API 等常量
Natives/JavaLauncher.h                # launchJVM / pJLI_Launch 声明（第一方改写）
Natives/SurfaceViewController.h       # 仅参考；第一方以 fclce_surface_registry.h 替代
Natives/ios_uikit_bridge.h            # CLIPBOARD_COPY / CLIPBOARD_PASTE / UIKit_accessClipboard
Natives/ctxbridges/bridge_tbl.h       # br_init / br_init_context / br_make_current / br_swap_buffers / br_terminate 等函数指针表
Natives/ctxbridges/gl_bridge.h        # gl_render_window_t / egl_library 依赖
Natives/ctxbridges/osmesa_internal.h  # 12,735 B（主理人已核实大小；R3 OSMesa 路径需要）
Natives/external/fishhook/{fishhook.c,fishhook.h}        # BSD-3
Natives/external/mesa/include/EGL/{egl.h,eglext.h}       # 若无则改用 Khronos EGL 1.4 公开头
Natives/external/mesa/include/GL/osmesa.h                # R3 OSMesa 路径
Natives/external/gl4es/{tinygl4angle.c,string_utils.c}   # R3 MC 1.17+ shim 备选
Natives/awt_xawt/{empty.m,xawt_fake.m}                   # Caciocavallo libawt_xawt.dylib stub
Natives/dyld_bypass_validation.m, Natives/dyld_patch_platform.m, Natives/external/mach/mach_excServer.c  # R3 可选
```

> 核对要求：拉取后 `grep -rn "Java_org_lwjgl_glfw_GLFW_" Natives/` 重新枚举上游实际 JNI 导出清单；`/tmp/amethyst/` 的 10 个文件里**没有** `Java_org_lwjgl_glfw_GLFW_pojav*` 定义（应在未下载的 `Natives/utils.m` 或其他文件中），本方案以**第一方 `RegisterNatives` 显式绑定**规避对上游符号命名的隐式依赖。

#### C. Amethyst Java 源码（CI `javac` 编译，源文件约 150 KB）

从 pinned commit `JavaApp/src/` 按 `JavaApp/Makefile` 全量编译，产出两个 jar 落入 `FCL-CE.app/Runtime/bridge/`：

| 产物 | 来源 | 说明 |
|---|---|---|
| `fclce-pojav-glfw.jar` | `JavaApp/src/lwjgl/org/lwjgl/glfw/{GLFW.java,CallbackBridge.java,Callbacks.java,GLFWNativeCocoa.java,GLFWNativeEGL.java,GLFWVulkan.java,GLFWWindowProperties.java}` + `JavaApp/libs/lwjgl/*.jar` 解包后覆盖 | 与 A4 / A2 的 JNI 符号一一对应；`-cp` 顺序必须**先于**版本自带 `lwjgl-glfw-*.jar` |
| `fclce-pojav-launcher.jar` | `JavaApp/src/launcher/net/kdt/pojavlaunch/{PojavLauncher.java,Tools.java,JAssets.java,JVersion.java,JAssetInfo.java,JMinecraftVersionList.java,LWJGLGLFWKeycode.java,PojavClassLoader.java,uikit/*,utils/*,value/*}` | 主类 `net.kdt.pojavlaunch.PojavLauncher`；`PojavLauncher.main` 签名 `args[0]=username, args[1]=versionId`；需要 `patchjna_agent.jar`（R3）与 `libs_caciocavallo*` |

> `JavaApp/Makefile` 使用 `$(BOOTJDK)/javac -XDignore.symbol.file`（`BOOTJDK=/usr/libexec/java_home -v 1.8`），因为 `PojavLauncher.java` 引用 `sun.font.FontUtilities`、`com.apple.eawt.Application`。**macOS 15 runner 默认无 JDK 8**，CI 必须用 `actions/setup-java@v4` 安装 Temurin 8 并设 `JAVA_HOME_8_X64`，用 `javac -source 8 -target 8 -XDignore.symbol.file`（class major 52）；不要把 `--release 8` 硬套到引用内部 API 的文件上。

#### D. 第一方新增 / 改造文件（FCL-CE 原创，约 25–30 KB）

| 路径 | 职责 |
|---|---|
| `Tools/native-bridge/scripts/fetch-amethyst.sh` | 固定 commit 归档下载 + SHA-256 校验 + 按需抽取 A/B/C 文件 |
| `Tools/native-bridge/scripts/build-native-bridge.sh` | `xcrun --sdk iphoneos clang` 编译 `libfclceamethyst.dylib` + `nm -gU` 导出符号自检 |
| `Tools/native-bridge/scripts/build-java-bridge.sh` | JDK 8 编译 patched GLFW + PojavLauncher 并打包 jar + 空 class / major 52 校验 |
| `Tools/native-bridge/config/fclce_native_config.h` | 替换 `config.h` 的 git 宏，定义 `FCLCE_AMETHYST_COMMIT`、`FCLCE_BRIDGE_API_VERSION` |
| `Tools/native-bridge/include/fclce_surface_registry.h` | `fclce_register_surface` / `fclce_current_surface` / `fclce_unregister_surface` / `fclce_set_surface_size` |
| `Tools/native-bridge/include/fclce_native_entry.h` | `fclce_amethyst_input_*` / `fclce_amethyst_launch_jvm` / `fclce_amethyst_egl_selftest` / `fclce_show_error` |
| `Tools/native-bridge/src/fclce_surface_registry.m` | 全局 `CAMetalLayer *` 原子注册器（主线程注册，渲染线程只读） |
| `Tools/native-bridge/src/fclce_glfw_jni.m` | `JNI_OnLoad` 调度 + `RegisterNatives` 把 patched `org.lwjgl.glfw.GLFW` 的 native 方法绑定到 `pojav*` / `CallbackBridge_nativeSend*`；`glfwGetProcAddress` 解析链 |
| `Tools/native-bridge/src/fclce_native_entry.m` | Swift → C 入口：`fclce_amethyst_input_key/mouse/scroll/size`、`fclce_amethyst_launch_jvm`、`fclce_amethyst_egl_selftest`、`fclce_show_error` |
| `Runtime/NativeSurfaceRegistry.swift` | `dlsym` 封装 `libfclceamethyst.dylib` 的 C 入口（无 bridging header） |
| `Runtime/JliGameLauncher.swift` | 常驻 JVM 启动器（复用 `JliSymbolTable` + `JvmProcessGate`，持久脱敏日志，不调用 `nativeShutdown`） |
| `Runtime/GameSurfaceInputController.swift` | SwiftUI 手势/键盘/触控板 → `fclce_amethyst_input_*` |
| `Runtime/GameSurfaceHostingView.swift`（改） | 增 `renderMode = .nativeBridgeGame` 分支，注册/注销 `CAMetalLayer` |
| `Runtime/MetalSurface.swift`（改） | 增 `.nativeBridgeGame`：`setupMetal()` 仅配置 layer，不建 shader pipeline、不启 `CADisplayLink` |
| `Runtime/KeycodeMap.swift`（改） | 修 `glfwCode(for:)` 大小写不一致，补 `keyDownBuffer` 需要的 GLFW 键码常量映射 |
| `Runtime/InputBridge.swift`（改） | 新增游戏输入监听注册（保持 `injectionEnabled=false` 的旧契约方法不变，新增 `attachGameInputSink`） |
| `Runtime/RuntimeBridge.swift`（改） | 新增 `runR23EglSelfCheck()` / `startGame(...)`；**R2.3 前 `status()` 与 `isGameRuntimeReady()` 仍保持 `.notIntegrated` / false**，真机 R3 通过后才切换 |
| `Features/Game/GameSurfaceView.swift`（新） | SwiftUI 游戏页，承载 `GameSurfaceHostingView` + 虚拟触控层 |
| `Features/Settings/RuntimeSelfCheckView.swift`（改） | 新增「R2.3 真实 EGL 上下文自检」按钮与结果展示 |
| `Core/Services/LaunchService.swift`（改） | 写 `AME_HOME/accounts/<username>.json`（0600）与 launch config，调用 `JliGameLauncher` |
| `Core/Services/AuthService.swift`（配合） | 真实 token 仅注入启动参数，不写日志 |
| `.github/workflows/build-ios.yml`（改） | 见 §5；`App/Info.plist` → `0.3.7` / `39` |

**规模汇总**：移植改造 Amethyst 原生源码 **7 个文件 ≈ 70 KB** + 需从 pinned commit 拉取的头文件/辅助源码 **≈ 25 KB** + 第一方新增/改造 ObjC/C **≈ 15 KB** + Java 源码（上游拉取）**≈ 150 KB**；合计第一方与移植原生代码约 **110 KB**，Java 约 **150 KB**，**不移植**的 `SurfaceViewController.m`（43.5 KB）与 `main.m`（12.3 KB）由 Swift 侧等价实现替代。

### 3.3 Swift UI 如何承载 `GameSurfaceHostingView` 并提供 `CAMetalLayer`

`MetalSurface` 已是 `override class var layerClass: AnyClass { CAMetalLayer.self }` 的 `UIView`。新增模式：

```swift
enum MetalRenderMode: String {
    case colorFrame
    case cubeSelfCheck
    case nativeBridgeGame   // R2.3 新增
}
```

- `GameSurfaceHostingView(rendererName: "libgl4es_114.dylib", renderMode: .nativeBridgeGame)`：
  1. `makeUIView`：创建 `MetalSurface`，设 `renderMode = .nativeBridgeGame`，调用 `attachRenderer(named:)` 与 `start()`。`start()` 在 `.nativeBridgeGame` 下只执行 `setupMetal()`（设置 `metalLayer.device = MTLCreateSystemDefaultDevice()`、`pixelFormat = .bgra8Unorm`、`contentsScale`、`drawableSize`、`isOpaque = true`、`framebufferOnly = true`），**不创建 `CADisplayLink`、不编译 shader、不调用 `renderFrame`**。
  2. 同一主线程调用 `NativeSurfaceRegistry.shared.register(layer: surface.metalLayer, width: w, height: h)` → `fclce_register_surface((__bridge CAMetalLayer *)layer, w, h)`；`w/h` 为偶数物理像素（`round(frame.width * contentsScale)`，对齐 Amethyst `updateSavedResolution` 的偶数约束）。
  3. `updateUIView`：`fclce_set_surface_size(w, h)` + `CallbackBridge_nativeSendScreenSize(w, h)`（触发 `GLFW_invoke_FramebufferSize` / `GLFW_invoke_WindowSize` 与 `GLFW.internalWindowSizeChanged`）。
  4. `dismantleUIView`：`fclce_unregister_surface()`，停止 `MetalSurface`（此时仅释放 layer 引用，不拆 EGL 上下文；EGL 上下文由 `pojavTerminate` 释放）。
- `fclce_surface_registry.m` 用 `_Atomic(CAMetalLayer *)`（或 `pthread_mutex` + `__bridge`）保存 layer；`fclce_current_surface()` 供 `gl_bridge.m` 与 `osm_bridge.m` 调用。
- **关键约束**：`eglCreateWindowSurface` 的 `EGLNativeWindowType` 必须是这个 `CAMetalLayer`；MetalANGLE 内部通过 `CAMetalLayer.nextDrawable()` 呈现，`eglSwapBuffers` 即提交一帧。iOS 前后台切换时 `MetalSurface` 的 `pauseForBackground` / `resumeForForeground` 只暂停事件泵，不销毁 layer；内存警告时记录并上报，不静默重建上下文。

### 3.4 JNI 符号与 Java 类契约

#### 3.4.1 由 `libfclceamethyst.dylib` 导出的 JNI 符号

**A. `RegisterNatives` 绑定（在 `fclce_glfw_jni.m` 的 `JNI_OnLoad` 中，针对 patched `org.lwjgl.glfw.GLFW`）**

| Java native 方法 | JNI 签名 | C 实现 |
|---|---|---|
| `pojavInit` | `(Z)I` | `pojavInit(BOOL useStackQueue)` |
| `pojavInitOpenGL` | `()I` | `pojavInitOpenGL()` |
| `pojavSetWindowHint` | `(II)V` | `pojavSetWindowHint(int hint, int value)` |
| `pojavCreateContext` | `(J)J` | `pojavCreateContext(basic_render_window_t *)` |
| `pojavMakeCurrent` | `(J)V` | `pojavMakeCurrent(...)` |
| `pojavSwapBuffers` | `()V` | `pojavSwapBuffers()` |
| `pojavSwapInterval` | `(I)V` | `pojavSwapInterval(int)` |
| `pojavTerminate` | `()V` | `pojavTerminate()` |
| `pojavPumpEvents` | `(J)V` | `pojavPumpEvents(void *)` |
| `pojavRewindEvents` | `()V` | `pojavRewindEvents()` |
| `nglfwSetShowingWindow` | `(J)V` | `Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow` |
| `nglfwGetCursorPos` | `(JLjava/nio/ByteBuffer;Ljava/nio/ByteBuffer;)V` | `Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos` |
| `nglfwGetCursorPosA` | `(J[D[D)V` | `Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA` |
| `glfwSetCursorPos` | `(JDD)V` | `Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos` |
| `nglfwSet{Callback}Callback` ×10 | `(JJ)J` | `ADD_CALLBACK_WWIN`：`Char` / `CharMods` / `CursorEnter` / `CursorPos` / `FramebufferSize` / `Key` / `MouseButton` / `Scroll` / `WindowPos` / `WindowSize` |
| `glfwGetProcAddress`（若 patched GLFW 声明） | `(Ljava/lang/CharSequence;)J` | `fclce_glfw_get_proc_address`：优先 `gl4es_GetProcAddress`，再 `eglGetProcAddress`，再 `dlsym(RTLD_DEFAULT)` |

**B. `JNIEXPORT` 命名导出（与 Amethyst `input_bridge_v3.m` / `ios_uikit_bridge.m` 一致）**

```
Java_org_lwjgl_glfw_CallbackBridge_nativeClipboard
Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing
Java_org_lwjgl_glfw_CallbackBridge_nativeIsGrabbing
Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow
Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos
Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA
Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos
Java_org_lwjgl_glfw_GLFW_nglfwSetCharCallback ... (×10)
Java_net_kdt_pojavlaunch_uikit_UIKit_showError
JNI_OnLoad / JNI_OnUnload
```

**C. 已发现的契约不一致（必须在移植时对齐，禁止照搬）**

已下载的 `JavaApp/src/lwjgl/org/lwjgl/glfw/CallbackBridge.java` 声明：
```java
public static native String nativeClipboard(int action, byte[] copy); // (I[B)Ljava/lang/String;
public static native void nativeSetGrabbing(boolean grab);            // (Z)V
```
但 `Natives/input_bridge_v3.m` 的实现签名是：
```c
Java_org_lwjgl_glfw_CallbackBridge_nativeClipboard(JNIEnv*, jclass, jint action, jstring copySrc) -> jstring  // (ILjava/lang/String;)Ljava/lang/String;
Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing(JNIEnv*, jclass, jboolean grabbing, jfloat xset, jfloat yset)  // (ZFF)V
```
`UIKit_accessClipboard` 的 copy 分支也按 `jbyteArray` 读取，与 `jstring` 不符。**工程动作**：第一方 patched `CallbackBridge.java` 以 C 侧为准改成 `nativeClipboard(ILjava/lang/String;)Ljava/lang/String;` 与 `nativeSetGrabbing(ZFF)V`、`nativeIsGrabbing()Z`，并统一 `UIKit_accessClipboard` 参数为 `jstring`；CI 用 `javap -s` 导出 JNI 描述符与 `nm -gU` 做契约一致性断言。若上游完整源码中另有 `RegisterNatives` 覆盖，以实际拉到的 pinned commit 为准并记录差异。

#### 3.4.2 Swift 侧 `.minecraft` / `ClasspathBuilder` / 账户协同

- **统一目录坐标**（与 `MinecraftDirectoryLayout.defaultLayout` 完全一致）：
  - `AME_HOME` = `Paths.applicationSupportRoot`（`.../Application Support/FCL-CE`）
  - `GAME_DIR` = `AME_HOME/.minecraft`
  - `-Duser.home=AME_HOME`、`-Duser.dir=GAME_DIR`
  - 按 Amethyst `main.m:init_setupMultiDir` 建软链：`AME_HOME/Library/Application Support/minecraft` → `AME_HOME/.minecraft`（保证 `Tools.DIR_GAME_NEW` 无论采用哪种解析都落到同一目录）
- **账户交接**：Swift `LaunchService` 把所选 `Account`（`playerName` / `identifier` / `accessToken`）写成 Amethyst `MinecraftAccount.load(args[0])` 可识别的 `AME_HOME/accounts/<username>.json`（权限 0600），并把 `<username>`、`<versionId>` 作为 `PojavLauncher.main` 的 `args[0]` / `args[1]`。
- **版本与 classpath**：R3 的 classpath 由 Amethyst `Tools.launchMinecraft` 按其版本 JSON 与 `libraries` 目录展开（Swift 侧 `ClasspathBuilder.resolve` 作为预检与依赖下载/校验来源，不重复拼 `-cp` 造成两套语义冲突）；`LaunchService.previewGameCommand` 的 `<REDACTED_AT_LAUNCH>` 预览逻辑保持不变，仅真实启动路径注入 token。
- **`-Djava.library.path`**：指向第一方准备好的 `AME_HOME/natives-ios/`（从 `Runtime/lwjgl/<ver>/natives/` 只挑 iOS 构建的 `liblwjgl*.dylib`，排除 macOS `libglfw*.dylib` / `libopenal.dylib` / `libfreetype.dylib` / `libspirv-cross.dylib`），或直接使用 `Runtime/bridge/` 让 `System.load` 显式加载 `libfclceamethyst.dylib`。

### 3.5 EGL / GL 渲染链与 `org.lwjgl.opengl.libname`

```
Swift MetalSurface(CAMetalLayer)
        │  fclce_register_surface(CAMetalLayer*)
        ▼
fclce_surface_registry.m  ── fclce_current_surface() ──▶ gl_bridge.m
                                                          │ dlopen("@rpath/libEGL.framework/libEGL", RTLD_GLOBAL)
                                                          │ dlopen("@rpath/libGLESv2.framework/libGLESv2", RTLD_GLOBAL)
                                                          │ dlopen("@rpath/libgl4es_114.dylib", RTLD_GLOBAL)
                                                          ▼
                       eglGetDisplay(EGL_DEFAULT_DISPLAY) → eglInitialize → eglChooseConfig
                       (RGBA8888 + DEPTH24, EGL_RENDERABLE_TYPE=EGL_OPENGL_ES3_BIT)
                       → eglBindAPI(EGL_OPENGL_ES_API)
                       → eglCreateWindowSurface(display, config, (__bridge EGLNativeWindowType)CAMetalLayer*, NULL)
                       → eglCreateContext(display, config, EGL_NO_CONTEXT, {EGL_CONTEXT_CLIENT_VERSION:3})
                       → eglMakeCurrent
                       ▼
           LWJGL org.lwjgl.opengl.libname = "libgl4es_114.dylib"
           GL.create() → glfwGetProcAddress → gl4es_GetProcAddress → eglGetProcAddress → dlsym
                       ▼
           Minecraft gl*  ──▶ libgl4es_114.dylib (1225 个 gl* 符号)
                              → libGLESv2.framework/libGLESv2 → libEGL.framework/libEGL (Metal) → CAMetalLayer
                       ▼
           eglSwapBuffers() 呈现
```

- **为什么不用 `@rpath/libtinygl4angle.dylib`**：本项目没有该库，也不得 `install_name_tool` 修改第三方 Mach-O；`libgl4es_114.dylib` 本身已用 `@rpath/libEGL.framework/libEGL` 与 `@rpath/libGLESv2.framework/libGLESv2`（主二进制 `LC_RPATH @executable_path/Runtime/renderers` 已覆盖），直接 `dlopen` 这两个框架二进制即可拿到全部 EGL 入口。
- **`libfclceamethyst.dylib` 自身 rpath**：编译时补 `-Wl,-rpath,@loader_path/../renderers` 与 `-Wl,-rpath,@executable_path/Runtime/renderers`，确保从 dylib 发起的 `@rpath/libEGL.framework/libEGL` 也能解析。
- **`gl_bridge.m` 的 `angleDesktopGL` 分支**：R2.3 固定为 `NO`（GLES3 路径）；若 R3 编译 `tinygl4angle.c` shim（`-framework libEGL -framework libGLESv2`） serving MC 1.17+，再打开 `EGL_OPENGL_BIT` + `eglBindAPI(EGL_OPENGL_API)` 分支并把 `libname` 改为 shim 名。
- **OSMesa/Zink 备选**：`libOSMesa.8.dylib` + `libglapi.0.dylib` + `libMoltenVK.dylib` 已在包内，`osm_bridge.m` 保留供 R3 性能/兼容兜底；R2.3 不启用。

### 3.6 GLFW 兼容：绕开 macOS `libglfw.dylib`

**选「patched `org.lwjgl.glfw.GLFW` Java 类 + 原生桥」，不选「提供 iOS 版 `libglfw.dylib`」**，理由：

1. Amethyst 已经以 patched `GLFW.java`（PojavLauncher 路线）证明了该契约与 Minecraft 1.x 窗口/输入 API 的完整对接；自研/交叉编译 iOS Cocoa-free `libglfw.dylib` 工作量与风险显著更高。
2. `-Djava.library.path` 可控：只要不把 macOS `libglfw.dylib` 放进去，LWJGL `GLFW` 静态初始化中的 `System.loadLibrary("glfw")` 就不会触发（patched `GLFW.java` 中该调用已移除/替换），`liblwjgl.dylib` / `liblwjgl_opengl.dylib`（iOS 构建）仍可正常加载。
3. `GLFW_invoke_*` 回调由 Java `glfwSetKeyCallback` 等设置后，原生侧直接保存函数指针并在 `pojavPumpEvents` 中调用（Amethyst `input_bridge_v3.m:ADD_CALLBACK_WWIN`），与 LWJGL 3 的 `Callbacks` 层完全兼容。

**CI 强制校验**：`fclce-pojav-glfw.jar` 在 `-cp` 中位于所有版本 `lwjgl-glfw-*.jar` 之前；`javap -p -cp fclce-pojav-glfw.jar org.lwjgl.glfw.GLFW` 确认 `pojav*` 与 `nglfwSet*Callback` 方法齐全；`Runtime/GraphicsBridge.swift` 的 macOS 平台告警文案在 R3 真机通过前保持不变。

### 3.7 Caciocavallo AWT 与启动参数协同

- **CI 预检**：对 4 套 JRE 执行
  ```bash
  for jre in "$RT"/java_runtimes/java-*-openjdk; do
    find "$jre" \( -name '*cacio*.jar' -o -name 'libawt_xawt.dylib' \) -print
  done
  ```
  若 Java 8 / 17 缺 Caciocavallo，从 pinned commit `JavaApp/libs/caciocavallo/*.jar` 与 `JavaApp/libs/caciocavallo17/*.jar` 拷入 `FCL-CE.app/Runtime/bridge/libs_caciocavallo/` 与 `libs_caciocavallo17/`，并用 `Natives/awt_xawt/{empty.m,xawt_fake.m}` 编译 `libawt_xawt.dylib` 拷入所选 JRE 的 `lib/`（Amethyst `JavaLauncher.m:195-205` 的等价逻辑）。
- **JVM 参数（按 Java 8 / 17 分支，源自 `JavaLauncher.m`）**：
  - 通用：`-XstartOnFirstThread -Xms128M -Xmx<allocmem>M -Djava.home=<javaHome> -Duser.home=<AME_HOME> -Duser.dir=<GAME_DIR> -Duser.timezone=<tz> -DUIScreen.maximumFramesPerSecond=60 -Dorg.lwjgl.glfw.checkThread0=false -Dorg.lwjgl.system.allocator=system -Dlog4j2.formatMsgNoLookups=true -Dorg.lwjgl.opengl.libname=libgl4es_114.dylib -Dorg.lwjgl.vulkan.libname=libMoltenVK.dylib -XX:+UnlockExperimentalVMOptions -XX:+DisablePrimordialThreadGuardPages -XX:-UseCompressedClassPointers -Dfml.earlyprogresswindow=false`
  - AWT：`-Djava.awt.headless=false -Dcacio.font.fontmanager=sun.awt.X11FontManager -Dcacio.font.fontscaler=sun.font.FreetypeFontScaler -Dcacio.managed.screensize=<w>x<h> -Dswing.defaultlaf=javax.swing.plaf.metal.MetalLookAndFeel`
  - Java 8：`-Dawt.toolkit=net.java.openjdk.cacio.ctc.CTCToolkit -Djava.awt.graphicsenv=net.java.openjdk.cacio.ctc.CTCGraphicsEnvironment -Xbootclasspath/p:<libs_caciocavallo/*.jar>`
  - Java 17+：`-Djava.system.class.loader=net.kdt.pojavlaunch.PojavClassLoader -Dawt.toolkit=com.github.caciocavallosilano.cacio.ctc.CTCToolkit -Djava.awt.graphicsenv=com.github.caciocavallosilano.cacio.ctc.CTCGraphicsEnvironment -Xbootclasspath/a:<libs_caciocavallo17/*.jar>` + `JavaLauncher.m:306-330` 的全部 `--add-exports` / `--add-opens`
  - `-cp`：`FCL-CE.app/Runtime/bridge/*:<版本客户端 jar>:<版本 libraries/*.jar>`；主类 `net.kdt.pojavlaunch.PojavLauncher`；程序参数 `<username> <versionId>`。
- **内存**：`allocmem = min(options.heapMaximumMB, round(physicalMemory_MB * 0.25))`（有 `increased-memory-limit` 且真实生效时可上调至 0.4，但以 `validateVirtualMemorySpace(allocmem)` mmap 探针通过为准；失败即报错退出，不静默降堆）。

### 3.8 输入链与 `fclce.bridge` 自检桥保留策略

```
SwiftUI 手势 / UIKey / GCMouse / GCController
   │  InputBridge.shared.send(InputEvent)  （保留原分发与统计，供 M4 自检与日志）
   ▼
GameSurfaceInputController （注册为 InputBridge listener，仅游戏态激活）
   │  KeycodeMap.glfwCode(for:) → GLFW keycode（修大小写 bug）
   ▼
NativeSurfaceRegistry → fclce_amethyst_input_key / mouse / scroll / size / grab
   ▼
CallbackBridge_nativeSendKey / nativeSendMouseButton / nativeSendCursorPos / nativeSendScroll / nativeSendScreenSize
   │  events[] 环形队列 + atomic eventCounter（input_bridge_v3.m:sendData）
   ▼
patched GLFW.glfwPollEvents() → pojavPumpEvents(window) → GLFW_invoke_{Key,MouseButton,CursorPos,Scroll,FramebufferSize}
   ▼
LWJGL Callbacks → Minecraft 输入队列
```

- `fclce.bridge.{NativeBridge,InputSink,GraphicsBridgeProbe}` 与 `Runtime/bridge/libfclcebridge.dylib` **完整保留**，R2.2 的 10 个导出符号校验与自检按钮继续可用；游戏启动时不调用 `NativeBridge.nativeShutdown()`，避免两桥争用 `JavaVM`。
- `fclce_bridge_input_push` 可作为 R2.3 常驻 JVM 后的输入回环对照探针；真实游戏输入走上面的 `CallbackBridge_nativeSend*` 路径，因为后者直接驱动 `GLFW_invoke_*`，延迟更低且与 Amethyst 一致。

### 3.9 类图（Mermaid classDiagram）

```mermaid
classDiagram
    class GameSurfaceHostingView {
        +String rendererName
        +MetalRenderMode renderMode
        +makeUIView() MetalSurface
        +updateUIView(uiView)
        +dismantleUIView(uiView)
    }
    class MetalSurface {
        +MetalRenderMode renderMode
        +CAMetalLayer metalLayer
        +setupMetal() Bool
        +start()
        +stop()
    }
    class NativeSurfaceRegistry {
        +register(layer, width, height)
        +setSurfaceSize(width, height)
        +unregister()
        +eglSelfCheck() String
        +pushInput(kind, code, x, y)
    }
    class JliGameLauncher {
        +launchGame(config) Result
        +terminate()
    }
    class GameSurfaceInputController {
        +attach()
        +detach()
        +handle(event)
    }
    class RuntimeBridge {
        +runR23EglSelfCheck() String
        +startGame(profile, options, account)
        +capability() RuntimeCapability
    }
    class LaunchService {
        +prepareAccountFile(account)
        +assembleNativeArgs(profile, options)
    }
    class FclNativeBridgeDylib {
        +fclce_register_surface()
        +fclce_current_surface()
        +fclce_amethyst_input_key()
        +fclce_amethyst_egl_selftest()
        +JNI_OnLoad()
    }
    class JavaLauncherNative {
        +validateVirtualMemorySpace()
        +launchJVM() Int32
    }
    class EglBridgeNative {
        +pojavInitOpenGL() Int32
        +pojavCreateContext() VoidPtr
        +pojavSwapBuffers()
        +JNI_LWJGL_changeRenderer()
    }
    class GlBridgeNative {
        +dlsym_EGL()
        +gl_init_context()
        +gl_make_current()
        +gl_swap_buffers()
    }
    class InputBridgeV3Native {
        +JNI_OnLoad()
        +pojavPumpEvents()
        +CallbackBridge_nativeSendKey()
        +CallbackBridge_nativeSendMouseButton()
    }
    class PojavLauncherJava {
        +main(args)
        +launchMinecraft(args)
    }
    class PatchedGLFWJava {
        +pojavInit()
        +pojavCreateContext()
        +glfwPollEvents()
        +glfwGetProcAddress()
    }

    GameSurfaceHostingView --> MetalSurface : UIViewRepresentable
    MetalSurface --> NativeSurfaceRegistry : CAMetalLayer 注册
    NativeSurfaceRegistry --> FclNativeBridgeDylib : dlsym C API
    InputBridgeV3Native --> PatchedGLFWJava : GLFW_invoke_* 回调
    GameSurfaceInputController --> NativeSurfaceRegistry : InputEvent
    LaunchService --> JliGameLauncher : javaHome/args/env
    JliGameLauncher --> JavaLauncherNative : JLI_Launch (14 参数, 常驻线程)
    JavaLauncherNative --> PojavLauncherJava : net.kdt.pojavlaunch.PojavLauncher
    PojavLauncherJava --> PatchedGLFWJava : GLFW.create / pollEvents
    PatchedGLFWJava --> EglBridgeNative : pojav* (RegisterNatives)
    EglBridgeNative --> GlBridgeNative : br_init_context / br_swap_buffers
    FclNativeBridgeDylib --> EglBridgeNative : fclce_amethyst_egl_selftest
    RuntimeBridge --> JliGameLauncher
    RuntimeBridge --> NativeSurfaceRegistry
```

---

## 4. 完整调用时序（Mermaid sequenceDiagram）

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant UI as SwiftUI (LaunchView / RuntimeSelfCheckView)
    participant LS as LaunchService
    participant GSV as GameSurfaceHostingView / MetalSurface
    participant NSR as NativeSurfaceRegistry.swift
    participant Dylib as libfclceamethyst.dylib (C/ObjC)
    participant JL as JliGameLauncher.swift
    participant JLI as libjli.dylib / JLI_Launch
    participant PL as Java: net.kdt.pojavlaunch.PojavLauncher
    participant GLFW as Java: patched org.lwjgl.glfw.GLFW
    participant EGL as egl_bridge.m / gl_bridge.m
    participant MA as libEGL + libGLESv2 + libgl4es_114
    participant CAM as CAMetalLayer (Metal)
    participant IB as InputBridge.swift / GameSurfaceInputController
    participant IV3 as input_bridge_v3.m / CallbackBridge

    U->>UI: 点击「启动游戏」
    UI->>LS: launch(profileId, profiles, options)
    LS->>LS: 校验 .minecraft/versions/<id>.json、客户端 jar、libraries、assets
    LS->>LS: 写 accounts/<username>.json (0600) 与 launch-config（含 AME_HOME/GAME_DIR/renderer）
    LS->>GSV: present GameSurfaceView(renderMode=.nativeBridgeGame)
    GSV->>CAM: setupMetal(): device / pixelFormat=bgra8Unorm / drawableSize
    GSV->>NSR: register(layer, w, h)
    NSR->>Dylib: dlsym(fclce_register_surface) → fclce_register_surface(CAMetalLayer*, w, h)
    NSR->>Dylib: fclce_amethyst_input_size(w, h) → CallbackBridge_nativeSendScreenSize
    LS->>IB: attachGameInputSink()
    LS->>JL: launchGame(javaHome, jvmArgs, cp, "net.kdt.pojavlaunch.PojavLauncher", [username, versionId])
    JL->>JL: JvmProcessGate.tryReserveVM() + 持久脱敏 latestlog.txt + signal(SIG_DFL)
    JL->>Dylib: dlopen(libjli, RTLD_NOW|RTLD_GLOBAL) / dlsym("JLI_Launch")
    JL->>JLI: 后台线程阻塞调用 14 参数 JLI_Launch (JVM 常驻)
    JLI->>PL: main([username, versionId])
    PL->>PL: Beans.setDesignTime(true) / 加载 Caciocavallo / Tools.getVersionInfo / MinecraftAccount.load
    PL->>PL: 经 DIR_GAME_NEW → .minecraft 读取版本 JSON 与资源
    PL->>GLFW: GLFW.create() / glfwWindowHint / glfwCreateWindow
    GLFW->>Dylib: pojavInit(useStackQueue) / pojavSetWindowHint / pojavCreateContext
    Dylib->>EGL: pojavInitOpenGL(): setenv(RENDERER=libgl4es_114.dylib) + JNI_LWJGL_changeRenderer
    EGL->>Dylib: dlopen("@rpath/libEGL.framework/libEGL", RTLD_GLOBAL)<br/>dlopen("@rpath/libGLESv2.framework/libGLESv2", RTLD_GLOBAL)<br/>dlopen("@rpath/libgl4es_114.dylib", RTLD_GLOBAL)
    EGL->>CAM: fclce_current_surface() 取回 CAMetalLayer
    EGL->>MA: eglGetDisplay → eglInitialize → eglChooseConfig(ES3, RGBA8888+DEPTH24)
    EGL->>MA: eglBindAPI(EGL_OPENGL_ES_API)
    EGL->>MA: eglCreateWindowSurface(display, config, (__bridge EGLNativeWindowType)CAMetalLayer, NULL)
    MA-->>EGL: EGLSurface (绑定 CAMetalLayer)
    EGL->>MA: eglCreateContext(display, config, EGL_NO_CONTEXT, {CLIENT_VERSION:3})
    MA-->>EGL: EGLContext
    EGL->>MA: eglMakeCurrent(display, surface, surface, context)
    EGL-->>GLFW: pojavCreateContext 返回 context 指针
    GLFW->>MA: GL.create() → glfwGetProcAddress → gl4es_GetProcAddress → eglGetProcAddress → dlsym
    GLFW->>IV3: nglfwSetKeyCallback / MouseButton / CursorPos / FramebufferSize 等 → 保存 GLFW_invoke_*
    GLFW->>IV3: CallbackBridge_nativeSetInputReady(YES) + nativeSetGrabbing
    loop 每帧游戏循环
        U->>IB: 触摸 / 键盘 / 手柄事件
        IB->>Dylib: fclce_amethyst_input_key/mouse/scroll → CallbackBridge_nativeSend*
        Dylib->>IV3: sendData(EVENT_TYPE_*, ...) / cursorX,cursorY
        GLFW->>IV3: glfwPollEvents() → pojavPumpEvents(window)
        IV3->>GLFW: GLFW_invoke_Key / MouseButton / CursorPos / Scroll / FramebufferSize
        GLFW->>PL: Minecraft 处理输入与游戏逻辑
        PL->>MA: gl* 绘制 → libgl4es_114 → libGLESv2 → MetalANGLE
        PL->>GLFW: glfwSwapBuffers() → pojavSwapBuffers() → gl_swap_buffers()
        GLFW->>MA: eglSwapBuffers(display, surface)
        MA->>CAM: MetalANGLE 提交 drawable 到 CAMetalLayer
    end
    Note over JL,JLI: 游戏退出时 JLI_Launch 才返回；<br/>全过程不调用 NativeBridge.nativeShutdown()
```

**R2.3 无 JVM 的真实 EGL 自检子时序**（同一组 C 函数，不占用 `JvmProcessGate`）：

```mermaid
sequenceDiagram
    autonumber
    actor U as 用户
    participant UI as RuntimeSelfCheckView
    participant GSV as GameSurfaceHostingView(.nativeBridgeGame)
    participant NSR as NativeSurfaceRegistry.swift
    participant Dylib as libfclceamethyst.dylib
    participant EGL as egl_bridge.m / gl_bridge.m
    U->>UI: 点击「R2.3 真实 EGL 上下文自检」
    UI->>GSV: 创建承载视图并注册 CAMetalLayer
    GSV->>NSR: register(layer, w, h)
    NSR->>Dylib: fclce_amethyst_egl_selftest()
    Dylib->>EGL: pojavInit(NO) → pojavInitOpenGL() → pojavCreateContext(NULL)
    EGL->>EGL: eglCreateWindowSurface + eglCreateContext + eglMakeCurrent
    Dylib->>EGL: glGetString(GL_VERSION) / glGetString(GL_RENDERER) / glGetString(GL_VENDOR)<br/>glClearColor + glClear + pojavSwapBuffers()
    Dylib-->>UI: FCLCE_EGL_SELFTEST_OK gl_version=... gl_renderer=... egl_vendor=... surface=CAMetalLayer
    Dylib->>EGL: pojavTerminate() (eglDestroySurface / eglDestroyContext / eglTerminate)
    Note over UI,Dylib: 仅证明表面/EGL/GL 链真实可用；<br/>未启动 JVM、未加载游戏、仍不能进游戏、未真机验证
```

---

## 5. CI 构建方案

现有 `.github/workflows/build-ios.yml`（`macos-15`）保持「asset 禁签名 + 手动 Payload + ldid」路径不变，按顺序插入以下步骤。

### 5.1 新增步骤

**Step N1 — `Fetch pinned Amethyst native bridge sources (f98c413)`**（放在 `Fetch embedded runtime assets` 之后）

```bash
set -euo pipefail
AMETHYST_COMMIT="f98c4133c72d39e06ceac42b57cc4477c52105fc"
AMETHYST_ARCHIVE_SHA="<在首次成功拉取后锁定的归档 SHA-256>"
curl -fL --retry 3 -o build/amethyst.tar.gz \
  "https://github.com/AngelAuraMC/Amethyst-iOS/archive/${AMETHYST_COMMIT}.tar.gz"
echo "${AMETHYST_ARCHIVE_SHA}  build/amethyst.tar.gz" | shasum -a 256 -c -
mkdir -p native-bridge/amethyst
tar -xzf build/amethyst.tar.gz -C native-bridge/amethyst --strip-components=1
# 校验 GPL-3.0 LICENSE 大小（35156 B）与关键文件存在
test "$(stat -f%z native-bridge/amethyst/LICENSE)" -eq 35156
cp native-bridge/amethyst/LICENSE runtime-build/runtime/licenses/AMETHYST-GPL-3.0.txt
bash Tools/native-bridge/scripts/fetch-amethyst.sh native-bridge/amethyst
```

> 不调用 Amethyst 自身 GitHub Actions（近期连续失败），只固定拉取 commit 源码；归档 SHA-256 在工程实现时锁定一次并写入脚本，禁止浮动 `main`。

**Step N2 — `Setup JDK 8 for patched Java launcher`**

```yaml
- uses: actions/setup-java@v4
  with:
    distribution: temurin
    java-version: '8'
```

**Step N3 — `Build patched Java launcher & GLFW jars`**

```bash
set -euo pipefail
bash Tools/native-bridge/scripts/build-java-bridge.sh \
  native-bridge/amethyst/JavaApp \
  runtime-build/runtime/bridge
# 脚本内：javac -source 8 -target 8 -XDignore.symbol.file 编译 patched GLFW 与 launcher 全部 .java；
# 检查无 0 字节 .class；javap -verbose 确认 major version: 52；
# jar -cf fclce-pojav-glfw.jar / fclce-pojav-launcher.jar；
# javap -s 导出 CallbackBridge / GLFW native 描述符与 §3.4 契约比对。
```

**Step N4 — `Build Amethyst port native bridge dylib (R2.3)`**（放在 `Build first-party JNI bridge dylib (R2.2)` 之后）

```bash
set -euo pipefail
SDK=$(xcrun --sdk iphoneos --show-sdk-path)
mkdir -p runtime-build/runtime/bridge build
xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" \
  -dynamiclib -Os -fobjc-arc -fcommon \
  -install_name @rpath/libfclceamethyst.dylib \
  -ITools/graphics-bridge/include \
  -Inative-bridge/amethyst/Natives \
  -Inative-bridge/amethyst/Natives/ctxbridges \
  -ITools/native-bridge/include \
  -ITools/native-bridge/config \
  -Wl,-rpath,@loader_path/../renderers \
  -Wl,-rpath,@executable_path/Runtime/renderers \
  Tools/native-bridge/src/fclce_surface_registry.m \
  Tools/native-bridge/src/fclce_glfw_jni.m \
  Tools/native-bridge/src/fclce_native_entry.m \
  Tools/native-bridge/src/fclce_hook_min.m \
  Tools/native-bridge/src/fclce_java_launcher.m \
  Tools/native-bridge/src/fclce_egl_bridge.m \
  Tools/native-bridge/src/fclce_gl_bridge.m \
  Tools/native-bridge/src/fclce_input_bridge_v3.m \
  Tools/native-bridge/src/fclce_uikit_bridge.m \
  native-bridge/amethyst/Natives/external/fishhook/fishhook.c \
  -framework Foundation -framework UIKit -framework QuartzCore \
  -framework CoreGraphics -framework CoreFoundation -framework CoreMotion \
  -framework GameController -framework AVFoundation -framework Security \
  -framework SystemConfiguration \
  -o runtime-build/runtime/bridge/libfclceamethyst.dylib

# 导出符号自检（nm 输出带前导下划线）
nm -gU runtime-build/runtime/bridge/libfclceamethyst.dylib > build/amethyst_bridge_exports.txt
for sym in _JNI_OnLoad _pojavInit _pojavInitOpenGL _pojavCreateContext \
           _pojavMakeCurrent _pojavSwapBuffers _pojavSwapInterval _pojavTerminate \
           _pojavPumpEvents _pojavRewindEvents \
           _Java_org_lwjgl_glfw_CallbackBridge_nativeClipboard \
           _Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing \
           _Java_org_lwjgl_glfw_CallbackBridge_nativeIsGrabbing \
           _Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow \
           _Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos \
           _Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA \
           _Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos \
           _Java_net_kdt_pojavlaunch_uikit_UIKit_showError \
           _fclce_register_surface _fclce_current_surface \
           _fclce_unregister_surface _fclce_set_surface_size \
           _fclce_amethyst_egl_selftest _fclce_amethyst_input_key \
           _fclce_amethyst_input_mouse _fclce_amethyst_input_scroll \
           _fclce_amethyst_input_size; do
  grep -q "${sym}$" build/amethyst_bridge_exports.txt || { echo "缺少导出符号 ${sym}"; exit 1; }
done
# 10 个 nglfwSet*Callback 逐一检查（Char/CharMods/CursorEnter/CursorPos/FramebufferSize/Key/MouseButton/Scroll/WindowPos/WindowSize）
otool -l runtime-build/runtime/bridge/libfclceamethyst.dylib > build/amethyst_bridge_load_commands.txt
grep -q "Runtime/renderers" build/amethyst_bridge_load_commands.txt
```

**Step N5 — `Package unsigned IPA with ldid`（改现有步骤）**

- `runtime-build/runtime` 已含 `bridge/libfclcebridge.dylib`、`bridge/libfclceamethyst.dylib`、`bridge/fclce-pojav-glfw.jar`、`bridge/fclce-pojav-launcher.jar`、`licenses/AMETHYST-GPL-3.0.txt`，随 `cp -R runtime-build/runtime "$APP/Runtime"` 一次性入包。
- 现有 `chmod 755` 与 `ldid -S` 两个 `find "$APP/Runtime" -type f` 循环**自动覆盖**新增的 `libfclceamethyst.dylib`，无需另写签名逻辑。
- `runtime-manifest.json`：`release` 改 `v0.3.7-R2.3`，新增 `amethystPort` 段记录 `commit=f98c413...`、归档 SHA-256、移植文件清单、导出符号数、jar 校验值；`note` 如实写明「R2.3 常驻 JVM / 真实 EGL 上下文 / GLFW 兼容 / 输入桥已接入，未真机验证，仍不能进游戏」（R3 真机通过后再改写）。
- `App/Info.plist`：`CFBundleShortVersionString=0.3.7`、`CFBundleVersion=39`。

**Step N6 — `Verify embedded runtime in IPA payload`（追加校验）**

- `Runtime/bridge/libfclceamethyst.dylib` 存在、非空、`lipo -archs` 为 `arm64`、导出符号齐全（复用 `build/amethyst_bridge_exports.txt` 检查清单）、`otool -l` 含 `Runtime/renderers`。
- `Runtime/bridge/fclce-pojav-glfw.jar` 与 `fclce-pojav-launcher.jar` 存在且非空；`unzip -l` 确认 `org/lwjgl/glfw/GLFW.class`、`net/kdt/pojavlaunch/PojavLauncher.class`、`net/kdt/pojavlaunch/PojavClassLoader.class` 存在。
- `Runtime/licenses/AMETHYST-GPL-3.0.txt` 存在且 35156 B。
- **原有 206 条纯函数断言全部保持通过**（`UIScale` 11 + `PortingSelfCheck` 195，203 个 `check(` 调用点含 8 个失败兜底分支）；R2.3 新增断言另计增量（建议第 16 节新增 ≥12 条：EGL 自检状态文案、surface 注册器契约、输入编码、JLI 常驻参数），总口径在 `docs/ios-parity-checklist.md` / `docs/RUNTIME_ASSETS.md` 末尾变更记录中追加，**不改写 206 历史口径**。
- **Mach-O 计数口径**：R1=170 → R2.2=171（+`libfclcebridge.dylib`）→ R2.3 预期 **172**（+`libfclceamethyst.dylib`）；若 R3 补 `libawt_xawt.dylib` 则 173。沿用现有「打印实际值、不硬编码断言」口径，最低门槛改为 `>= 172`。

### 5.2 与现有资产/断言的兼容约束

| 约束 | 处理 |
|---|---|
| 12 项已有运行时资产 SHA-256 不变 | `Fetch embedded runtime assets` 步骤完全不动；仅新增 `bridge/` 与 `licenses/AMETHYST-GPL-3.0.txt` |
| 171 个 Mach-O / ldid 循环 | 打印实际值，断言 `>= 172`；不修改现有 chmod/ldid 循环 |
| 断言 206 | 历史 206 全部保留通过；新增断言只在末尾追加并单独计数（例如 R2.3 = 206 + N） |
| 导出符号 10 个（R2.2） | `libfclcebridge.dylib` 保持不变，10 个符号校验原样保留；新 dylib 另设独立符号清单 |
| 主二进制 `LC_RPATH` | `project.yml` 不动；新增 dylib 自带 `-Wl,-rpath,@loader_path/../renderers` |
| 版本号 | `0.3.6/38` → `0.3.7/39`；`runtime-manifest.json` `release` 同步 |

---

## 6. 分阶段任务列表（有序、含依赖、验收标准）

### 阶段划分

| 阶段 | 范围 | 云端可编译/可校验产出 | 真机验证门禁（用户执行） | 允许宣称 |
|---|---|---|---|---|
| **R2.3** | T01–T03：常驻 JVM + 表面/EGL 上下文 + GLFW 兼容 + 真实 EGL 自检 | v0.3.7 IPA，自检页「R2.3 真实 EGL 上下文自检」代码路径就绪；**仍不能进游戏** | 侧载+JIT → 自检返回 `FCLCE_EGL_SELFTEST_OK` 且 `gl_version`/`gl_renderer` 非空； JVM 常驻不立即 `DestroyJavaVM` | 「代码就绪、云端包校验通过、未真机验证、仍不能进游戏」 |
| **R3** | T04–T05：Java 启动器 + `.minecraft` 版本/资源/账户 + 点击启动进游戏 + 输入注入 | v0.3.7+ IPA，完整 `LaunchService.launch` → `PojavLauncher.main` 链路 | 见 §6.3 真机清单；全部通过后才更新 `RuntimeBridge` 能力位与文档 | 仅真机全绿后「该设备已验证可进游戏」 |

### 6.1 任务表

#### T01：项目基础设施与固定来源获取（R2.3，P0）

- **源文件**：`.github/workflows/build-ios.yml`、`Tools/native-bridge/scripts/fetch-amethyst.sh`、`Tools/native-bridge/config/fclce_native_config.h`、`Tools/native-bridge/include/{fclce_surface_registry.h,fclce_native_entry.h}`、`Tools/graphics-bridge/include/`（复用现有 `jni.h`/`jni_md.h`）、`App/Info.plist`（0.3.7/39）、`docs/THIRD_PARTY_NOTICES.md`（末尾追加）、`docs/RUNTIME_ASSETS.md`（末尾追加）
- **依赖**：无
- **验收标准**：CI 固定 commit `f98c413` 归档 + SHA-256 校验通过；`LICENSE` 35156 B 落 `Runtime/licenses/AMETHYST-GPL-3.0.txt`；JDK 8 安装成功；版本号 0.3.7/39；已有 206 断言与 171→172 Mach-O 口径检查不失败；不修改 12 项已有资产 SHA-256。

#### T02：Amethyst 原生桥移植与 EGL/GL/GLFW JNI 层（R2.3，P0）

- **源文件**：`Tools/native-bridge/src/{fclce_java_launcher.m,fclce_egl_bridge.m,fclce_gl_bridge.m,fclce_input_bridge_v3.m,fclce_uikit_bridge.m,fclce_hook_min.m,fclce_surface_registry.m,fclce_glfw_jni.m,fclce_native_entry.m}`、`Tools/native-bridge/scripts/build-native-bridge.sh`、`Tools/native-bridge/include/fclce_surface_registry.h`
- **依赖**：T01
- **验收标准**：`xcrun --sdk iphoneos clang` 编译 `libfclceamethyst.dylib` 成功；`nm -gU` 80+ 导出符号（含 10 个 `nglfwSet*Callback`、`pojav*`、`CallbackBridge_nativeSend*`、`fclce_*`）齐全；`otool -l` 含 `@loader_path/../renderers`；`dlsym_EGL` 指向 `@rpath/libEGL.framework/libEGL`；`CallbackBridge.java` 与 C 侧 JNI 描述符一致（CI `javap -s` 断言）；无 macOS `libglfw` 依赖。

#### T03：Swift 表面承载、常驻 JLI 与真实 EGL 自检（R2.3，P0）

- **源文件**：`Runtime/NativeSurfaceRegistry.swift`、`Runtime/JliGameLauncher.swift`、`Runtime/GameSurfaceHostingView.swift`（改）、`Runtime/MetalSurface.swift`（改）、`Runtime/RuntimeBridge.swift`（改）、`Features/Settings/RuntimeSelfCheckView.swift`（改）、`Features/Game/GameSurfaceView.swift`（新，仅骨架）
- **依赖**：T01、T02
- **验收标准**：`GameSurfaceHostingView(.nativeBridgeGame)` 注册 `CAMetalLayer` 并停掉自有 `CADisplayLink`；`JliGameLauncher` 复用 `JliSymbolTable`/`JvmProcessGate` 且不调用 `nativeShutdown`、stdout/stderr 持久脱敏；自检按钮调用 `fclce_amethyst_egl_selftest()` 输出 `FCLCE_EGL_SELFTEST_OK` 或结构化失败；`RuntimeBridge.status()`/`isGameRuntimeReady()` 在真机通过前仍为 `.notIntegrated`/false；206 历史断言全绿，新增断言增量单独计数。

#### T04：patched Java 启动器 / GLFW 编译与 `.minecraft` 账户参数协同（R3，P0）

- **源文件**：`Tools/native-bridge/scripts/build-java-bridge.sh`、`Tools/native-bridge/java/fclce/launch/FclLaunchConfig.java`、`Runtime/MinecraftDirectoryLayout.swift`（补软链与账户文件格式）、`Core/Services/LaunchService.swift`（补 prepareAccountFile / assembleNativeArgs）、`Core/Models/Account.swift`（配合字段校验）、`docs/THIRD_PARTY_NOTICES.md`（末尾追加 Pojav/Boardwalk/Caciocavallo 署名）
- **依赖**：T01（可与 T02/T03 并行开发，编译需 T02 的 JNI 契约）
- **验收标准**：JDK 8 `javac -source 8 -target 8 -XDignore.symbol.file` 编译全量 `JavaApp/src/**` 无空 class、major 52；产出 `fclce-pojav-glfw.jar` / `fclce-pojav-launcher.jar`；`AME_HOME`/`GAME_DIR`/软链与 `MinecraftDirectoryLayout.defaultLayout` 一致；账户文件权限 0600 且 token 不进日志；Caciocavallo 预检与 `libawt_xawt.dylib` 处置就绪。

#### T05：输入桥接通、游戏启动 UI 与 R3 集成验收（R3，P0）

- **源文件**：`Runtime/GameSurfaceInputController.swift`、`Runtime/InputBridge.swift`（改）、`Runtime/KeycodeMap.swift`（修大小写）、`Features/Game/GameSurfaceView.swift`（完善触控层）、`Runtime/RuntimeBridge.swift`（改 `startGame`）、`Core/Services/LaunchService.swift`（改 `launch`）、`.github/workflows/build-ios.yml`（最终校验与 manifest）
- **依赖**：T02、T03、T04
- **验收标准**：`InputEvent` → `fclce_amethyst_input_*` → `CallbackBridge_nativeSend*` → `GLFW_invoke_*` 全链路代码就绪；点击「启动游戏」可进入 `JLI_Launch` → `PojavLauncher.main` → `pojavCreateContext` → `eglSwapBuffers` 循环；CI 全部包校验与新增断言通过；**仍标注「未真机验证」直至用户按 §6.3 清单确认**。

### 6.2 任务依赖图（Mermaid graph）

```mermaid
graph TD
    T01[T01 基础设施与固定来源获取<br/>P0 · R2.3]
    T02[T02 Amethyst 原生桥移植<br/>EGL/GL/GLFW JNI · P0 · R2.3]
    T03[T03 Swift 表面承载/常驻JLI/真实EGL自检<br/>P0 · R2.3]
    T04[T04 patched Java 启动器 + .minecraft/账户<br/>P0 · R3]
    T05[T05 输入桥 + 进游戏 UI + 集成<br/>P0 · R3]
    R23G[R2.3 云端 IPA：EGL 自检代码就绪<br/>仍不能进游戏]
    R3G[R3 云端 IPA：完整进游戏链路代码就绪<br/>待真机验证]

    T01 --> T02
    T01 --> T03
    T01 --> T04
    T02 --> T03
    T02 --> T04
    T03 --> T05
    T04 --> T05
    T03 --> R23G
    T05 --> R3G
```

### 6.3 真机验证清单（由用户随后执行，本方案不代执行）

**R2.3 门禁（必须先过）**
1. 侧载 v0.3.7 IPA（TrollStore 或 AltStore+StikDebug），确认 `JitManager` 报告 JIT 可用（`CS_DEBUGGED` / `MAP_JIT` 成功）。
2. 打开「运行时自检」→「R2.3 真实 EGL 上下文自检」，记录 `gl_version` / `gl_renderer` / `egl_vendor`；若失败记录 `stage=` 与 `eglGetError()` 十六进制码。
3. 确认 JVM 常驻：启动后不立即 `DestroyJavaVM`，`latestlog.txt` 持续可写且无明文 Session ID / token。

**R3 门禁（全部通过才允许宣称「已验证可进游戏」）**
4. 导入 `.minecraft`（含版本 JSON、客户端 jar、libraries、assets）与账户；确认 `AME_HOME/.minecraft` 与软链指向同一目录。
5. 选择 Minecraft ≤1.16.5 + Java 8 + GL4ES 渲染器，点击「启动游戏」→ 出现 Minecraft 主菜单/世界加载画面（非纯色/非黑屏）。
6. 进入一个世界，确认 `eglSwapBuffers` 持续成帧（画面随视角变化，无 EGL_BAD_SURFACE 刷屏）。
7. 输入验证：虚拟摇杆移动、点击破坏/放置、快捷键（如 `E` 打开背包、`Esc` 暂停）均生效。
8. 退出/后台恢复不崩溃；内存峰值未触发 jetsam；日志中无未脱敏凭据。
9. 仅当 4–8 全部通过，才在 `RuntimeBridge` 与文档中把对应项由「未真机验证 / 不能进游戏」升级为「该设备已验证可进游戏」，并在 `docs/ios-parity-checklist.md` 末尾追加变更记录。

---

## 7. 风险与回退

| # | 风险 | 影响 | 缓解 | 回退策略 |
|---|---|---|---|---|
| 1 | **Amethyst 源码与我们的 JRE/LWJGL 不完全兼容**（JRE 无 Caciocavallo、libjli 布局差异、Java 8/17/21 参数差异、`JNI_OnLoad` 与 `libfclcebridge.dylib` 并存） | 启动即崩溃或 `UnsatisfiedLinkError` | 固定 `f98c413` + SHA-256；CI 预检 4 套 JRE 的 `libjli`/`libawt_xawt`/cacio；R2.3 锁 Java 8 + MC ≤1.16.5；两 dylib 各自独立 `JNI_OnLoad` | 回退到 v0.3.6 R2.2 自检 IPA（保留 10 符号桥与 206 断言），不分出「可进游戏」版本 |
| 2 | **Caciocavallo AWT 依赖**（`CTCToolkit` / `CTCGraphicsEnvironment` / `libawt_xawt.dylib` / `--add-exports`） | 字体、剪贴板、Forge 启动界面失败 | 从 pinned commit 补 `libs_caciocavallo*` 与 `awt_xawt/{empty.m,xawt_fake.m}`；Java 8 走 `-Xbootclasspath/p`，17+ 走 `-Xbootclasspath/a` + exports 白名单 | 仅保留 R2.3 EGL 自检；或试验 `-Djava.awt.headless=true`（需真机确认 MC 1.16.5 是否可接受） |
| 3 | **签名 / JIT / Library Validation**（无 `no-sandbox`；AltStore+StikDebug 每次重启需重新附加；iOS 26 PPL） | `dlopen(libjvm)` 或外部 dylib 失败 | R2.3 只加载随包已 `ldid -S` 的库；裁掉 iOS 26 PPL 分支；优先 TrollStore；动态库权限在 chmod 755 后再 `ldid -S` | 回退 TrollStore 路径；R3 再评估 `dyld_bypass_validation.m` + `fishhook` |
| 4 | **内存限制 / 连续虚存不足**（4 套 JRE 使 IPA 体积大，jetsam 杀进程） | 启动阶段 `mmap`/`malloc` 失败 | `validateVirtualMemorySpace` 预检；堆上限按物理内存 25% + `-XX:-UseCompressedClassPointers`；`increased-memory-limit` entitlement 已声明 | 降低 `-Xmx` 并提示用户；必要时改按需下载 JRE（与当前「全部内置」产品决定冲突，须主理人确认） |
| 5 | **GPL 合规**（新增 Amethyst GPL-3.0；OpenJDK `libjvm` GPL-2.0-only 与 GPL-3.0 不兼容；GPLv2 §3 源码/要约未落实） | 对外分发/商用存在法律风险 | 保留全部许可文本与署名、`AMETHYST-GPL-3.0.txt` 随包；仅自用/测试分发；**律师书面复核前不得对外发布或商用** | 暂停分发；或依 `docs/legal-openjdk-review.md` §2.2 走许可调整（GPL-2.0-or-later）/替换 JVM 路径 |
| 6 | **无真机联调**（云端只验证编译/符号/包结构） | 运行时错误只能靠用户日志闭环 | 自检分阶段返回 `stage=` 与错误码；`latestlog.txt` 脱敏可导出；按 §6.3 门禁逐项验证，不跨阶段宣称 | R2.3 不通过则不进入 R3 启动入口；`RuntimeBridge.start()` 恒失败直到真机证据到位 |
| 7 | **GLFW Java/C JNI 签名不一致**（已实测 `CallbackBridge.java` 与 `input_bridge_v3.m` 冲突） | `UnsatisfiedLinkError` | 第一方以 C 侧为准重写 Java native 声明；CI `javap -s` + `nm -gU` 契约断言 | 保留 R2.2 原桥不动，仅禁用游戏入口 |
| 8 | **GL4ES 无法覆盖 MC 1.17+ 的 OpenGL 3.2 core** | 新版 Minecraft 黑屏或 `GL_INVALID_OPERATION` | R2.3 明确锁定 ≤1.16.5；R3 编译 `Natives/external/gl4es/tinygl4angle.c` shim（`-framework libEGL -framework libGLESv2`）打开 `EGL_OPENGL_BIT` 分支，或用 OSMesa/Zink 兜底 | UI 限制可选版本并给出诚实提示，不静默尝试新版 |
| 9 | **`KeycodeMap.swift` 大小写 bug** + macOS LWJGL natives 误加载 | 部分键位无响应 / `dlopen` Cocoa 失败 | 修 `glfwCode(for:)`；`-Djava.library.path` 只含 iOS 构建的 `liblwjgl*.dylib`；CI 用 `GraphicsBridgeCatalog.machOPlatform` 校验目标目录无 macOS Mach-O | 保留 M4 立方体自检输入路径，禁用游戏输入 |
| 10 | **Amethyst GitHub Actions 不可用 / 上游变动** | 无法获取头文件与 patched Java 类 | 固定 commit 归档 + SHA-256；源码镜像到本仓库 `Tools/native-bridge/vendor/`（须保留 GPL-3.0 与全部署名） | 已锁定的本地归档可离线编译，不依赖网络 |

---

## 8. 变更记录（仅在末尾追加）

- **v0.3.7 R2.3 设计稿（本文档创建）**：新增「IPA 真正进游戏」原生桥移植方案；固定 Amethyst-iOS commit `f98c4133c72d39e06ceac42b57cc4477c52105fc`（GPL-3.0）；明确 7 个移植改造原生文件（≈70 KB）+ 头文件/辅助源码（≈25 KB）+ 第一方桥（≈15 KB）+ Java 编译产物；明确 `libEGL.framework/libEGL` + `libGLESv2.framework/libGLESv2` + `libgl4es_114.dylib` 组合与 `org.lwjgl.opengl.libname=libgl4es_114.dylib`；明确 patched `GLFW.java` + `RegisterNatives` 绕开 macOS `libglfw.dylib`；明确 Swift `CAMetalLayer` 注册器与常驻 JLI；CI 与任务分解 T01–T05；**未真机验证，仍不能进游戏**。历史文档段与版本/断言口径均未改写。
- **v0.3.7 R3 实现记录（T04–T05，仅末尾追加）**：按本方案 §3.2 C/D、§3.4、§3.7、§3.8、§5、§6.1 T04/T05 完成 patched Java 编译脚本 `build-java-bridge.sh`（Temurin 8，major 52，JNI 描述符对齐）与 `fclce/launch/FclLaunchConfig.java`；补齐 `AME_HOME`/`GAME_DIR`/软链/0600 账户文件/Caciocavallo 预检/`assembleNativeArgs`；接通 `GameSurfaceInputController` → `fclce_amethyst_input_*` → `CallbackBridge_nativeSend*` → `GLFW_invoke_*` 全链路，修 `KeycodeMap` 大小写并补键码、`InputBridge.attachGameInputSink` 保留旧契约；完善 `GameSurfaceView` 触控层与 `RuntimeBridge.startGame` / `start(command:environment:)`，CI 增 `Build patched Java launchers (R3)` 与 manifest `nativeBridge` 段；**能力位诚实**：`status()` 仍 `.notIntegrated`、`isGameRuntimeReady()` 仍 false、206 断言与 203 `check(` 不变、版本号仍 `0.3.7/39`；许可署名见 `docs/THIRD_PARTY_NOTICES.md` 末尾追加段；**未真机验证，本版仍不能进游戏**，须按 §6.3 门禁逐项真机确认后才允许宣称可进游戏。
- **v0.3.7 R3 QA Round 1 修复补记（仅末尾追加）**：修复 2 项编译 P1（`GameSurfaceView` 同步闭包内 `Task { await RuntimeBridge.shared.stop() }`、`RuntimeBridge` 用 `switch result` 替代 `Result.map ??`）；4 项 P2（iOS SDK 从 `xawt_fake.m` 编译 `libawt_xawt.dylib` 并拷入 4 套 JRE `lib/`；退出按钮如实说明仅协作式停止、`-Djava.library.path` 按 key 覆盖避免重复；悬空软链按 `attributesOfItem(.symbolicLink)` 判定并补建 `.minecraft`）；P3 加固（`pojav*` 符号与 C 定义双向校验、`GLFW.java` 静态块同步改 `System.loadLibrary("fclceamethyst")`、`KeycodeMap` 修饰键 340..347 与 `glfw_keycodes.h`/patched `GLFW.java` 对齐、0600 直接 `open+fchmod` 写入、载荷补 `_fclce_amethyst_input_cursor`/`_pojavSetWindowHint`/`_pojavGetCurrentContext`、bash 3.2 `${JAVAC}`）。**§6.3 门禁 5 追加核对项**：Java 8 下 `-Djava.system.class.loader=net.kdt.pojavlaunch.PojavClassLoader` 能否被 `Tools.launchMinecraft` 强转为系统类加载器、以及 `libawt_xawt.dylib` 是否真正被 Caciocavallo AWT 加载，均须真机确认；**未真机验证，本版仍不能进游戏**。

> CI JDK 8 来源更正（仅末尾追加，不改写上文历史段）：`actions/setup-java@v4` 的 Temurin 在 macOS arm64 不提供 JDK 8（最低 11），`Setup JDK 8 for patched Java launchers (R3)` 改为 `actions/setup-java@v5` + `distribution: zulu`（Zulu 8 支持 macOS ARM64），`build-java-bridge.sh` 与 manifest `jdk` 同步改为 Zulu 8；`javac -source 8 -target 8 -XDignore.symbol.file`、major 52 校验与「未真机验证，本版仍不能进游戏」口径不变。
