/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/ctxbridges/gl_bridge.m。
 *
 * 第一方改造（见 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.2 A3 / §3.5 / §3.8）：
 *  1) dlsym_EGL() 目标由 @rpath/libtinygl4angle.dylib 改为
 *     @rpath/libEGL.framework/libEGL（RTLD_GLOBAL），并预载
 *     @rpath/libGLESv2.framework/libGLESv2 与 @rpath/libgl4es_114.dylib；
 *  2) EGL_RENDERABLE_TYPE 固定 EGL_OPENGL_ES3_BIT、eglBindAPI(EGL_OPENGL_ES_API)
 *     （R2.3 锁定 GL4ES / GLES3 路径，angleDesktopGL=NO）；
 *  3) eglCreateWindowSurface 的 EGLNativeWindowType 改用
 *     (__bridge EGLNativeWindowType)fclce_current_surface()，空则直接返回 NULL 并写 gLastError；
 *  4) 新增 fclce_amethyst_egl_selftest() / fclce_egl_selftest() 真实自检导出。
 *
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdatomic.h>
#import <stdarg.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <pthread.h>

#include <dlfcn.h>

#if defined(__APPLE__)
#import <QuartzCore/QuartzCore.h>
#endif

#include "EGL/egl.h"
#include "EGL/eglext.h"
#include "fclce_amethyst_env.h"
#include "fclce_bridge_tbl.h"
#include "fclce_egl_library.h"
#include "fclce_native_config.h"
#include "fclce_surface_registry.h"

/* GL 常量与函数指针（不引入 80 KB 上游 gl.h，直接按 GLES2 规范声明）。 */
#define FCLCE_GL_VENDOR 0x1F00
#define FCLCE_GL_RENDERER 0x1F01
#define FCLCE_GL_VERSION 0x1F02
#define FCLCE_GL_COLOR_BUFFER_BIT 0x00004000
typedef const unsigned char *(*fclce_glGetString_t)(unsigned int name);
typedef void (*fclce_glClearColor_t)(float r, float g, float b, float a);
typedef void (*fclce_glClear_t)(unsigned int mask);

fclce_egl_library fclceEgl;
EGLDisplay fclceEglDisplay = EGL_NO_DISPLAY;
char fclceLastError[256] = "";

fclce_br_init_t br_init = NULL;
fclce_br_init_context_t br_init_context = NULL;
fclce_br_make_current_t br_make_current = NULL;
fclce_br_swap_buffers_t br_swap_buffers = NULL;
fclce_br_swap_interval_t br_swap_interval = NULL;
fclce_br_terminate_t br_terminate = NULL;
__thread basic_render_window_t *fclce_current_bundle = NULL;

void fclce_set_last_error(const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    vsnprintf(fclceLastError, sizeof(fclceLastError), fmt, args);
    va_end(args);
    fclceLastError[sizeof(fclceLastError) - 1] = '\0';
    fclce_log_msg("EGLBridge: %s", fclceLastError);
}

/* 保护 fclceEgl 函数表的并发写入（dlsym_EGL 可能在自检与游戏线程同时触发）。 */
static pthread_mutex_t fclceEglTableLock = PTHREAD_MUTEX_INITIALIZER;

void dlsym_EGL(void) {
    pthread_mutex_lock(&fclceEglTableLock);
    memset(&fclceEgl, 0, sizeof(fclceEgl));
    /* 预载本项目随包 MetalANGLE + GL4ES（RTLD_GLOBAL，供 gl4es_GetProcAddress 解析）。 */
    void *eglHandle = dlopen(FCLCE_EGL_LIB_PATH, RTLD_NOW | RTLD_GLOBAL);
    if (!eglHandle) {
        fclce_set_last_error("dlopen(%s) 失败：%s", FCLCE_EGL_LIB_PATH, dlerror() ? dlerror() : "未知");
        pthread_mutex_unlock(&fclceEglTableLock);
        return;
    }
    void *glesHandle = dlopen(FCLCE_GLESV2_LIB_PATH, RTLD_NOW | RTLD_GLOBAL);
    if (!glesHandle) {
        fclce_set_last_error("dlopen(%s) 失败：%s", FCLCE_GLESV2_LIB_PATH, dlerror() ? dlerror() : "未知");
    }
    char rendererPath[256];
    snprintf(rendererPath, sizeof(rendererPath), "@rpath/%s", FCLCE_DEFAULT_RENDERER);
    void *gl4esHandle = dlopen(rendererPath, RTLD_NOW | RTLD_GLOBAL);
    if (!gl4esHandle) {
        fclce_set_last_error("dlopen(%s) 失败：%s", rendererPath, dlerror() ? dlerror() : "未知");
    }

#define FCLCE_LOAD_EGL(field, name) \
    fclceEgl.field = (PFNEGL##name##PROC)dlsym(eglHandle, #name);
    FCLCE_LOAD_EGL(eglBindAPI, BINDAPI)
    FCLCE_LOAD_EGL(eglChooseConfig, CHOOSECONFIG)
    FCLCE_LOAD_EGL(eglCreateContext, CREATECONTEXT)
    FCLCE_LOAD_EGL(eglCreateWindowSurface, CREATEWINDOWSURFACE)
    FCLCE_LOAD_EGL(eglDestroyContext, DESTROYCONTEXT)
    FCLCE_LOAD_EGL(eglDestroySurface, DESTROYSURFACE)
    FCLCE_LOAD_EGL(eglGetConfigAttrib, GETCONFIGATTRIB)
    FCLCE_LOAD_EGL(eglGetConfigs, GETCONFIGS)
    FCLCE_LOAD_EGL(eglGetCurrentContext, GETCURRENTCONTEXT)
    FCLCE_LOAD_EGL(eglGetCurrentSurface, GETCURRENTSURFACE)
    FCLCE_LOAD_EGL(eglGetDisplay, GETDISPLAY)
    FCLCE_LOAD_EGL(eglGetError, GETERROR)
    FCLCE_LOAD_EGL(eglGetPlatformDisplay, GETPLATFORMDISPLAY)
    FCLCE_LOAD_EGL(eglGetProcAddress, GETPROCADDRESS)
    FCLCE_LOAD_EGL(eglInitialize, INITIALIZE)
    FCLCE_LOAD_EGL(eglMakeCurrent, MAKECURRENT)
    FCLCE_LOAD_EGL(eglQueryString, QUERYSTRING)
    FCLCE_LOAD_EGL(eglReleaseThread, RELEASETHREAD)
    FCLCE_LOAD_EGL(eglSwapBuffers, SWAPBUFFERS)
    FCLCE_LOAD_EGL(eglSwapInterval, SWAPINTERVAL)
    FCLCE_LOAD_EGL(eglTerminate, TERMINATE)
#undef FCLCE_LOAD_EGL

    if (!fclceEgl.eglGetDisplay || !fclceEgl.eglInitialize || !fclceEgl.eglChooseConfig ||
        !fclceEgl.eglCreateWindowSurface || !fclceEgl.eglCreateContext || !fclceEgl.eglMakeCurrent ||
        !fclceEgl.eglDestroySurface || !fclceEgl.eglDestroyContext || !fclceEgl.eglTerminate ||
        !fclceEgl.eglGetError || !fclceEgl.eglBindAPI || !fclceEgl.eglGetConfigAttrib) {
        fclce_set_last_error("EGL 关键符号缺失（libEGL.framework/libEGL 不完整）");
    }
    pthread_mutex_unlock(&fclceEglTableLock);
}

/* 把注册器保存的不透明 CAMetalLayer 指针转成 EGLNativeWindowType。
 * iOS 上 EGLNativeWindowType 为 void*，等价于 (__bridge EGLNativeWindowType)CAMetalLayer*；
 * 两段 __bridge 保证 ARC 语义正确（非 Apple 平台仅用于 Linux 语法检查）。 */
static EGLNativeWindowType fclce_native_window(FCLCESurfaceRef surfaceRef) {
#if defined(__APPLE__)
    return (__bridge EGLNativeWindowType)(__bridge CAMetalLayer *)surfaceRef;
#else
    return (EGLNativeWindowType)(uintptr_t)surfaceRef;
#endif
}

static bool gl_init(void) {
    dlsym_EGL();
    if (!fclceEgl.eglGetDisplay || !fclceEgl.eglInitialize) {
        return false;
    }
    fclceEglDisplay = fclceEgl.eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (fclceEglDisplay == EGL_NO_DISPLAY) {
        fclce_set_last_error("eglGetDisplay(EGL_DEFAULT_DISPLAY) 返回 EGL_NO_DISPLAY");
        return false;
    }
    if (!fclceEgl.eglInitialize(fclceEglDisplay, NULL, NULL)) {
        fclce_set_last_error("eglInitialize 失败：0x%x", fclceEgl.eglGetError());
        fclceEglDisplay = EGL_NO_DISPLAY;
        return false;
    }
    return true;
}

static bool fclce_choose_config(EGLDisplay dpy, EGLConfig *outConfig) {
    /* R2.3 固定 EGL_OPENGL_ES3_BIT + RGBA8888 + DEPTH24（不启用 angleDesktopGL）。 */
    const EGLint attribs[] = {
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 24,
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT | EGL_PBUFFER_BIT,
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
        EGL_NONE
    };
    EGLint numConfigs = 0;
    EGLint vid = 0;
    if (!fclceEgl.eglChooseConfig(dpy, attribs, outConfig, 1, &numConfigs) || numConfigs <= 0 || !*outConfig) {
        fclce_set_last_error("eglChooseConfig 失败：0x%x", fclceEgl.eglGetError());
        return false;
    }
    if (!fclceEgl.eglGetConfigAttrib(dpy, *outConfig, EGL_NATIVE_VISUAL_ID, &vid)) {
        fclce_set_last_error("eglGetConfigAttrib(EGL_NATIVE_VISUAL_ID) 失败：0x%x", fclceEgl.eglGetError());
        return false;
    }
    if (!fclceEgl.eglBindAPI(EGL_OPENGL_ES_API)) {
        fclce_set_last_error("eglBindAPI(EGL_OPENGL_ES_API) 失败：0x%x", fclceEgl.eglGetError());
        return false;
    }
    return true;
}

static gl_render_window_t *gl_init_context(gl_render_window_t *share) {
    if (!fclceEgl.eglGetDisplay) {
        dlsym_EGL();
    }
    if (fclceEglDisplay == EGL_NO_DISPLAY && !gl_init()) {
        return NULL;
    }
    gl_render_window_t *bundle = (gl_render_window_t *)calloc(1, sizeof(gl_render_window_t));
    if (!bundle) {
        fclce_set_last_error("calloc(gl_render_window_t) 失败");
        return NULL;
    }
    if (!fclce_choose_config(fclceEglDisplay, &bundle->config)) {
        free(bundle);
        return NULL;
    }

    FCLCESurfaceRef surfaceRef = fclce_current_surface();
    if (!surfaceRef) {
        fclce_set_last_error("fclce_current_surface() 为空；请先注册 CAMetalLayer");
        free(bundle);
        return NULL;
    }
#if defined(__APPLE__)
    id layer = (__bridge id)surfaceRef;
    if (![layer isKindOfClass:[CAMetalLayer class]]) {
        fclce_set_last_error("注册的表面不是 CAMetalLayer");
        free(bundle);
        return NULL;
    }
#endif
    bundle->surface = fclceEgl.eglCreateWindowSurface(
        fclceEglDisplay, bundle->config, fclce_native_window(surfaceRef), NULL);
    if (bundle->surface == EGL_NO_SURFACE) {
        fclce_set_last_error("eglCreateWindowSurface 失败：0x%x", fclceEgl.eglGetError());
        free(bundle);
        return NULL;
    }

    const EGLint ctxAttribs[] = {
        EGL_CONTEXT_CLIENT_VERSION, 3,
        EGL_NONE
    };
    bundle->context = fclceEgl.eglCreateContext(
        fclceEglDisplay, bundle->config, share ? share->context : EGL_NO_CONTEXT, ctxAttribs);
    if (bundle->context == EGL_NO_CONTEXT) {
        fclce_set_last_error("eglCreateContext 失败：0x%x", fclceEgl.eglGetError());
        fclceEgl.eglDestroySurface(fclceEglDisplay, bundle->surface);
        free(bundle);
        return NULL;
    }
    return bundle;
}

static void gl_make_current(basic_render_window_t *bundle) {
    if (!fclceEgl.eglMakeCurrent) {
        return;
    }
    if (!bundle) {
        if (fclceEgl.eglMakeCurrent(fclceEglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT)) {
            fclce_current_bundle = NULL;
        }
        return;
    }
    gl_render_window_t *gl = &bundle->gl;
    if (fclceEgl.eglMakeCurrent(fclceEglDisplay, gl->surface, gl->surface, gl->context)) {
        fclce_current_bundle = bundle;
    } else {
        fclce_set_last_error("eglMakeCurrent 失败：0x%x", fclceEgl.eglGetError());
    }
}

static void gl_swap_buffers(void) {
    if (!fclce_current_bundle || !fclceEgl.eglSwapBuffers) {
        return;
    }
    if (!fclceEgl.eglSwapBuffers(fclceEglDisplay, fclce_current_bundle->gl.surface)) {
        fclce_set_last_error("eglSwapBuffers 失败：0x%x", fclceEgl.eglGetError());
    }
}

static void gl_swap_interval(int swapInterval) {
    if (fclceEgl.eglSwapInterval && fclceEglDisplay != EGL_NO_DISPLAY) {
        fclceEgl.eglSwapInterval(fclceEglDisplay, swapInterval);
    }
}

static void gl_terminate(void) {
    if (fclceEglDisplay == EGL_NO_DISPLAY || !fclceEgl.eglTerminate) {
        return;
    }
    if (fclceEgl.eglMakeCurrent) {
        fclceEgl.eglMakeCurrent(fclceEglDisplay, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    }
    if (fclce_current_bundle) {
        if (fclceEgl.eglDestroySurface && fclce_current_bundle->gl.surface != EGL_NO_SURFACE) {
            fclceEgl.eglDestroySurface(fclceEglDisplay, fclce_current_bundle->gl.surface);
        }
        if (fclceEgl.eglDestroyContext && fclce_current_bundle->gl.context != EGL_NO_CONTEXT) {
            fclceEgl.eglDestroyContext(fclceEglDisplay, fclce_current_bundle->gl.context);
        }
        free(fclce_current_bundle);
        fclce_current_bundle = NULL;
    }
    fclceEgl.eglTerminate(fclceEglDisplay);
    if (fclceEgl.eglReleaseThread) {
        fclceEgl.eglReleaseThread();
    }
    fclceEglDisplay = EGL_NO_DISPLAY;
}

void set_gl_bridge_tbl(void) {
    br_init = gl_init;
    br_init_context = (fclce_br_init_context_t)gl_init_context;
    br_make_current = gl_make_current;
    br_swap_buffers = gl_swap_buffers;
    br_swap_interval = gl_swap_interval;
    br_terminate = gl_terminate;
}

/* --- 真实 EGL/GL 上下文自检（不启动 JVM/游戏，不创建游戏窗口） --- */

static void fclce_sanitize_token(const char *src, char *dst, size_t dstSize) {
    if (!src || dstSize == 0) {
        if (dstSize > 0) { dst[0] = '\0'; }
        return;
    }
    size_t pos = 0;
    for (size_t i = 0; src[i] && pos + 1 < dstSize; i++) {
        unsigned char c = (unsigned char)src[i];
        bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                  (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-' || c == '(' || c == ')';
        dst[pos++] = ok ? (char)c : '_';
    }
    dst[pos] = '\0';
}

const char *fclce_egl_selftest(void) {
    /* 线程局部结果缓冲：调用者读取返回指针时不会因其他线程再次自检而被覆写。 */
    _Thread_local static char result[1024];
    static pthread_mutex_t selftestLock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&selftestLock);
    result[0] = '\0';

    const char *stage = "egl_symbols";
    EGLDisplay dpy = EGL_NO_DISPLAY;
    EGLConfig config = NULL;
    EGLSurface surface = EGL_NO_SURFACE;
    EGLContext context = EGL_NO_CONTEXT;
    bool ok = false;
    char errorDetail[160] = "";
    char eglVendorStr[128] = "unknown";
    char eglVersionStr[128] = "unknown";

#define FCLCE_SELFTEST_FAIL(MSG) do { \
    snprintf(errorDetail, sizeof(errorDetail), "%s", (MSG)); \
    goto cleanup; \
} while (0)

    dlsym_EGL();
    if (!fclceEgl.eglGetDisplay || !fclceEgl.eglInitialize || !fclceEgl.eglChooseConfig ||
        !fclceEgl.eglCreateWindowSurface || !fclceEgl.eglCreateContext || !fclceEgl.eglMakeCurrent ||
        !fclceEgl.eglGetError || !fclceEgl.eglBindAPI || !fclceEgl.eglGetConfigAttrib ||
        !fclceEgl.eglDestroySurface || !fclceEgl.eglDestroyContext || !fclceEgl.eglTerminate) {
        FCLCE_SELFTEST_FAIL("missing_egl_symbols");
    }

    /* GL4ES / GLESv2 预载失败时如实报 gl_library 阶段，而非误导为 glGetString 符号缺失。 */
    stage = "gl_library";
    if (!dlsym(RTLD_DEFAULT, "glGetString")) {
        FCLCE_SELFTEST_FAIL("gl4es_or_glesv2_not_loaded");
    }

    stage = "surface";
    FCLCESurfaceRef surfaceRef = fclce_current_surface();
    if (!surfaceRef) {
        FCLCE_SELFTEST_FAIL("no_registered_CAMetalLayer");
    }
#if defined(__APPLE__)
    if (![(__bridge id)surfaceRef isKindOfClass:[CAMetalLayer class]]) {
        FCLCE_SELFTEST_FAIL("registered_surface_not_CAMetalLayer");
    }
#endif

    stage = "eglGetDisplay";
    dpy = fclceEgl.eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (dpy == EGL_NO_DISPLAY) {
        FCLCE_SELFTEST_FAIL("EGL_NO_DISPLAY");
    }

    stage = "eglInitialize";
    if (!fclceEgl.eglInitialize(dpy, NULL, NULL)) {
        snprintf(errorDetail, sizeof(errorDetail), "0x%x", fclceEgl.eglGetError());
        goto cleanup;
    }
    /* 必须在 eglTerminate 之前读取 EGL_VENDOR / EGL_VERSION。 */
    if (fclceEgl.eglQueryString) {
        const char *qv = (const char *)fclceEgl.eglQueryString(dpy, EGL_VENDOR);
        const char *qr = (const char *)fclceEgl.eglQueryString(dpy, EGL_VERSION);
        fclce_sanitize_token(qv ? qv : "unknown", eglVendorStr, sizeof(eglVendorStr));
        fclce_sanitize_token(qr ? qr : "unknown", eglVersionStr, sizeof(eglVersionStr));
    }

    stage = "eglChooseConfig";
    if (!fclce_choose_config(dpy, &config)) {
        snprintf(errorDetail, sizeof(errorDetail), "0x%x", fclceEgl.eglGetError());
        goto cleanup;
    }

    stage = "eglCreateWindowSurface";
    surface = fclceEgl.eglCreateWindowSurface(dpy, config, fclce_native_window(surfaceRef), NULL);
    if (surface == EGL_NO_SURFACE) {
        snprintf(errorDetail, sizeof(errorDetail), "0x%x", fclceEgl.eglGetError());
        goto cleanup;
    }

    stage = "eglCreateContext";
    const EGLint ctxAttribs[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
    context = fclceEgl.eglCreateContext(dpy, config, EGL_NO_CONTEXT, ctxAttribs);
    if (context == EGL_NO_CONTEXT) {
        snprintf(errorDetail, sizeof(errorDetail), "0x%x", fclceEgl.eglGetError());
        goto cleanup;
    }

    stage = "eglMakeCurrent";
    if (!fclceEgl.eglMakeCurrent(dpy, surface, surface, context)) {
        snprintf(errorDetail, sizeof(errorDetail), "0x%x", fclceEgl.eglGetError());
        goto cleanup;
    }

    stage = "glGetString";
    fclce_glGetString_t glGetStringFn = (fclce_glGetString_t)dlsym(RTLD_DEFAULT, "glGetString");
    if (!glGetStringFn) {
        FCLCE_SELFTEST_FAIL("glGetString_symbol_missing");
    }
    const char *glVersion = (const char *)glGetStringFn(FCLCE_GL_VERSION);
    const char *glRenderer = (const char *)glGetStringFn(FCLCE_GL_RENDERER);
    const char *glVendor = (const char *)glGetStringFn(FCLCE_GL_VENDOR);
    if (!glVersion || !*glVersion || !glRenderer || !*glRenderer) {
        FCLCE_SELFTEST_FAIL("gl_version_or_renderer_null");
    }
    fclce_glClearColor_t glClearColorFn = (fclce_glClearColor_t)dlsym(RTLD_DEFAULT, "glClearColor");
    fclce_glClear_t glClearFn = (fclce_glClear_t)dlsym(RTLD_DEFAULT, "glClear");
    if (glClearColorFn && glClearFn) {
        glClearColorFn(0.12f, 0.35f, 0.68f, 1.0f);
        glClearFn(FCLCE_GL_COLOR_BUFFER_BIT);
        stage = "eglSwapBuffers";
        if (!fclceEgl.eglSwapBuffers(dpy, surface)) {
            snprintf(errorDetail, sizeof(errorDetail), "0x%x", fclceEgl.eglGetError());
            goto cleanup;
        }
    }
    ok = true;

cleanup:
#undef FCLCE_SELFTEST_FAIL
    if (dpy != EGL_NO_DISPLAY) {
        if (fclceEgl.eglMakeCurrent) {
            fclceEgl.eglMakeCurrent(dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        }
        if (surface != EGL_NO_SURFACE && fclceEgl.eglDestroySurface) {
            fclceEgl.eglDestroySurface(dpy, surface);
        }
        if (context != EGL_NO_CONTEXT && fclceEgl.eglDestroyContext) {
            fclceEgl.eglDestroyContext(dpy, context);
        }
        if (fclceEgl.eglTerminate) {
            fclceEgl.eglTerminate(dpy);
        }
        if (fclceEgl.eglReleaseThread) {
            fclceEgl.eglReleaseThread();
        }
    }
    if (ok) {
        char v[128], r[128], ven[128];
        fclce_sanitize_token(glVersion, v, sizeof(v));
        fclce_sanitize_token(glRenderer, r, sizeof(r));
        fclce_sanitize_token(glVendor ? glVendor : "unknown", ven, sizeof(ven));
        snprintf(result, sizeof(result),
                 "%s gl_version=%s gl_renderer=%s gl_vendor=%s egl_vendor=%s egl_version=%s surface=CAMetalLayer",
                 FCLCE_EGL_SELFTEST_OK, v, r, ven, eglVendorStr, eglVersionStr);
    } else {
        snprintf(result, sizeof(result), "%s stage=%s error=%s",
                 FCLCE_EGL_SELFTEST_FAIL, stage, errorDetail[0] ? errorDetail : "unknown");
    }
    pthread_mutex_unlock(&selftestLock);
    return result;
}
