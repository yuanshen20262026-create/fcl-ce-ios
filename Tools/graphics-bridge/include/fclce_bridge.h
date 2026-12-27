/*
 * fclce_bridge.h —— FCL-CE 第一方 JNI 桥的公开 C API（v0.3.6 R2.2，原创）。
 *
 * 用途：
 *   1) Swift 侧（Runtime/JniBridge.swift）用 dlsym 解析本文件的 4 个 C 符号；
 *   2) JNI 侧（fclce_bridge.m 内的 Java_fclce_bridge_NativeBridge_* 导出函数）调用图形探测函数；
 *   3) CI 用 `nm -gU <dylib> > build/bridge_exports_pre.txt` 后逐符号校验导出符号齐全。
 *
 * 生命周期（v0.3.6 R2.2）：本项目单进程只跑一次 `JLI_Launch`，标准 OpenJDK launcher 在 Java `main`
 * 返回后立即 `DestroyJavaVM`。故下列 `input_ready` / `input_push` / `input_snapshot` **只在 JVM 存活期间有效**：
 * Java 探针 `main` 返回前会调用 `NativeBridge.nativeShutdown()` 清空 C 侧状态，JLI 返回后
 * `fclce_bridge_input_ready()` 恒为 0、`fclce_bridge_input_push()` 返回 -1（不会对已销毁 JavaVM 调
 * `GetEnv` / `AttachCurrentThread`）。Swift 侧本轮不提供推送按钮，C API 保留供 R2.3 常驻 JVM 使用。
 *
 * 诚实边界：本 dylib 只做「库加载 / 符号解析 / MetalANGLE EGL 初始化探测 / JVM 内 native→Java 输入回环自检」，
 * 不创建任何游戏表面或 GL 上下文、不绑定 UIView/CAMetalayer、不注入游戏；未真机验证，不能进游戏。
 */

#ifndef FCLCE_BRIDGE_H
#define FCLCE_BRIDGE_H

#include <stddef.h>

/// 桥 API 版本（与 Swift 侧 `JniBridge` 期望值、runtime-manifest.json 的 firstPartyBridge.apiVersion 一致）。
#define FCLCE_BRIDGE_API_VERSION 1

#ifdef __cplusplus
extern "C" {
#endif

/// 返回 `FCLCE_BRIDGE_API_VERSION`（当前 1）。
int fclce_bridge_api_version(void);

/// 输入回环是否就绪：1 = JavaVM 已保存且 `fclce.bridge.InputSink` 全局引用与方法 ID 均已缓存；0 = 未就绪。
/// **仅 JVM 存活期间**：Java 探针在 `main` 返回前调用 `nativeShutdown()`，故 `JLI_Launch` 返回后恒为 0。
int fclce_bridge_input_ready(void);

/// 向 Java 侧 `fclce.bridge.InputSink.onEvent(int kind, int code, float x, float y)` 推送一个事件。
/// kind 编码固定：0=keyDown、1=keyUp、2=pointerDown、3=pointerMove、4=pointerUp、
/// 5=gamepadButton、6=gamepadAxis、7=gyroscope。
/// **仅 JVM 存活期间有效**（JLI 自检返回前 JVM 已 DestroyJavaVM，Swift 侧本轮不可达；保留供 R2.3 常驻 JVM）。
/// - 返回 0：成功；
/// - 返回 -1：无 JavaVM（尚未加载或已 `nativeShutdown`）或环境不可用；
/// - 返回 -2：JNI 异常（已在内部 ExceptionClear）；
/// - 返回 -3：`fclce.bridge.InputSink` 类或方法缺失（已在内部 ExceptionClear）。
int fclce_bridge_input_push(int kind, int code, float x, float y);

/// 调用 Java 侧 `fclce.bridge.InputSink.snapshot()` 并把结果写入 `out`（最多 cap-1 字节 + NUL）。
/// **仅 JVM 存活期间有效**（同上；保留供 R2.3 常驻 JVM）。
/// - 返回 ≥ 0：写入字节数（不含 NUL）；**返回 0 表示合法空串**（`out[0] == '\0'`）；
/// - 返回 -1：无 JavaVM（尚未加载或已 `nativeShutdown`）、入参非法（`out == NULL || cap == 0`）或
///   `snapshot()` 返回 null；
/// - 返回 -2：JNI 异常（已在内部 ExceptionClear）；
/// - 返回 -3：`fclce.bridge.InputSink` 类或 `snapshot` 方法缺失（与 `input_push` 口径统一）。
int fclce_bridge_input_snapshot(char *out, size_t cap);

/// 探测 `runtime_root` 下固定顺序的 7 个渲染库（dlopen → dlsym 统计必需符号 → dlclose）。
/// 输出为单行 ASCII，各项以 "; " 分隔，形如：
///   `gl4es=loaded symbols=5/5; metalangle_egl=loaded symbols=7/7; ...`
/// 失败项形如 `id=dlopen_failed(<单行化、截断 120 字节的 dlerror>)` 或 `id=symbols_incomplete n/n missing=<首个缺失>`。
/// 返回写入字节数（不含 NUL）；参数非法或缓冲区不足返回 -1。绝不崩溃。
int fclce_graphics_probe(const char *runtime_root, char *out, size_t cap);

/// MetalANGLE EGL 初始化探测（dlopen libEGL → eglGetDisplay/eglInitialize/eglQueryString → eglTerminate → dlclose）。
/// 输出单行 ASCII，成功形如 `egl=ok via=default version=... vendor=... client_apis=...`；
/// 失败形如 `egl=fail via=default|metal_platform stage=display|initialize error=0x%04x default_display_null=0|1`、
/// `egl=fail stage=dlopen error=<dlerror>` 或 `egl=fail stage=symbols missing=<name>`。
/// 返回写入字节数（不含 NUL）；参数非法或缓冲区不足返回 -1。绝不崩溃。
int fclce_graphics_egl_probe(const char *runtime_root, char *out, size_t cap);

#ifdef __cplusplus
}
#endif

#endif /* FCLCE_BRIDGE_H */
