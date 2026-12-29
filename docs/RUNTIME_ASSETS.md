# 内置运行时资产清单（RUNTIME_ASSETS）

| 项目 | 内容 |
|---|---|
| 版本 | v0.3.6 R2.2（对应 IPA `0.3.6` / 构建 `38`；12 项第三方资产清单自 v0.3.4 R1 起未变，R2.2 另增**第一方 JNI 桥**，不属 12 项第三方资产） |
| 日期 | 2026-12-27 |
| 适用范围 | 随 IPA 内置到 `FCL-CE.app/Runtime/` 的 12 项第三方运行时资产（4 JRE + 3 LWJGL + 5 渲染器组件）+ **第一方 JNI 桥** `Runtime/bridge/libfclcebridge.dylib` |
| 事实来源 | `.github/workflows/build-ios.yml`（下载/解压/清理/桥编译/manifest/打包后校验）、`Runtime/EmbeddedRuntimeInventory.swift`（12 项静态清单与只读清点）、`Runtime/GraphicsBridge.swift` 与 `Runtime/JniBridge.swift`（7 库/桥探测）；本文件与这几处一致，**不含任何臆造值** |
| 二进制托管 | 仓库不存二进制。全部资产由 CI 按固定 URL + 固定 SHA-256 下载、校验、解压后注入 IPA |

> **一句话结论**：R1 把运行时资产按固定校验值打进 IPA；v0.3.5 R2.1 起**内置 JRE 已进入可执行的 JNI/JLI 自检链路**（用户触发自检才会 `dlopen` 内置 `libjli`/`libjvm`，含最小主类 `fclce.Bootstrap`，单进程一次，**未真机验证**）；**v0.3.6 R2.2 把图形桥接到「第一方 JNI 桥 + 库加载/符号解析 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检」**（CI 编译 `Runtime/bridge/libfclcebridge.dylib`，JLI 以 `fclce.bridge.GraphicsBridgeProbe` 为最小主类在 JVM 内对 7 个渲染库做 `dlopen`/`dlsym`、EGL 初始化探测，并用 `nativeInputSelfTest` 把事件在 JVM 内回环进 Java `fclce.bridge.InputSink`；**Swift 侧推送接口已导出但本轮未启用**——JLI 同步返回前 JVM 已 `DestroyJavaVM`，探针 `main` 返回前调 `nativeShutdown()` 清空 C 侧状态，R2.3 常驻 JVM 后再接通）。**明确不做**：不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer、不注入游戏、不启动游戏。**游戏启动、图形表面与转译渲染、输入注入、真实 `.minecraft` 安装仍未接通**——本版**不能进游戏**，也**未在任何真机验证**。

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
| `THIRD_PARTY_NOTICES.md` | 全部 12 项 + 未内置组件的登记表 + 构建期 OpenJDK JNI 头文件条目 |
| `Tools/graphics-bridge/include/jni.h`、`jni_md.h`（**仅编译期，不进 IPA**，随仓库留存） | OpenJDK 8u JNI 头文件，`GPL-2.0-only WITH Classpath-exception-2.0`；版权头原样保留、未修改；来源 `openjdk/jdk8u`（`jdk/src/share/javavm/export/jni.h`、`jdk/src/macosx/javavm/export/jni_md.h`），2026-12-27 拉取；许可全文已随 `GPLv2-OpenJDK.txt` + `ASSEMBLY_EXCEPTION.txt` 收录；`Tools/` 不被 `project.yml` 任何 target 引用，`Tools/graphics-bridge/include/PROVENANCE.md` 记录来源与边界 |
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

### 2.4 第一方 JNI 桥（**不属 12 项第三方资产**，v0.3.6 R2.2 新增）

| 项目 | 内容 |
|---|---|
| IPA 内落点 | `FCL-CE.app/Runtime/bridge/libfclcebridge.dylib`（arm64，`install_name = @rpath/libfclcebridge.dylib`） |
| 来源 | **本项目原创源码**（非第三方）：`Tools/graphics-bridge/src/fclce_bridge.m`、`Tools/graphics-bridge/src/fclce_graphics.m`、`Tools/graphics-bridge/include/fclce_bridge.h`（`Tools/` 不被任何 target 引用，**源码不进 IPA**） |
| 编译（CI 步骤 `Build first-party JNI bridge dylib (R2.2)`） | `xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" -dynamiclib -Os -fobjc-arc -install_name @rpath/libfclcebridge.dylib -ITools/graphics-bridge/include Tools/graphics-bridge/src/fclce_bridge.m Tools/graphics-bridge/src/fclce_graphics.m -framework Foundation -o runtime-build/runtime/bridge/libfclcebridge.dylib`；产物被 `cp -R runtime-build/runtime "$APP/Runtime"` 整体拷入（`bridge/` 随之进包），permissions 与 `ldid -S` 由既有 Mach-O 循环自动覆盖 |
| API 版本 | `1`（`fclce_bridge.h` 的 `FCLCE_BRIDGE_API_VERSION`、`NativeBridge.nativeApiVersion()`、`manifest.firstPartyBridge.apiVersion` 三处一致；Swift 侧 `JniBridge.probe` 要求 `apiVersion == 1`，否则记 `.failed`） |
| 输入 kind 编码 | `0=keyDown`、`1=keyUp`、`2=pointerDown`、`3=pointerMove`、`4=pointerUp`、`5=gamepadButton`、`6=gamepadAxis`、`7=gyroscope`（C 自检只推 0..3；Swift 侧 `JniInputEventCodec` 全量编码） |

**导出符号（CI 用 `nm -gU` 在构建期与打包后各校验一次，nm 输出带前导下划线）**

| 类别 | 符号 |
|---|---|
| JNI 导出（5 + 1） | `Java_fclce_bridge_NativeBridge_nativeApiVersion`、`..._nativeGraphicsProbe`、`..._nativeEglProbe`、`..._nativeInputSelfTest`、`..._nativeShutdown`（JVM 退出前清空 C 侧状态）、`JNI_OnLoad` |
| C API（4） | `fclce_bridge_api_version`、`fclce_bridge_input_push`（0 成功 / -1 无 JavaVM（含 `nativeShutdown` 之后）·未就绪 / -2 JNI 异常 / -3 类或方法缺失）、`fclce_bridge_input_ready`（仅 JVM 存活期间为 1；`nativeShutdown` 后恒 0）、`fclce_bridge_input_snapshot`（返回写入长度，**0 = 合法空串**；-1 无 JavaVM/入参非法/snapshot 返回 null / -2 JNI 异常 / -3 类或方法缺失） |
| 内部 C 探测函数（未列入 manifest，但实测导出） | `fclce_graphics_probe`、`fclce_graphics_egl_probe` |

**7 库探测符号表（`fclce_graphics_probe` 与 Swift 侧 `GraphicsBridgeCatalog.libraries` 逐字一致，顺序固定）**

| 顺序 | id | 相对路径（`Runtime/` 下） | 必需符号（要求全部 `dlsym` 命中才判 `loaded`） |
|---:|---|---|---|
| 1 | `gl4es` | `renderers/libgl4es_114.dylib` | `gl4es_GetProcAddress`、`glGetString`、`glCreateShader`、`glDrawArrays`、`glViewport`（5） |
| 2 | `metalangle_egl` | `renderers/libEGL.framework/libEGL` | `eglGetDisplay`、`eglInitialize`、`eglQueryString`、`eglGetProcAddress`、`eglCreateContext`、`eglMakeCurrent`、`eglTerminate`（7） |
| 3 | `metalangle_gles` | `renderers/libGLESv2.framework/libGLESv2` | `glGetString`、`glCreateShader`、`glCompileShader`、`glUseProgram`、`glDrawArrays`、`glReadPixels`、`glViewport`（7） |
| 4 | `moltenvk` | `renderers/libMoltenVK.dylib` | `vkCreateInstance`、`vkEnumeratePhysicalDevices`、`vkCreateDevice`、`vkGetInstanceProcAddr`、`vkQueueSubmit`（5） |
| 5 | `osmesa` | `renderers/libOSMesa.8.dylib` | `OSMesaCreateContextExt`、`OSMesaMakeCurrent`、`OSMesaDestroyContext`、`OSMesaGetProcAddress`、`OSMesaGetIntegerv`（5） |
| 6 | `glapi` | `renderers/libglapi.0.dylib` | `glapi_get_proc_address`、`glapi_new_nop_table`（2） |
| 7 | `virgl` | `renderers/libvirgl_test_server.dylib` | `virgl_renderer_init`、`virgl_renderer_get_cap_set`、`virgl_renderer_execute`（3） |

输出为单行 ASCII，各项以 `"; "` 分隔：`id=loaded symbols=n/n` / `id=symbols_incomplete n/n missing=<首个缺失>` / `id=dlopen_failed(<单行化并截断 120 字节的 dlerror>)`；`dlopen(path, RTLD_NOW | RTLD_LOCAL)` 后**必定 `dlclose`**，不调用任何 `gl*` 渲染入口。

**EGL 初始化探测行为与常量（`fclce_graphics_egl_probe`，只在 JVM 内由 C 侧执行）**

- 流程：`dlopen(<root>/renderers/libEGL.framework/libEGL, RTLD_NOW|RTLD_LOCAL)` → `dlsym` 必需 5 符号（`eglGetDisplay`/`eglInitialize`/`eglQueryString`/`eglTerminate`/`eglGetError`，可选 `eglGetPlatformDisplayEXT`）→ `eglGetDisplay(EGL_DEFAULT_DISPLAY)`；若为空且 `eglGetPlatformDisplayEXT` 可用，再试 `attribs = {0x3203, 0x3489, 0x3038}`（ANGLE + Metal）→ `eglInitialize(dpy, &major, &minor)` → 成功则 `eglQueryString(dpy, EGL_VERSION/EGL_VENDOR/EGL_CLIENT_APIS)` → `eglTerminate(dpy)` → `dlclose`。
- 输出：成功 `egl=ok via=default|metal_platform version=... vendor=... client_apis=...`；失败 `egl=fail via=... stage=display|initialize error=0x%04x default_display_null=0|1`、`egl=fail stage=dlopen error=<dlerror>`、`egl=fail stage=symbols missing=<name>`。全部单行 ASCII。
- 常量（自研最小声明，不引入第三方 EGL 头）：`EGL_DEFAULT_DISPLAY (void*)0`、`EGL_VERSION 0x3054`、`EGL_VENDOR 0x3053`、`EGL_CLIENT_APIS 0x308D`、`EGL_EXTENSIONS 0x3055`、`EGL_NONE 0x3038`、`EGL_PLATFORM_ANGLE_ANGLE 0x3202`、`EGL_PLATFORM_ANGLE_TYPE_ANGLE 0x3203`、`EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE 0x3489`；类型 `typedef void *FclEglDisplay; typedef int32_t FclEglInt; typedef uint32_t FclEglBoolean;`。
- **不创建 EGLContext、不创建任何 surface/pbuffer、不调用 `eglCreateContext`/`eglMakeCurrent`**（符号只在探测表里出现，运行期从不调用）。

**`LC_RPATH @executable_path/Runtime/renderers` 的必要性**

- `renderers/libgl4es_114.dylib` 的依赖为 `@rpath/libEGL.framework/libEGL` 与 `@rpath/libGLESv2.framework/libGLESv2`；`renderers/libOSMesa.8.dylib` 的依赖为 `@rpath/libglapi.0.dylib` 与 `@loader_path/libMoltenVK.dylib`（llvm-objdump 核对）。
- 这些第三方库自带的 `LC_RPATH` 只有 `@executable_path/Frameworks` 与 `@loader_path/Frameworks`，而 IPA 里库实际在 `FCL-CE.app/Runtime/renderers/` → 若不补 rpath，`dlopen(gl4es)` / `dlopen(OSMesa)` 会在解析依赖时失败。
- 处置（**不改第三方库**，不用 `install_name_tool`）：在 `project.yml` 的 Debug 与 Release `settings` 里都加 `OTHER_LDFLAGS: ["$(inherited)", "-Wl,-rpath,@executable_path/Runtime/renderers"]`，由链接器写进 App 主二进制的 `LC_RPATH`；CI 打包后用 `otool -l "$BIN" > build/app_load_commands.txt` + `grep -q "Runtime/renderers" build/app_load_commands.txt` 校验（先重定向到文件再 grep，避免 `set -o pipefail` 下 SIGPIPE）。

**LWJGL natives 平台事实表（3 套逐文件，`llvm-objdump` 核对 `LC_BUILD_VERSION`）**

| 版本 | platform=macos（**iOS 不可加载**，链接 Cocoa/AppKit/CoreServices） | platform=ios（iOS 可加载） |
|---|---|---|
| 3.3.3 | `libglfw.dylib`、`libglfw_async.dylib`、`libopenal.dylib`、`libfreetype.dylib`、`libspirv-cross.dylib`、`libshaderc.dylib` | `liblwjgl.dylib`、`liblwjgl_opengl.dylib`、`liblwjgl_nanovg.dylib`、`liblwjgl_stb.dylib`、`liblwjgl_tinyfd.dylib`、`liblwjgl_vma.dylib` |
| 3.3.6 | `libglfw.dylib`、`libglfw_async.dylib`、`libopenal.dylib`、`libfreetype.dylib`、`libspirv-cross.dylib`、`libshaderc.dylib` | 同 3.3.3 + `liblwjgl_msdfgen.dylib` |
| 3.4.1 | `libglfw.dylib`、`libglfw_async.dylib`、`libopenal.dylib`、`libfreetype.dylib`、`libspirv-cross.dylib` | 同 3.3.6 + `libshaderc.dylib`（3.4.1 的 shaderc 为 ios） |

- **结论（如实写进自检页）**：**LWJGL 的 GLFW 窗口路径在 iOS 不可用**——`libglfw.dylib` / `libglfw_async.dylib` 为 macOS 构建，iOS 上 `dlopen` 必失败；要接真实窗口需后续提供 iOS 版 GLFW 或自研窗口桥，本轮**不伪造可用**。`libopenal.dylib`、`libfreetype.dylib`、`libspirv-cross.dylib` 同样为 macOS 构建。
- 真机/CI 上以 `GraphicsBridgeCatalog.lwjglNativePlatforms(runtimeRoot:)` 读 Mach-O 头实测为准（`LC_BUILD_VERSION` 优先，回退 `LC_VERSION_MIN_*`）；自检页逐条列出并给 macOS 项打 ⚠️。
- **解析器只认 thin 64-bit Mach-O（magic `0xfeedfacf`）**：FAT/universal 二进制（magic `0xcafebabe`）当前解析为 `.unknown`，自检页按「未知（无法判定，按 iOS 不可加载处理）」展示；当前内置的 LWJGL native dylib 为 thin arm64，故本轮不改解析器（若将来换成 universal 包，需扩展解析器并同步断言与文档）。

**诚实边界（R2.2 做到 / 没做到）**

- 做到：7 库 `dlopen`+符号统计+`dlclose`；MetalANGLE EGL **初始化探测**；**JVM 内 native→Java 输入回环自检**（`nativeInputSelfTest` reset → 4 个事件 → `snapshot()`；Java 侧 `InputSink` 计数与快照文本）；全部结果单行化、失败如实表达。**Swift 侧推送接口（`fclce_bridge_input_push` / `fclce_bridge_input_snapshot`）已导出但本轮未启用**：`JLI_Launch` 同步返回前 JVM 已 `DestroyJavaVM`（探针在 `main` 返回前调 `NativeBridge.nativeShutdown()` 清空 C 侧状态），自检页不提供 Swift 推送按钮，`Runtime/JniBridge.swift` 也不再提供 `push`/`snapshot`/`pushDemoEvents`（保留 `probe` 与输入编码枚举作为 R2.3 契约）。
- **没做到（明确不做）**：不创建游戏表面 / EGLContext / pbuffer、不绑定 `UIView` / `CAMetalLayer`、不调用任何 `gl*` 渲染入口、不注入游戏、不启动游戏；**未真机验证**（Linux 沙箱无 Xcode/iOS SDK，`Runtime/bridge/libfclcebridge.dylib` 只由 CI 编译）；**本版仍不能进游戏**。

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
    ├── bridge/                              # v0.3.6 R2.2：第一方 JNI 桥（不属 12 项第三方资产）
    │   └── libfclcebridge.dylib             # CI 用 xcrun clang 编译，install_name=@rpath/libfclcebridge.dylib
    ├── licenses/                            # 8 个 docs/runtime-assets + THIRD_PARTY_NOTICES.md + RUNTIME_ASSETS.md
    └── runtime-manifest.json                # schemaVersion=1，release="v0.3.6-R2.2"
```

`runtime-manifest.json` 结构（由 CI 的 python3 脚本生成）：

```json
{
  "schemaVersion": 1,
  "release": "v0.3.6-R2.2",
  "note": "R1 完成 12 项资产随 IPA 内置；R2.1 起内置 JRE 进入 JNI/JLI 自检链路；R2.2 起图形桥接入第一方 JNI 桥（7 库 dlopen/符号探测、MetalANGLE EGL 初始化探测、JVM 内 native→Java 输入回环自检；Swift 侧推送接口已导出但本轮 JLI 返回前 JVM 已销毁、未启用，R2.3 常驻 JVM 后接通），均未真机验证；未创建表面/GL 上下文、未注入游戏，游戏启动仍未接通，本版仍不能进游戏。",
  "assets": [
    { "id": "jre8", "version": "8u472", "relativePath": "java_runtimes/java-8-openjdk",
      "sha256": "0fae0b3a…", "fileCount": 0, "totalBytes": 0 }
  ],
  "renderersTotal": { "fileCount": 0, "totalBytes": 0 },
  "firstPartyBridge": {
    "path": "bridge/libfclcebridge.dylib",
    "apiVersion": 1,
    "jniExports": [
      "Java_fclce_bridge_NativeBridge_nativeApiVersion",
      "Java_fclce_bridge_NativeBridge_nativeGraphicsProbe",
      "Java_fclce_bridge_NativeBridge_nativeEglProbe",
      "Java_fclce_bridge_NativeBridge_nativeInputSelfTest",
      "Java_fclce_bridge_NativeBridge_nativeShutdown",
      "JNI_OnLoad"
    ],
    "cExports": [
      "fclce_bridge_api_version",
      "fclce_bridge_input_push",
      "fclce_bridge_input_ready",
      "fclce_bridge_input_snapshot"
    ]
  }
}
```

- `assets` 恰好 12 条，顺序固定：4 JRE → 3 LWJGL → 5 渲染器；`firstPartyBridge` 为 R2.2 新增的**第一方**桥登记（不计入 12 项第三方资产）。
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
5. 生成 `runtime-manifest.json`（`release="v0.3.6-R2.2"`，含 `firstPartyBridge` 段），打印资产条数。

### 4.1.1 桥编译阶段（`Build first-party JNI bridge dylib (R2.2)`，紧跟资产下载步骤）

1. `xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -dynamiclib -Os -fobjc-arc -install_name @rpath/libfclcebridge.dylib -ITools/graphics-bridge/include ... -framework Foundation -o runtime-build/runtime/bridge/libfclcebridge.dylib`，并 `ls -la` 打印大小。
2. 构建期导出符号自检：`nm -gU ... > build/bridge_exports_pre.txt`，对 10 个符号（`_Java_fclce_bridge_NativeBridge_nativeApiVersion`/`_nativeGraphicsProbe`/`_nativeEglProbe`/`_nativeInputSelfTest`/`_nativeShutdown`、`_JNI_OnLoad`、`_fclce_bridge_api_version`、`_fclce_bridge_input_push`、`_fclce_bridge_input_ready`、`_fclce_bridge_input_snapshot`）逐一 `grep -q "${sym}$" <文件>`（**不用 `nm | grep -q` 管道**，避免 `pipefail` 下 SIGPIPE 误判），缺失即 `exit 1` 并 `cat` 全文。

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
| 第一方 JNI 桥（R2.2） | `$RT/bridge/libfclcebridge.dylib` 必须存在且 `stat -f%z` > 0，打印字节数与 `lipo -archs` 架构；`nm -gU` 重定向到 `build/bridge_exports.txt` 后对上述 10 个符号逐一文本 `grep -q`，缺失即 `exit 1` |
| 图形桥自检 Java 类（R2.2） | `$APP/JliSelfCheck/fclce/bridge/{NativeBridge,InputSink,GraphicsBridgeProbe}.class` 三者必须存在且非空，逐条打印字节数 |
| App 主二进制 `LC_RPATH`（R2.2） | `otool -l "$BIN" > build/app_load_commands.txt` 后 `grep -q "Runtime/renderers"`，缺失即 `exit 1`（gl4es / OSMesa 的 `@rpath` 依赖解析前置） |
| 签名 | 主二进制 `ldid -SFCL-CE.entitlements`；`Runtime/` 下每个 Mach-O 逐一 `ldid -S`（ad-hoc，不注入主 entitlement），并打印签名个数 |
| 汇总 | 打印 JRE 套数、renderers 顶层条目数、`Bootstrap.class` 字节数、桥 dylib 字节数、**Runtime Mach-O 数量（实际值；R1 为 170，R2.2 预期 171，不硬编码断言）**、`Runtime` 总文件数、`Runtime` 解压大小、`Payload` 大小 |

### 4.3 单元自检（`Core/Utils/PortingSelfCheck.swift` 第 13 节，4 条纯函数断言）

| # | 断言 |
|---|---|
| 13.1 | 清单恰好 12 项，且 4 JRE + 3 LWJGL + 5 渲染器 |
| 13.2 | id 唯一、license / source / relativePath 非空、requiredPaths 非空；4 套 JRE 均含 `lib/server/libjvm.dylib` 与 `release` |
| 13.3 | `libjli` 路径（jre8 用 `lib/jli`，17/21/25 用 `lib`）与 `expectedJavaVersion` = `[1.8.0_472, 17.0.20, 21.0.8, 25.0.4]` |
| 13.4 | `parseRelease` 解析 `KEY="VALUE"`、无引号值，忽略注释与空行（样例解析结果恰好 3 个键） |

> 断言总数（v0.3.6 R2.2 口径）：**206 条**（成功路径实执行口径：`UIScale` 11 + `PortingSelfCheck` 195；`PortingSelfCheck` 共 **203** 个 `check(` 调用点，其中 8 个失败兜底分支正常不执行）。
>
> - 其中 v0.3.6 R2.2 第 15 节新增 **20** 条（全部在成功路径上执行，纯函数、不 dlopen/不读文件）：15.1 图形库目录 7 项 + id 顺序（1）、路径/符号非空且各自不重复且覆盖 8 个已核实关键符号（1）、15.2 状态摘要 4 形态单行（1）、15.3 `parseMachOPlatform` LC_BUILD_VERSION（1）/ 回退 LC_VERSION_MIN_*（1）/ 错 magic（1）/ 截断（1）、15.4 输入编码 pointer 三态（1）/ keyDown+keyUp 用 KeycodeMap（1）/ 未知键符 -1（1）/ gamepadButton（1）/ gyroscope（1）、15.5 `JniInputPushOutcome` 全分支诚实文案（1）/ `JniBridgeLoadStatus` 全分支诚实文案（1）、15.6 `GraphicsBridgeReport.summary()`（1）/ `detailLines()`（1）、15.7 `graphicsBridgeProgramArguments`（1）、15.8 `JliLaunchMode`（1）/ `JliSelfCheckResult.mode`（1）、15.9 `LwjglNativePlatformStatus.summary`（1）。
> - 历史口径：v0.3.5 R2.1 = **186**（`UIScale` 11 + `PortingSelfCheck` 175；183 个调用点含 8 个失败兜底分支；第 14 节新增 11 条）；v0.3.4 R1 = 175；v0.3.3.1 = 171；v0.3.3 = 143。历史数字仅作留档，当前口径以 206 为准。

### 4.4 JLI 最小自检主类（`fclce.Bootstrap`）源码位置与编译

- 源码：`Tools/jli-selfcheck/Bootstrap.java`（仓库保留源码，**不进 app 包**——`Tools/` 不被 `project.yml` 任何 target 引用）。
- 编译产物：`Resources/JliSelfCheck/fclce/Bootstrap.class`（Java 8 字节码，major version 52），由 `project.yml` 以 `folder` 引用拷入 `FCL-CE.app/JliSelfCheck/`；该目录下**只含** `fclce/Bootstrap.class`（不再拷入 `.java` 源码）。
- 重新编译命令（在仓库根目录执行，需 JDK 8 或更高版本的 `javac` 支持 `--release 8`）：

```bash
javac --release 8 -d Resources/JliSelfCheck Tools/jli-selfcheck/Bootstrap.java
```

- CI 打包后校验（`Verify embedded runtime in IPA payload`）断言 `$APP/JliSelfCheck/fclce/Bootstrap.class` 存在且非空并打印字节数；不校验源码是否随包（源码不进包属预期）。
- **v0.3.6 R2.2 图形桥自检类**（同一目录、同一 `folder` 引用）：
  - 源码：`Tools/graphics-bridge/java/fclce/bridge/{NativeBridge,InputSink,GraphicsBridgeProbe}.java`（仓库保留源码，不进 app 包）。
  - 编译产物：`Resources/JliSelfCheck/fclce/bridge/{NativeBridge,InputSink,GraphicsBridgeProbe}.class`（Java 8 字节码，`javap -verbose` 复核 major version = **52**），随 IPA 拷入 `FCL-CE.app/JliSelfCheck/fclce/bridge/`。
  - 重新编译命令：`javac --release 8 -d Resources/JliSelfCheck Tools/graphics-bridge/java/fclce/bridge/*.java`（与既有 `fclce/Bootstrap.class` 共存，不覆盖）。
  - `GraphicsBridgeProbe` 打印 `FCLCE_GRAPHICS_PROBE <单行>` / `FCLCE_EGL_PROBE <单行>` / `FCLCE_INPUT_PROBE <单行>`；`graphics` 同时含 `gl4es=loaded`、`metalangle_egl=loaded`、`metalangle_gles=loaded` 且 `egl` 以 `egl=ok` 开头且 `input` 以 `inputSelfTest=ok` 开头，才打印 `FCLCE_GRAPHICS_BRIDGE_OK primary=gl4es+metalangle egl=ok input=ok`，否则 `FCLCE_GRAPHICS_BRIDGE_FAIL stage=probe`；缺失参数打印 `... FAIL reason=missing_runtime_root`，加载桥失败打印 `... FAIL stage=load_bridge error=<单行>`；**全程不调用 `System.exit`**。
  - CI 打包后校验断言这 3 个 class 存在且非空并打印字节数。

---

## 5. 剔除 Lucida 专有字体（法务红线）

- **原因**：上游 iOS JRE 资产内含 `lib/fonts/Lucida*.ttf`（来自 `jre_override/lib/fonts`，**非 OpenJDK 上游**）；Bigelow & Holmes EULA 禁止未经书面许可再分发或嵌入移动 App（含 iOS）。这是独立于 GPL 的版权侵权风险（见 `docs/legal-openjdk-review.md` 与 `docs/THIRD_PARTY_NOTICES.md`）。
- **做法**：CI 在解压后执行 `find "$RUNTIME_DIR" -type f -iname 'Lucida*.ttf' -print -delete`，随后再检查一次——仍有残留就 `exit 1` 中止构建；打包后又对 `Payload` 内的 `Runtime/` 复查一次（校验项「Lucida 字体剔除校验」）。
- **残留影响（如实说明）**：字体被删除后，AWT/Swing 类的字体回退行为未在真机验证；本版本来也没有接通 JLI/JVM 启动，因此该影响**当前不可观测**，但后续接通渲染/字体链路时必须真机确认字体回退是否可用（必要时改用系统字体或取得授权）。

---

## 6. 诚实边界（R1 做到什么、没做到什么）

**做到**：把 12 项资产按固定 SHA-256 校验后打进 IPA，并在 CI 里对版本、关键库、架构、Lucida、签名、manifest 做可复现校验；App 内有一个只读清点页面能看到 IPA 里到底有什么、缺什么。

**没做到（本版不能进游戏）**：

0. **R2.2 图形桥只到「JNI 桥 + 库加载/符号解析 + EGL 初始化探测 + JVM 内 native→Java 输入回环自检」**（**Swift 侧推送本轮未启用**：JLI 返回前 JVM 已 `DestroyJavaVM`，探针 `main` 返回前调 `nativeShutdown()` 清空 C 侧状态，R2.3 常驻 JVM 后接通）：`Runtime/bridge/libfclcebridge.dylib` 会在用户触发的 JVM 自检里 `dlopen` 7 个渲染库并统计符号、对 MetalANGLE 做 `eglGetDisplay/eglInitialize/eglQueryString/eglTerminate` 初始化探测、在 JVM 内用 `nativeInputSelfTest` 把事件回环进 Java `InputSink`；**不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer、不调用任何 `gl*` 渲染入口、不注入/不启动游戏**。Swift 侧 `GraphicsBridgeProbe.probe` 也只做 `dlopen/dlsym/dlclose` 与 Mach-O 平台判定。**以上全部未真机验证**（沙箱无 Xcode/iOS SDK，桥 dylib 仅在 CI 编译）。
1. **JLI 最小自检链路已实现（R2.1），但游戏启动链未接通且未真机验证**：v0.3.5 R2.1 起 `JliLauncher` 会对内置 `libjli.dylib` 执行 `dlopen(RTLD_NOW | RTLD_GLOBAL)` + `dlsym("JLI_Launch")` 并以最小主类 `fclce.Bootstrap` 启动（stdout/stderr 重定向临时文件、单进程仅一次）；`JvmLauncher` 的 JNI 自检改为使用内置 `Runtime/java_runtimes/java-*-openjdk` 部署计划并追加 `-Djava.home`。**以上均为代码路径，未真机验证**：模拟器/无 JIT 环境会失败，真机需侧载（TrollStore/StikDebug）并开启 JIT/TX；`RuntimeBridge.start()` 仍恒失败、`status()` 仍恒 `.notIntegrated`、`RuntimeCapability.isGameRuntimeReady()` 仍恒 `false`，游戏启动、图形桥、输入桥未接通，本版仍不能进游戏。
2. **图形表面与转译渲染未接通**：`RendererPolicy` 的转译链 `integrated` 仍为 `.notIntegrated`（`anyBinaryBundled=true`）；R2.2 只对 7 个库做 `dlopen`/`dlsym`（外加 MetalANGLE EGL 初始化探测），**没有任何 `gl*` 渲染调用、没有 EGLContext/surface、没有帧输出**；M4 的立方体自检是纯 Metal 代码路径，与「游戏画面」无关（非 MC 方块 / 非游戏画面）。LWJGL 的 `libglfw.dylib` 等为 macOS 构建，iOS 不可加载（见 §2.4），窗口路径仍待后续。
3. **输入注入未接通**：`InputBridge` 只有事件分发管线与契约映射，`DisplayInputForwardingContract.injectionStatus` 仍为未注入、`injectionEnabled=false`；R2.2 的 JVM 内 native→Java 输入回环自检（`nativeInputSelfTest`）只把事件写进 Java 侧 `InputSink`（计数 + `snapshot()`），**不进游戏**；Swift 侧推送接口保留未启用（JLI 返回前 JVM 已销毁）。
4. **真实 `.minecraft` 安装未接通**：`MinecraftDirectoryLayout` / `VersionJsonLoader` / `ClasspathBuilder` / `AssetIndexLoader` 都是纯函数与样例数据；版本安装链路本身仍是占位（V-03/V-04 缺口），没有真的装出过一个可启动版本。
5. **未真机验证**：本开发环境为 Linux，无 macOS / Xcode / iOS SDK，**IPA 未在本地编译**，R1 的全部结论都来自「代码 + CI 工作流」层面；`FCL-CE.entitlements` 新增的 `com.apple.developer.kernel.extended-virtual-addressing` 与 `com.apple.developer.kernel.increased-memory-limit` 是否被侧载环境内核接受、JVM 是否能真的申请到堆，都**未在真机验证**。
6. **未做**：arm64e 单独切片（当前按打包结果原样保留）、按版本按需裁剪（4 套 JRE 全量打包，未做运行时按版本挑选）、IPA 瘦身、下载断点续传；**iOS 版 GLFW / 自研窗口桥未做**（LWJGL 自带 `libglfw` 为 macOS 构建，iOS 不可加载，GLFW 窗口路径待后续里程碑）。

---

## 7. 法务记录（2026-12-26）

1. **用户明确决定（覆盖既有 Gate 1.5）**：2026-12-26，用户明确选择「**JRE 与渲染器全部内置**」，即以「随 IPA 内置 4 套 JRE + 5 类渲染库 + 3 套 LWJGL」为 v0.3.4 R1 的产品形态。该决定**覆盖**此前 Gate 1.5 的「JRE 不进 IPA（最高优先级红线）」结论（见 `docs/THIRD_PARTY_NOTICES.md` T03 结论第 1 条、`docs/legal-openjdk-review.md`）。文档按此如实记录，不再声称「IPA 内零第三方二进制」。
2. **风险未消除，反而直接触发分发义务**：内置即构成 GPLv2 意义上的分发，因此 OpenJDK 侧的 GPLv2 §1/§2/§3 义务（保留版权与免责声明、随附 `LICENSE` + `ASSEMBLY_EXCEPTION` + `THIRD_PARTY_README`、标明修改点与日期、提供完整对应源码**或** ≥3 年面向任何第三方成本价的书面源码要约、网络下载须同地点提供源码等价访问）**已经在被触发**。目前只落了许可文本（`Runtime/licenses/`），**源码/要约尚未落实**（对应 Gate 2 待办）。
3. **GPL-2.0-only 与 GPL-3.0 的兼容风险仍在**：OpenJDK 8 核心 HotSpot（`libjvm.dylib`）为 **GPL-2.0-only**（**不带 CPE**），与本项目 GPL-3.0 严格不兼容；CPE 不能自动消解冲突，也不能把 "only" 升级为 "or later"。**必须由专业开源律师结合最终进程/链接架构出具书面意见**，在此之前不得认定合法、不得对外宣称合规。
4. **上游基线仍未核实**：R1 的 4 套 JRE 来自 `Witch-Launcher/JDK-Java_iOS` release `jre-runtimes-20261108`（每项已固定 SHA-256）；其完整对应源码范围（上游森林 commit、补丁集、构建脚本）**尚未锁定**，是 Gate 1/2 的硬待办。
5. **仅侧载**：本产物不通过 App Store 分发（JIT、模拟器执行、GPL 三重障碍；App Store Review Guideline 2.5.2 亦不允许下载/执行代码）。对外分发前必须先过律师复核与 Gate 2。
6. **Gate 状态总表**：Gate 1.5（JRE 不进 IPA）→ **已被用户决定覆盖**；Gate 1 其余项（律师复核 GPL-2.0-only 与 GPL-3.0 集成形态、核实基线、剔除 Lucida（R1 已由 CI 强制剔除）、清理 Android 残留、LGPL 策略、逐文件许可核实）→ **仍待办**；Gate 2（GPLv2 §3 源码等价访问 / ≥3 年书面要约、标明修改点、补全其他组件许可全文、更新登记表、保留署名）→ **仍待办**；Gate 3（上游更新重跑 Gate 1–2、保存历史源码与要约 ≥3 年、商用/上架前律师意见）→ **持续待办**。**风险未因 R1 内置而消除。**
7. **本项目自身许可**：GPL-3.0；社区非官方版，与 FCL-Team 官方无关；原项目署名 FCL-Team（<https://github.com/FCL-Team/FoldCraftLauncher/releases/tag/1.3.1.5>）。
8. **v0.3.6 R2.2 变更记录（2026-12-27，追加记录，不改写上文）**：新增的 `Runtime/bridge/libfclcebridge.dylib` 与 `Tools/graphics-bridge/**` **全部为本项目原创**（第一方），**未新增任何第三方二进制**，12 项第三方资产清单与 SHA-256 未变；唯一新增的第三方**文本**依赖是构建期使用的 OpenJDK 8u `jni.h` / `jni_md.h`（`GPL-2.0-only WITH Classpath-exception-2.0`，仅编译期、不进 IPA，见 §1 与 `docs/THIRD_PARTY_NOTICES.md`）。上述 Gate 1–3 待办与风险状态**不因 R2.2 改变**（GPL-2.0-only 与 GPL-3.0 兼容风险、GPLv2 §3 源码/要约义务仍未消除，仅侧载、不进 App Store）。另外本轮确认 **LWJGL 自带 `libglfw` 等为 macOS 构建、iOS 不可加载**，iOS 版 GLFW / 自研窗口桥列为后续待办（详见 §2.4 与 §6 第 6 条）。
9. **v0.3.6 R2.2 QA 第 1 轮修复（2026-12-27，追加记录）**：CI 桥编译命令补 `-dynamiclib`（文档/注释 6 处副本同步）；新增 `NativeBridge.nativeShutdown()` 导出（导出符号 9 → **10**，CI/manifest/文档同步），承认 `JLI_Launch` 返回即 `DestroyJavaVM`，Swift 侧输入推送本轮不可达（`JniBridge` 删除 `push`/`snapshot`/`pushDemoEvents`，自检页改为固定说明，C 接口保留为 R2.3 契约）；**未新增任何第三方组件或二进制**，12 项资产与 SHA-256 未变，Gate 1–3 待办与风险状态不变。

---

## 8. 复现与核对方式

```bash
# 1) 看 CI 固定了什么（来源 URL / SHA-256 / 清理 / 桥编译 / 校验）
grep -n "^      - name:" .github/workflows/build-ios.yml          # 步骤名与顺序
sed -n '/Fetch embedded runtime assets/,/Build first-party JNI bridge dylib/p' .github/workflows/build-ios.yml
sed -n '/Build first-party JNI bridge dylib/,/Generate Xcode project/p' .github/workflows/build-ios.yml
sed -n '/Verify embedded runtime in IPA payload/,/List export result/p' .github/workflows/build-ios.yml

# 2) 看 App 侧静态清单、桥探测与只读清点
cat Runtime/EmbeddedRuntimeInventory.swift
cat Runtime/GraphicsBridge.swift        # 7 库目录 + Mach-O 平台解析 + 静态探测
cat Runtime/JniBridge.swift             # 第一方桥的 dlopen/dlsym 只读探测（Swift 侧推送本轮未启用）

# 3) 看第一方桥源码与 7 库符号表
cat Tools/graphics-bridge/include/fclce_bridge.h
grep -n "kFclGraphicsLibraries" -A 12 Tools/graphics-bridge/src/fclce_graphics.m
grep -rn "jni.h\|jni_md.h 的边界" Tools/graphics-bridge/include/PROVENANCE.md

# 4) 看自检断言（第 13 节 4 条 + R2.1 第 14 节 11 条 + R2.2 第 15 节 20 条）
grep -n "13\." Core/Utils/PortingSelfCheck.swift
grep -n "14\." Core/Utils/PortingSelfCheck.swift
grep -n "15\." Core/Utils/PortingSelfCheck.swift
grep -c '^\s*check(' Core/Utils/PortingSelfCheck.swift   # 203 个调用点（含 8 个失败兜底分支）

# 5) 复核 Java 字节码版本（须为 52）
javap -verbose Resources/JliSelfCheck/fclce/bridge/GraphicsBridgeProbe.class | grep 'major version'
```

> 本文档与 `docs/THIRD_PARTY_NOTICES.md`、`docs/legal-openjdk-review.md`（末节变更记录）、`docs/ios-parity-checklist.md` §17.5 / §17.6 / §17.7 口径一致；任何一项变更（新增/替换资产、改 SHA-256、接通图形/输入/游戏启动）都必须同步更新这几处。**当前版本口径：v0.3.6 R2.2（断言 206 条：`UIScale` 11 + `PortingSelfCheck` 195，203 个 `check(` 调用点含 8 个失败兜底分支）**；历史口径（175 / 186）仅作留档。

## 变更记录：v0.3.7 R2.3（T01–T03，仅末尾追加，不改写上文历史段）

- **版本号与包结构**：`App/Info.plist` 由 `0.3.6/38` 升至 `0.3.7/39`；CI 新增 `Fetch Amethyst pinned commit (SHA-256)` 与 `Build first-party Amethyst native bridge (R2.3)` 步骤，产出 `Runtime/bridge/libfclceamethyst.dylib`（`-install_name @rpath/libfclceamethyst.dylib`，rpath `@loader_path/../renderers` + `@executable_path/Runtime/renderers`）与 `Runtime/licenses/AMETHYST-GPL-3.0.txt`（35,156 字节）；现有 `chmod 755` + `ldid -S` 循环自动覆盖新增 Mach-O。12 项既有资产与 SHA-256 完全未变。
- **移植来源与许可**：原生桥移植自 Amethyst-iOS `f98c4133c72d39e06ceac42b57cc4477c52105fc`（GPL-3.0，归档 SHA-256 `b8cdd0bb8b541b3baf87b86f36a5cd9b8634455c512b80fd525696d8f2ffde5b`），上游版权头与许可全文保留；上游 `fishhook` submodule 在归档中为空，改由第一方 BSD-3-Clause `fclce_fishhook.c` 提供最小重绑定。EGL/GL 链指向随包 `libEGL.framework/libEGL` + `libGLESv2.framework/libGLESv2` + `libgl4es_114.dylib`，`org.lwjgl.opengl.libname=libgl4es_114.dylib`；patched `GLFW.java` + `RegisterNatives` 绕开 macOS `libglfw.dylib`。
- **断言与 Mach-O 口径**：本轮**不新增**纯函数断言，成功路径总数仍为 **206**（`UIScale` 11 + `PortingSelfCheck` 195，203 个 `check(` 调用点含 8 个失败兜底分支），历史口径 175 / 186 仅留档；Runtime Mach-O 预期由 171 增至 **172**（+`libfclceamethyst.dylib`），沿用打印实际值、不硬编码断言、最低门槛 `>= 172` 的口径。
- **诚实边界**：R2.3 仅完成常驻 JVM 基础设施 + 真实 `eglCreateWindowSurface(CAMetalLayer)`/`eglCreateContext`/`glGetString` 自检代码路径，`RuntimeBridge.status()` 仍 `.notIntegrated`、`isGameRuntimeReady()` 仍 false，所有不可用原因与文案仍写明「未真机验证、本版仍不能进游戏」；Gate 1–3 法务待办与风险状态不变。

## 变更记录：v0.3.7 R3（T04–T05，仅末尾追加，不改写上文历史段）

- **版本号与 12 项资产**：`App/Info.plist` 仍为 `0.3.7/39`；12 项既有资产与 SHA-256 **完全未变**；CI `Fetch embedded runtime assets (pinned SHA-256)` 步骤未改。
- **新增 patched Java 产物**：新增 `Setup JDK 8 for patched Java launchers (R3)`（Temurin 8）与 `Build patched Java launchers (R3)` 步骤，脚本 `Tools/native-bridge/scripts/build-java-bridge.sh` 产出 `Runtime/bridge/fclce-pojav-glfw.jar`、`fclce-pojav-launcher.jar`、`patchjna_agent.jar`、`libs_caciocavallo/*.jar`、`libs_caciocavallo17/*.jar`；`runtime-manifest.json` `release` 改 `v0.3.7-R3` 并新增 `nativeBridge` 段（主类 `net.kdt.pojavlaunch.PojavLauncher`、参数 `<username> <versionId>`、-cp 前置两个 patched jar、AME_HOME/GAME_DIR、JNI 契约摘要）。`fetch-amethyst.sh` 同步按需抽取 `JavaApp/libs/**/*.jar`。
- **打包后校验**：`Verify embedded runtime in IPA payload` 新增新 jar 存在/非空、`PojavLauncher.class`/`PojavClassLoader.class`/`GLFW.class`/`CallbackBridge.class`/`FclLaunchConfig.class`、`javap -verbose` major 52、`javap -s` CallbackBridge JNI 描述符、`manifest.nativeBridge` 段校验；原有 10 个 R2.2 导出符号与 R2.3 `libfclceamethyst.dylib` 符号/无 libglfw/rpath/GPL 全文校验保持不变。
- **断言与 Mach-O 口径**：本轮**不新增**纯函数断言，成功路径总数仍为 **206**（`UIScale` 11 + `PortingSelfCheck` 195，203 个 `check(` 调用点含 8 个失败兜底分支）；Runtime Mach-O 下限仍 `>= 172`（jar 与 java class 不计入 Mach-O），打印实际值不硬编码。
- **诚实边界**：R3 完整启动链与输入链代码就绪，**未真机验证、本版仍不能进游戏**；须先过 `docs/NATIVE_BRIDGE_PORT_PLAN.md` §6.3 R2.3/R3 真机门禁后才允许升级 `RuntimeBridge` 能力位与文案；许可署名见 `docs/THIRD_PARTY_NOTICES.md` R3 末尾追加段，Gate 1–3 法务状态不变。

## QA Round 1 修复补记（v0.3.7 R3，仅末尾追加）

- `Build patched Java launchers (R3)` 增编 `libawt_xawt.dylib`（上游 `xawt_fake.m`，`-install_name @rpath/libawt_xawt.dylib`），落 `Runtime/bridge/libawt_xawt.dylib` 并拷入 4 套 JRE `lib/`；manifest `nativeBridge.awtXawt` 与载荷校验同步记录；Runtime Mach-O 预期由 172 增至 **177**（1 bridge + 4 JRE lib），沿用打印实际值、不硬编码断言、下限 `>= 172` 的口径；12 项既有资产 SHA-256 与 206 断言（203 `check(`）不变。
- `Verify embedded runtime in IPA payload` 的 Amethyst 符号清单补 `_fclce_amethyst_input_cursor`、`_pojavSetWindowHint`、`_pojavGetCurrentContext`；新增 `libawt_xawt.dylib` 存在性检查；`build-java-bridge.sh` 校验 `pojav*` 符号与 C 定义双向对齐。
- **未真机验证、本版仍不能进游戏**，Gate 1–3 法务待办与风险状态不变。

> CI JDK 8 来源更正（仅末尾追加，不改写上文历史段）：`actions/setup-java@v4` 的 Temurin 在 macOS arm64 不提供 JDK 8（最低 11），`Setup JDK 8 for patched Java launchers (R3)` 改为 `actions/setup-java@v5` + `distribution: zulu`（Zulu 8 支持 macOS ARM64），`build-java-bridge.sh` 与 manifest `jdk` 同步改为 Zulu 8；`javac -source 8 -target 8 -XDignore.symbol.file`、major 52 校验与「未真机验证，本版仍不能进游戏」口径不变。
