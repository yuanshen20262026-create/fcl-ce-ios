/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/egl_bridge.m。
 *
 * 第一方改造（见 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.2 A2 / §3.5）：
 *  - JNI_LWJGL_changeRenderer 在 runtimeJavaVMPtr==NULL 时改 setenv("FCLCE_LWJGL_LIBNAME")
 *    以支持无 JVM 的 R2.3 EGL 自检；
 *  - RENDERER 仅支持 libgl4es_114.dylib（R2.3）与 libOSMesa.8.dylib（R3 备选路径，仅记录不启用）；
 *  - clientAPI==GLFW_NO_API 返回 (__bridge void *)fclce_current_surface()，
 *    不再引用 SurfaceViewController.surface.layer；
 *  - pojavInitOpenGL 预载 @rpath/<renderer> 并调用 gl4es_GetProcAddress 校验。
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

#include <dlfcn.h>

#include "fclce_amethyst_env.h"
#include "fclce_bridge_tbl.h"
#include "fclce_egl_library.h"
#include "fclce_native_config.h"
#include "fclce_surface_registry.h"
#include "glfw_keycodes.h"

int clientAPI = GLFW_OPENGL_API;

void JNI_LWJGL_changeRenderer(const char *value_c) {
    if (!value_c || !*value_c) {
        return;
    }
    if (runtimeJavaVMPtr == NULL) {
        setenv("FCLCE_LWJGL_LIBNAME", value_c, 1);
        return;
    }
    JNIEnv *env = NULL;
    if ((*runtimeJavaVMPtr)->GetEnv(runtimeJavaVMPtr, (void **)&env, JNI_VERSION_1_4) != JNI_OK || !env) {
        setenv("FCLCE_LWJGL_LIBNAME", value_c, 1);
        return;
    }
    jstring key = (*env)->NewStringUTF(env, "org.lwjgl.opengl.libname");
    jstring value = (*env)->NewStringUTF(env, value_c);
    jclass clazz = (*env)->FindClass(env, "java/lang/System");
    if (!clazz) {
        (*env)->ExceptionClear(env);
        setenv("FCLCE_LWJGL_LIBNAME", value_c, 1);
        return;
    }
    jmethodID method = (*env)->GetStaticMethodID(env, clazz, "setProperty",
                                                 "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;");
    if (method && key && value) {
        (*env)->CallStaticObjectMethod(env, clazz, method, key, value);
    } else {
        (*env)->ExceptionClear(env);
        setenv("FCLCE_LWJGL_LIBNAME", value_c, 1);
    }
}

void pojavTerminate(void) {
    CallbackBridge_nativeSetInputReady(false);
    if (br_terminate) {
        br_terminate();
    }
}

void *pojavGetCurrentContext(void) {
    basic_render_window_t *bundle = br_get_current();
    return bundle ? (void *)bundle->gl.context : NULL;
}

int pojavInit(bool useStackQueue) {
    clientAPI = GLFW_OPENGL_API;
    isInputReady = true;
    isUseStackQueueCall = useStackQueue;
    return JNI_TRUE;
}

int pojavInitOpenGL(void) {
    const char *renderer = getenv("RENDERER");
    if (!renderer || !*renderer || strcmp(renderer, "auto") == 0 ||
        strcmp(renderer, RENDERER_NAME_GL4ES) == 0) {
        renderer = RENDERER_NAME_GL4ES;
        setenv("RENDERER", renderer, 1);
        set_gl_bridge_tbl();
    } else if (strncmp(renderer, "libOSMesa", 9) == 0) {
        /* R2.3 不编入 osm_bridge.m；如实记录而不静默退回 GL4ES。 */
        fclce_set_last_error("RENDERER=%s 需要 R3 OSMesa 桥，R2.3 未启用", renderer);
        return 1;
    } else {
        fclce_set_last_error("R2.3 不支持 RENDERER=%s（仅 %s）", renderer, RENDERER_NAME_GL4ES);
        return 1;
    }

    JNI_LWJGL_changeRenderer(renderer);
    char rendererPath[256];
    snprintf(rendererPath, sizeof(rendererPath), "@rpath/%s", renderer);
    void *handle = dlopen(rendererPath, RTLD_NOW | RTLD_GLOBAL);
    if (!handle) {
        fclce_set_last_error("dlopen(%s) 失败：%s", rendererPath, dlerror() ? dlerror() : "未知");
        return 1;
    }
    /* 校验 GL4ES 函数地址解析入口存在（不得伪造成功）。 */
    void *gl4esProc = dlsym(handle, "gl4es_GetProcAddress");
    if (!gl4esProc) {
        gl4esProc = dlsym(RTLD_DEFAULT, "gl4es_GetProcAddress");
    }
    if (!gl4esProc) {
        fclce_set_last_error("libgl4es_114.dylib 缺少 gl4es_GetProcAddress");
        return 1;
    }
    return br_init && br_init() ? 0 : 1;
}

void pojavSetWindowHint(int hint, int value) {
    if (hint == GLFW_CLIENT_API) {
        clientAPI = value;
    } else if (hint == GLFW_CONTEXT_VERSION_MAJOR) {
        const char *renderer = getenv("RENDERER");
        if (!renderer || strcmp(renderer, "auto") == 0) {
            /* R2.3 固定 GL4ES + EGL_OPENGL_ES_API（不切换 mobileglues）。 */
            renderer = RENDERER_NAME_GL4ES;
            setenv("RENDERER", renderer, 1);
            JNI_LWJGL_changeRenderer(renderer);
        }
    }
}

void pojavSwapBuffers(void) {
    if (br_swap_buffers) {
        br_swap_buffers();
    }
}

void pojavMakeCurrent(basic_render_window_t *window) {
    if (br_make_current) {
        br_make_current(window);
    }
}

void *pojavCreateContext(basic_render_window_t *contextSrc) {
    if (clientAPI == GLFW_NO_API) {
        return fclce_current_surface();
    }
    static bool inited = false;
    if (!inited) {
        /* 仅在真正成功时置位：CAMetalLayer 未注册或 dlopen/br_init 失败时允许后续重试。 */
        if (pojavInitOpenGL() != 0) {
            return NULL;
        }
        inited = true;
    }
    if (!br_init_context) {
        fclce_set_last_error("gl_bridge_tbl 未初始化：pojavInitOpenGL 尚未成功");
        return NULL;
    }
    return (void *)br_init_context(contextSrc);
}

void pojavSwapInterval(int interval) {
    if (br_swap_interval) {
        br_swap_interval(interval);
    }
}
