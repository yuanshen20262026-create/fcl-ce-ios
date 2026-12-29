/*
 * Swift -> libfclceamethyst.dylib 入口 C ABI（v0.3.7 R2.3 / T01，第一方原创，GPL-3.0）。
 *
 * 所有函数均通过 dlsym 获取，不引入 Xcode bridging header。
 * `fclce_amethyst_egl_selftest()` 返回静态缓冲区中的单行结构化结果：
 *   成功：FCLCE_EGL_SELFTEST_OK gl_version=... gl_renderer=... gl_vendor=... egl_vendor=... surface=CAMetalLayer
 *   失败：FCLCE_EGL_SELFTEST_FAIL stage=... error=...
 * 真实执行 eglGetDisplay -> ... -> glGetString -> eglDestroy* -> eglTerminate；
 * 不创建游戏窗口、不启动 JVM/游戏，失败如实返回，绝不伪造成功。
 * 未真机验证，本版仍不能进游戏。
 */
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/** 桥 API 版本（FCLCE_BRIDGE_API_VERSION）。 */
int fclce_amethyst_bridge_api_version(void);

/** 键盘事件 -> CallbackBridge_nativeSendKey；返回 1 已派发、0 未就绪。 */
int fclce_amethyst_input_key(int key, int scancode, int action, int mods);
/** 鼠标按键 -> CallbackBridge_nativeSendMouseButton。 */
int fclce_amethyst_input_mouse(int button, int action, int mods);
/** 滚轮 -> CallbackBridge_nativeSendScroll。 */
int fclce_amethyst_input_scroll(double xoffset, double yoffset);
/** 表面尺寸 -> CallbackBridge_nativeSendScreenSize。 */
int fclce_amethyst_input_size(int width, int height);
/** 光标 -> CallbackBridge_nativeSendCursorPos（action 同 ACTION_*）。 */
int fclce_amethyst_input_cursor(int action, double x, double y);

/**
 * 准备常驻 JVM 环境（等价 Amethyst init_loadDefaultEnv + 最小 hook + 环境变量）。
 * 成功返回 1；不创建 JVM、不启动游戏。
 */
int fclce_amethyst_prepare_jvm_env(
    const char *javaHome,
    const char *ameHome,
    const char *gameDir,
    const char *renderer,
    int width,
    int height
);

/** mmap 连续虚存探针（sizeMB 兆字节）；通过返回 1，失败返回 0。 */
int fclce_validate_virtual_memory_space(int sizeMB);

/**
 * C 侧 14 参数 JLI_Launch 封装（供非 Swift 调用方使用；Swift 侧仍复用 JliSymbolTable）。
 * 阻塞到 JVM 退出；不调用 nativeShutdown。
 */
int fclce_amethyst_launch_jvm(int argc, const char **argv);

/** 真实 EGL/GL 上下文自检（单行结构化结果，永不伪造成功）。 */
const char *fclce_amethyst_egl_selftest(void);
/** 兼容 §3.2 A3 命名：与 fclce_amethyst_egl_selftest 等价。 */
const char *fclce_egl_selftest(void);

/** Java UIKit.showError -> 脱敏日志 + 可选 Swift 回调。 */
void fclce_show_error(const char *title, const char *message);
/** 注册 Swift 错误回调（传 NULL 取消）；不持有回调之外的状态。 */
void fclce_set_error_handler(void (*handler)(const char *title, const char *message));

#ifdef __cplusplus
}
#endif
