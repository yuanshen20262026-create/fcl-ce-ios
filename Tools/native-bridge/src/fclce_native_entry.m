/*
 * Swift -> Amethyst 原生桥 C 入口（v0.3.7 R2.3 / T02，第一方原创，GPL-3.0）。
 *
 * 定义跨翻译单元共享的 environ.h 全局变量（单一定定义，避免上游重复定义），
 * 提供 Swift dlsym 入口：输入派发、JVM 环境准备、EGL 自检、错误回调。
 * 输入链：fclce_amethyst_input_* -> CallbackBridge_nativeSend* -> events[] -> GLFW_invoke_*。
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdatomic.h>
#import <stdarg.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

#include "fclce_amethyst_env.h"
#include "fclce_native_config.h"
#include "fclce_native_entry.h"
#include "fclce_surface_registry.h"
#include "glfw_keycodes.h"

/* environ.h 全局状态的唯一定义（C 与 ObjC 翻译单元共享）。 */
atomic_size_t eventCounter = 0;
GLFWInputEvent events[FCLCE_MAX_EVENTS];
double cursorX = 0.0, cursorY = 0.0, cLastX = 0.0, cLastY = 0.0;
jmethodID method_internalWindowSizeChanged = NULL;
jclass bridgeClazz = NULL;
jclass vmGlfwClass = NULL;
jboolean isGrabbing = JNI_FALSE;
jbyte *keyDownBuffer = NULL;
JavaVM *runtimeJavaVMPtr = NULL;
JNIEnv *runtimeJNIEnvPtr = NULL;
long showingWindow = 0;
bool isInputReady = false;
bool isCursorEntered = false;
bool isUseStackQueueCall = true;
int windowWidth = 0;
int windowHeight = 0;
int physicalWidth = 0;
int physicalHeight = 0;
int guiScale = 1;
float resolutionScale = 1.0f;

GLFW_invoke_Char_func *GLFW_invoke_Char = NULL;
GLFW_invoke_CharMods_func *GLFW_invoke_CharMods = NULL;
GLFW_invoke_CursorEnter_func *GLFW_invoke_CursorEnter = NULL;
GLFW_invoke_CursorPos_func *GLFW_invoke_CursorPos = NULL;
GLFW_invoke_FramebufferSize_func *GLFW_invoke_FramebufferSize = NULL;
GLFW_invoke_Key_func *GLFW_invoke_Key = NULL;
GLFW_invoke_MouseButton_func *GLFW_invoke_MouseButton = NULL;
GLFW_invoke_Scroll_func *GLFW_invoke_Scroll = NULL;
GLFW_invoke_WindowPos_func *GLFW_invoke_WindowPos = NULL;
GLFW_invoke_WindowSize_func *GLFW_invoke_WindowSize = NULL;

/* 错误回调（Swift 可注册用于弹窗；默认仅脱敏日志）。 */
static void (*gErrorHandler)(const char *title, const char *message) = NULL;

int fclce_amethyst_bridge_api_version(void) {
    return FCLCE_BRIDGE_API_VERSION;
}

/* 脱敏：过滤 Session ID 与 accessToken / token= 之后的明文凭据，单行化输出。 */
static void fclce_redact_into(char *dst, size_t dstSize, const char *src) {
    size_t pos = 0;
    const char *cursor = src;
    while (*cursor && pos + 1 < dstSize) {
        const char *keyword = NULL;
        size_t keywordLen = 0;
        static const char *const kKeywords[] = {
            "Session ID is ",
            "Session ID: ",
            "accessToken",
            "--accessToken",
            "access_token",
            "token=",
            "token: "
        };
        for (size_t k = 0; k < sizeof(kKeywords) / sizeof(kKeywords[0]); k++) {
            size_t len = strlen(kKeywords[k]);
            if (strncmp(cursor, kKeywords[k], len) == 0) {
                keyword = kKeywords[k];
                keywordLen = len;
                break;
            }
        }
        if (keyword) {
            int written = snprintf(dst + pos, dstSize - pos, "%s<censored>", keyword);
            if (written < 0) {
                break;
            }
            pos += (size_t)written < dstSize - pos ? (size_t)written : dstSize - pos - 1;
            cursor += keywordLen;
            /* 跳过原值直到空白或引号，避免 token 明文残留。 */
            while (*cursor && *cursor != ' ' && *cursor != '\t' && *cursor != '"' && *cursor != '\'') {
                cursor++;
            }
            continue;
        }
        char ch = *cursor++;
        if (ch == '\r' || ch == '\n') {
            ch = ' ';
        }
        dst[pos++] = ch;
    }
    dst[pos] = '\0';
}

void fclce_log_msg(const char *fmt, ...) {
    if (!fmt) {
        return;
    }
    char raw[1024];
    char clean[1024];
    va_list args;
    va_start(args, fmt);
    vsnprintf(raw, sizeof(raw), fmt, args);
    va_end(args);
    raw[sizeof(raw) - 1] = '\0';
    fclce_redact_into(clean, sizeof(clean), raw);
    fprintf(stderr, "[FCLCE-AMETHYST] %s\n", clean);
    fflush(stderr);
}

int fclce_amethyst_input_key(int key, int scancode, int action, int mods) {
    if (!isInputReady) {
        return 0;
    }
    CallbackBridge_nativeSendKey(key, scancode, action, mods);
    return 1;
}

int fclce_amethyst_input_mouse(int button, int action, int mods) {
    if (!isInputReady) {
        return 0;
    }
    CallbackBridge_nativeSendMouseButton(button, action, mods);
    return 1;
}

int fclce_amethyst_input_scroll(double xoffset, double yoffset) {
    if (!isInputReady) {
        return 0;
    }
    CallbackBridge_nativeSendScroll(xoffset, yoffset);
    return 1;
}

int fclce_amethyst_input_size(int width, int height) {
    physicalWidth = width;
    physicalHeight = height;
    int w = (width % 2 == 0) ? width : width - 1;
    int h = (height % 2 == 0) ? height : height - 1;
    fclce_set_surface_size(w, h);
    CallbackBridge_nativeSendScreenSize(w, h);
    return 1;
}

int fclce_amethyst_input_cursor(int action, double x, double y) {
    if (!isInputReady) {
        return 0;
    }
    CallbackBridge_nativeSendCursorPos((char)action, x, y);
    return 1;
}

void fclce_show_error(const char *title, const char *message) {
    char cleanTitle[256];
    char cleanMessage[768];
    fclce_redact_into(cleanTitle, sizeof(cleanTitle), title ? title : "FCL-CE");
    fclce_redact_into(cleanMessage, sizeof(cleanMessage), message ? message : "");
    fclce_log_msg("UIKit_showError title=%s message=%s（未真机验证，本版仍不能进游戏）",
                  cleanTitle, cleanMessage);
    if (gErrorHandler) {
        gErrorHandler(cleanTitle, cleanMessage);
    }
}

void fclce_set_error_handler(void (*handler)(const char *title, const char *message)) {
    gErrorHandler = handler;
}

const char *fclce_amethyst_egl_selftest(void) {
    return fclce_egl_selftest();
}
