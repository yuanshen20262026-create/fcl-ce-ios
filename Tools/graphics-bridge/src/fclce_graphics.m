/*
 * fclce_graphics.m —— FCL-CE 第一方图形桥：7 库 dlopen/符号探测 + MetalANGLE EGL 初始化探测（v0.3.6 R2.2，原创）。
 *
 * 仅依赖 <dlfcn.h> / <stdint.h> / <string.h> / <stdio.h> / <stdlib.h> / <stdarg.h> 与 @autoreleasepool，
 * 不 import Foundation / UIKit；CI 链接 -framework Foundation 只为提供 libobjc 与 autoreleasepool 运行时。
 *
 * 诚实边界（必须与 docs/RUNTIME_ASSETS.md §2.4 一致）：
 *   - 只做 dlopen → dlsym → dlclose；不调用任何 gl…/egl… 渲染入口（EGL 只走 eglGetDisplay/eglInitialize/
 *     eglQueryString/eglTerminate 这条初始化探测路径）；
 *   - 不创建任何游戏表面 / GL 上下文、不绑定 UIView / CAMetalLayer、不注入游戏；
 *   - 未真机验证，本版仍不能进游戏。
 */

#include "fclce_bridge.h"

#include <dlfcn.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ------------------------------------------------------------------------- */
/* 单行 ASCII 输出缓冲                                                        */
/* ------------------------------------------------------------------------- */

/// 定长输出缓冲：任何越界都只置 overflow 标记，绝不越写、绝不静默截断。
typedef struct {
    char *buffer;
    size_t capacity;
    size_t length;
    int overflow;
} FclOutBuffer;

static void FclOutInit(FclOutBuffer *out, char *buffer, size_t capacity) {
    out->buffer = buffer;
    out->capacity = capacity;
    out->length = 0;
    out->overflow = 0;
    if (buffer != NULL && capacity > 0) {
        buffer[0] = '\0';
    }
}

static void FclOutAppendText(FclOutBuffer *out, const char *text) {
    if (out == NULL || out->overflow != 0 || out->buffer == NULL || out->capacity == 0 || text == NULL) {
        return;
    }
    size_t textLength = strlen(text);
    if (out->length + textLength + 1 > out->capacity) {
        out->overflow = 1;
        return;
    }
    memcpy(out->buffer + out->length, text, textLength);
    out->length += textLength;
    out->buffer[out->length] = '\0';
}

/// 追加格式化文本（上限 512 字节；超限按溢出处理，调用方必须先把长文本单行化/截断）。
static void FclOutAppendFormat(FclOutBuffer *out, const char *format, ...) {
    if (out == NULL || out->overflow != 0 || out->buffer == NULL || out->capacity == 0 || format == NULL) {
        return;
    }
    char scratch[512];
    va_list arguments;
    va_start(arguments, format);
    int written = vsnprintf(scratch, sizeof(scratch), format, arguments);
    va_end(arguments);
    if (written < 0) {
        out->overflow = 1;
        return;
    }
    if ((size_t)written >= sizeof(scratch)) {
        out->overflow = 1;
        return;
    }
    FclOutAppendText(out, scratch);
}

/// 把任意 C 字符串拷成单行 ASCII：控制字符（含 \r \n \t）与 DEL 替换为空格，非 ASCII 字节替换为 '?'，
/// 并截断到 limit 字节（结果恒以 NUL 结尾）。
static void FclCopySingleLine(const char *source, char *destination, size_t capacity, size_t limit) {
    if (destination == NULL || capacity == 0) {
        return;
    }
    destination[0] = '\0';
    if (source == NULL) {
        return;
    }
    size_t effectiveLimit = limit;
    if (effectiveLimit > capacity - 1) {
        effectiveLimit = capacity - 1;
    }
    size_t index = 0;
    while (index < effectiveLimit && source[index] != '\0') {
        unsigned char raw = (unsigned char)source[index];
        char safe;
        if (raw >= 0x20 && raw < 0x7f) {
            safe = (char)raw;
        } else if (raw >= 0x80) {
            safe = '?';
        } else {
            safe = ' ';
        }
        destination[index] = safe;
        index += 1;
    }
    destination[index] = '\0';
}

/* ------------------------------------------------------------------------- */
/* 7 个内置渲染库的固定探测表                                                 */
/* ------------------------------------------------------------------------- */

/// 单个库的探测描述（id、相对 Runtime 的路径、必需符号表）。
typedef struct {
    const char *identifier;
    const char *relativePath;
    const char *const *requiredSymbols;
    size_t requiredSymbolCount;
} FclGraphicsLibrarySpec;

/* 符号名取自 llvm-nm 实测导出符号（符号名不带前导下划线，dlsym 自动匹配 Mach-O 的 `_` 前缀）。 */

static const char *const kGl4esSymbols[] = {
    "gl4es_GetProcAddress",
    "glGetString",
    "glCreateShader",
    "glDrawArrays",
    "glViewport"
};

static const char *const kMetalAngleEGLSymbols[] = {
    "eglGetDisplay",
    "eglInitialize",
    "eglQueryString",
    "eglGetProcAddress",
    "eglCreateContext",
    "eglMakeCurrent",
    "eglTerminate"
};

static const char *const kMetalAngleGLESSymbols[] = {
    "glGetString",
    "glCreateShader",
    "glCompileShader",
    "glUseProgram",
    "glDrawArrays",
    "glReadPixels",
    "glViewport"
};

static const char *const kMoltenVKSymbols[] = {
    "vkCreateInstance",
    "vkEnumeratePhysicalDevices",
    "vkCreateDevice",
    "vkGetInstanceProcAddr",
    "vkQueueSubmit"
};

static const char *const kOSMesaSymbols[] = {
    "OSMesaCreateContextExt",
    "OSMesaMakeCurrent",
    "OSMesaDestroyContext",
    "OSMesaGetProcAddress",
    "OSMesaGetIntegerv"
};

static const char *const kGLAPISymbols[] = {
    "glapi_get_proc_address",
    "glapi_new_nop_table"
};

static const char *const kVirglSymbols[] = {
    "virgl_renderer_init",
    "virgl_renderer_get_cap_set",
    "virgl_renderer_execute"
};

/// 固定顺序：gl4es → metalangle_egl → metalangle_gles → moltenvk → osmesa → glapi → virgl。
/// 该顺序必须与 `Runtime/GraphicsBridge.swift` 的 `GraphicsBridgeCatalog.libraries` 完全一致。
static const FclGraphicsLibrarySpec kFclGraphicsLibraries[] = {
    { "gl4es", "renderers/libgl4es_114.dylib", kGl4esSymbols, sizeof(kGl4esSymbols) / sizeof(kGl4esSymbols[0]) },
    { "metalangle_egl", "renderers/libEGL.framework/libEGL", kMetalAngleEGLSymbols, sizeof(kMetalAngleEGLSymbols) / sizeof(kMetalAngleEGLSymbols[0]) },
    { "metalangle_gles", "renderers/libGLESv2.framework/libGLESv2", kMetalAngleGLESSymbols, sizeof(kMetalAngleGLESSymbols) / sizeof(kMetalAngleGLESSymbols[0]) },
    { "moltenvk", "renderers/libMoltenVK.dylib", kMoltenVKSymbols, sizeof(kMoltenVKSymbols) / sizeof(kMoltenVKSymbols[0]) },
    { "osmesa", "renderers/libOSMesa.8.dylib", kOSMesaSymbols, sizeof(kOSMesaSymbols) / sizeof(kOSMesaSymbols[0]) },
    { "glapi", "renderers/libglapi.0.dylib", kGLAPISymbols, sizeof(kGLAPISymbols) / sizeof(kGLAPISymbols[0]) },
    { "virgl", "renderers/libvirgl_test_server.dylib", kVirglSymbols, sizeof(kVirglSymbols) / sizeof(kVirglSymbols[0]) }
};

static const size_t kFclGraphicsLibraryCount = sizeof(kFclGraphicsLibraries) / sizeof(kFclGraphicsLibraries[0]);

/// 拼接 `<runtime_root>/<relative_path>`；超长返回 -1。
static int FclJoinPath(const char *runtimeRoot, const char *relativePath, char *destination, size_t capacity) {
    if (runtimeRoot == NULL || relativePath == NULL || destination == NULL || capacity == 0) {
        return -1;
    }
    int written = snprintf(destination, capacity, "%s/%s", runtimeRoot, relativePath);
    if (written < 0 || (size_t)written >= capacity) {
        destination[0] = '\0';
        return -1;
    }
    return 0;
}

/* ------------------------------------------------------------------------- */
/* 7 库 dlopen / dlsym 探测                                                   */
/* ------------------------------------------------------------------------- */

int fclce_graphics_probe(const char *runtime_root, char *out, size_t cap) {
    if (out == NULL || cap == 0) {
        return -1;
    }
    out[0] = '\0';
    if (runtime_root == NULL) {
        return -1;
    }
    const size_t rootLength = strlen(runtime_root);
    if (rootLength == 0 || rootLength > 2048) {
        return -1;
    }

    FclOutBuffer buffer;
    FclOutInit(&buffer, out, cap);

    @autoreleasepool {
        for (size_t index = 0; index < kFclGraphicsLibraryCount; index++) {
            const FclGraphicsLibrarySpec *spec = &kFclGraphicsLibraries[index];
            if (index > 0) {
                FclOutAppendText(&buffer, "; ");
            }
            char path[3072];
            if (FclJoinPath(runtime_root, spec->relativePath, path, sizeof(path)) != 0) {
                FclOutAppendFormat(&buffer, "%s=dlopen_failed(path_too_long)", spec->identifier);
                continue;
            }
            void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
            if (handle == NULL) {
                const char *error = dlerror();
                char clean[160];
                FclCopySingleLine(error != NULL ? error : "dlerror_unavailable", clean, sizeof(clean), 120);
                FclOutAppendFormat(&buffer, "%s=dlopen_failed(%s)", spec->identifier, clean);
                continue;
            }
            size_t missingCount = 0;
            const char *firstMissing = NULL;
            for (size_t symbolIndex = 0; symbolIndex < spec->requiredSymbolCount; symbolIndex++) {
                const char *symbolName = spec->requiredSymbols[symbolIndex];
                if (dlsym(handle, symbolName) == NULL) {
                    missingCount += 1;
                    if (firstMissing == NULL) {
                        firstMissing = symbolName;
                    }
                }
            }
            dlclose(handle);
            const size_t total = spec->requiredSymbolCount;
            const size_t resolved = total - missingCount;
            if (missingCount == 0) {
                FclOutAppendFormat(&buffer, "%s=loaded symbols=%zu/%zu", spec->identifier, resolved, total);
            } else {
                FclOutAppendFormat(&buffer, "%s=symbols_incomplete %zu/%zu missing=%s",
                                   spec->identifier,
                                   resolved,
                                   total,
                                   firstMissing != NULL ? firstMissing : "unknown");
            }
        }
    }

    if (buffer.overflow != 0) {
        // 缓冲区不足：清空输出，由调用方按 -1 处理（绝不返回半截结果）。
        out[0] = '\0';
        return -1;
    }
    return (int)buffer.length;
}

/* ------------------------------------------------------------------------- */
/* MetalANGLE EGL 初始化探测                                                  */
/* ------------------------------------------------------------------------- */

/// 仅本文件使用的最小 EGL 类型声明（不引入第三方 EGL 头文件）。
typedef void *FclEglDisplay;
typedef int32_t FclEglInt;
typedef uint32_t FclEglBoolean;

/* EGL 常量（Khronos 公开规范值，非源码复制）。 */
#define FCL_EGL_DEFAULT_DISPLAY ((void *)0)
#define FCL_EGL_VERSION 0x3054
#define FCL_EGL_VENDOR 0x3053
#define FCL_EGL_CLIENT_APIS 0x308D
#define FCL_EGL_EXTENSIONS 0x3055
#define FCL_EGL_NONE 0x3038
#define FCL_EGL_PLATFORM_ANGLE_ANGLE 0x3202
#define FCL_EGL_PLATFORM_ANGLE_TYPE_ANGLE 0x3203
#define FCL_EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE 0x3489

typedef FclEglDisplay (*FclEglGetDisplayFunction)(void *displayId);
typedef FclEglBoolean (*FclEglInitializeFunction)(FclEglDisplay display, FclEglInt *major, FclEglInt *minor);
typedef const char *(*FclEglQueryStringFunction)(FclEglDisplay display, FclEglInt name);
typedef FclEglBoolean (*FclEglTerminateFunction)(FclEglDisplay display);
typedef FclEglInt (*FclEglGetErrorFunction)(void);
typedef FclEglDisplay (*FclEglGetPlatformDisplayEXTFunction)(uint32_t platform,
                                                             void *nativeDisplay,
                                                             const FclEglInt *attributes);

int fclce_graphics_egl_probe(const char *runtime_root, char *out, size_t cap) {
    if (out == NULL || cap == 0) {
        return -1;
    }
    out[0] = '\0';
    if (runtime_root == NULL) {
        return -1;
    }
    const size_t rootLength = strlen(runtime_root);
    if (rootLength == 0 || rootLength > 2048) {
        return -1;
    }

    FclOutBuffer buffer;
    FclOutInit(&buffer, out, cap);

    @autoreleasepool {
        char path[3072];
        if (FclJoinPath(runtime_root, "renderers/libEGL.framework/libEGL", path, sizeof(path)) != 0) {
            FclOutAppendText(&buffer, "egl=fail stage=dlopen error=path_too_long");
        } else {
            void *handle = dlopen(path, RTLD_NOW | RTLD_LOCAL);
            if (handle == NULL) {
                const char *error = dlerror();
                char clean[160];
                FclCopySingleLine(error != NULL ? error : "dlerror_unavailable", clean, sizeof(clean), 120);
                FclOutAppendFormat(&buffer, "egl=fail stage=dlopen error=%s", clean);
            } else {
                void *getDisplaySymbol = dlsym(handle, "eglGetDisplay");
                void *initializeSymbol = dlsym(handle, "eglInitialize");
                void *queryStringSymbol = dlsym(handle, "eglQueryString");
                void *terminateSymbol = dlsym(handle, "eglTerminate");
                void *getErrorSymbol = dlsym(handle, "eglGetError");
                void *platformDisplaySymbol = dlsym(handle, "eglGetPlatformDisplayEXT");

                const char *missingSymbol = NULL;
                if (getDisplaySymbol == NULL) {
                    missingSymbol = "eglGetDisplay";
                } else if (initializeSymbol == NULL) {
                    missingSymbol = "eglInitialize";
                } else if (queryStringSymbol == NULL) {
                    missingSymbol = "eglQueryString";
                } else if (terminateSymbol == NULL) {
                    missingSymbol = "eglTerminate";
                } else if (getErrorSymbol == NULL) {
                    missingSymbol = "eglGetError";
                }

                if (missingSymbol != NULL) {
                    FclOutAppendFormat(&buffer, "egl=fail stage=symbols missing=%s", missingSymbol);
                } else {
                    FclEglGetDisplayFunction getDisplay = (FclEglGetDisplayFunction)getDisplaySymbol;
                    FclEglInitializeFunction initialize = (FclEglInitializeFunction)initializeSymbol;
                    FclEglQueryStringFunction queryString = (FclEglQueryStringFunction)queryStringSymbol;
                    FclEglTerminateFunction terminate = (FclEglTerminateFunction)terminateSymbol;
                    FclEglGetErrorFunction getError = (FclEglGetErrorFunction)getErrorSymbol;

                    const char *via = "default";
                    FclEglDisplay display = getDisplay(FCL_EGL_DEFAULT_DISPLAY);
                    FclEglInt defaultDisplayNull = (display == NULL) ? 1 : 0;

                    if (display == NULL && platformDisplaySymbol != NULL) {
                        // 默认 display 不可用时，尝试 ANGLE 的 Metal 平台 display（属性以 EGL_NONE 结尾）。
                        via = "metal_platform";
                        FclEglGetPlatformDisplayEXTFunction platformDisplay =
                            (FclEglGetPlatformDisplayEXTFunction)platformDisplaySymbol;
                        const FclEglInt attributes[3] = {
                            FCL_EGL_PLATFORM_ANGLE_TYPE_ANGLE,
                            FCL_EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE,
                            FCL_EGL_NONE
                        };
                        display = platformDisplay((uint32_t)FCL_EGL_PLATFORM_ANGLE_ANGLE,
                                                  FCL_EGL_DEFAULT_DISPLAY,
                                                  attributes);
                    }

                    if (display == NULL) {
                        FclEglInt errorCode = getError();
                        FclOutAppendFormat(&buffer,
                                           "egl=fail via=%s stage=display error=0x%04x default_display_null=%d",
                                           via,
                                           (unsigned int)(errorCode & 0xFFFF),
                                           (int)defaultDisplayNull);
                    } else {
                        FclEglInt major = 0;
                        FclEglInt minor = 0;
                        FclEglBoolean initialized = initialize(display, &major, &minor);
                        if (initialized == 0) {
                            FclEglInt errorCode = getError();
                            FclOutAppendFormat(&buffer,
                                               "egl=fail via=%s stage=initialize error=0x%04x default_display_null=%d",
                                               via,
                                               (unsigned int)(errorCode & 0xFFFF),
                                               (int)defaultDisplayNull);
                            // 初始化未成功：按 EGL 规范此时对 display 调 eglTerminate 无意义
                            //（返回 EGL_FALSE / EGL_NOT_INITIALIZED），本轮也不持有任何 surface/context，
                            // 直接由下方 dlclose 收尾即可（P3-1）。
                        } else {
                            char version[128];
                            char vendor[128];
                            char clientAPIs[128];
                            FclCopySingleLine(queryString(display, FCL_EGL_VERSION), version, sizeof(version), 120);
                            FclCopySingleLine(queryString(display, FCL_EGL_VENDOR), vendor, sizeof(vendor), 120);
                            FclCopySingleLine(queryString(display, FCL_EGL_CLIENT_APIS), clientAPIs, sizeof(clientAPIs), 120);
                            FclOutAppendFormat(&buffer,
                                               "egl=ok via=%s version=%s vendor=%s client_apis=%s",
                                               via,
                                               version,
                                               vendor,
                                               clientAPIs);
                            terminate(display);
                        }
                    }
                }
                dlclose(handle);
            }
        }
    }

    if (buffer.overflow != 0) {
        out[0] = '\0';
        return -1;
    }
    return (int)buffer.length;
}
