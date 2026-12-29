/*
 * JNI_OnLoad 调度 + 第一方 RegisterNatives（v0.3.7 R2.3 / T02，GPL-3.0）。
 *
 * 移植自 Amethyst-iOS commit f98c413 的 JNI 契约（Natives/input_bridge_v3.m /
 * Natives/egl_bridge.m），第一方按 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.4 显式绑定
 * patched org.lwjgl.glfw.GLFW 的 pojav* / nglfw* / 10 个 nglfwSet*Callback 与
 * glfwGetProcAddress，绕开 macOS libglfw.dylib。
 * 对每个方法先做 GetStaticMethodID 探测，缺失时跳过（不伪造绑定成功）。
 * R3 契约对齐：pinned commit 的 JavaApp/src/lwjgl/org/lwjgl/glfw/GLFW.java 未声明 pojav*
 * native 方法（上游通过 apiGetFunctionAddress(RTLD_DEFAULT, "pojav*") 取 C 函数）；
 * Tools/native-bridge/scripts/build-java-bridge.sh 已在 staging 副本上对齐 patched
 * CallbackBridge.java（nativeClipboard (ILjava/lang/String;)Ljava/lang/String;、
 * nativeSetGrabbing (ZFF)V、nativeIsGrabbing ()Z）与 GLFW.java 的调用点，且
 * nglfwGetCursorPos 描述符与 (JLjava/nio/DoubleBuffer;Ljava/nio/DoubleBuffer;)V 一致。
 * R2.2 的 libfclcebridge.dylib 与本库各自导出 JNI_OnLoad，因 RTLD_LOCAL 独立加载无符号冲突，
 * 双桥并存仍待真机确认。未真机验证，本版仍不能进游戏。
 */
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

#include <dlfcn.h>

#include "fclce_amethyst_env.h"
#include "fclce_bridge_tbl.h"
#include "fclce_egl_library.h"

/* input_bridge_v3.m 的 JNIEXPORT 命名导出（RegisterNatives 绑定目标）。 */
extern void JNICALL Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow(JNIEnv *, jclass, jlong);
extern void JNICALL Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos(JNIEnv *, jclass, jlong, jobject, jobject);
extern void JNICALL Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA(JNIEnv *, jclass, jlong, jdoubleArray, jdoubleArray);
extern void JNICALL Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos(JNIEnv *, jclass, jlong, jdouble, jdouble);
#define FCLCE_DECLARE_CALLBACK(NAME) \
    extern jlong JNICALL Java_org_lwjgl_glfw_GLFW_nglfwSet##NAME##Callback(JNIEnv *, jclass, jlong, jlong);
FCLCE_DECLARE_CALLBACK(Char)
FCLCE_DECLARE_CALLBACK(CharMods)
FCLCE_DECLARE_CALLBACK(CursorEnter)
FCLCE_DECLARE_CALLBACK(CursorPos)
FCLCE_DECLARE_CALLBACK(FramebufferSize)
FCLCE_DECLARE_CALLBACK(Key)
FCLCE_DECLARE_CALLBACK(MouseButton)
FCLCE_DECLARE_CALLBACK(Scroll)
FCLCE_DECLARE_CALLBACK(WindowPos)
FCLCE_DECLARE_CALLBACK(WindowSize)
#undef FCLCE_DECLARE_CALLBACK

static jlong JNICALL fclce_glfw_get_proc_address_jni(JNIEnv *env, jclass clazz, jstring name);

/* egl_bridge.m / input_bridge_v3.m 提供的原生实现。 */
extern int pojavInit(bool useStackQueue);
extern int pojavInitOpenGL(void);
extern void pojavSetWindowHint(int hint, int value);
extern void *pojavCreateContext(basic_render_window_t *contextSrc);
extern void pojavMakeCurrent(basic_render_window_t *window);
extern void pojavSwapBuffers(void);
extern void pojavSwapInterval(int interval);
extern void pojavTerminate(void);
extern void *pojavGetCurrentContext(void);
extern void pojavPumpEvents(void *window);
extern void pojavRewindEvents(void);

static int fclce_register_one(JNIEnv *env, jclass clazz, const char *name, const char *sig, void *fn) {
    if (!env || !clazz || !name || !sig || !fn) {
        return 0;
    }
    jmethodID existing = (*env)->GetStaticMethodID(env, clazz, name, sig);
    if (!existing) {
        (*env)->ExceptionClear(env);
        return 0;
    }
    JNINativeMethod method = { (char *)name, (char *)sig, fn };
    if ((*env)->RegisterNatives(env, clazz, &method, 1) != JNI_OK) {
        (*env)->ExceptionClear(env);
        return 0;
    }
    return 1;
}

#define FCLCE_BIND(NAME, SIG, FN) count += fclce_register_one(env, clazz, NAME, SIG, (void *)(FN))

int fclce_register_glfw_natives(JNIEnv *env) {
    if (!env) {
        return 0;
    }
    jclass clazz = (*env)->FindClass(env, "org/lwjgl/glfw/GLFW");
    if (!clazz) {
        (*env)->ExceptionClear(env);
        fclce_log_msg("RegisterNatives: 未找到 patched org.lwjgl/glfw/GLFW");
        return 0;
    }
    int count = 0;
    FCLCE_BIND("pojavInit", "(Z)I", pojavInit);
    FCLCE_BIND("pojavInitOpenGL", "()I", pojavInitOpenGL);
    FCLCE_BIND("pojavSetWindowHint", "(II)V", pojavSetWindowHint);
    FCLCE_BIND("pojavCreateContext", "(J)J", pojavCreateContext);
    FCLCE_BIND("pojavMakeCurrent", "(J)V", pojavMakeCurrent);
    FCLCE_BIND("pojavSwapBuffers", "()V", pojavSwapBuffers);
    FCLCE_BIND("pojavSwapInterval", "(I)V", pojavSwapInterval);
    FCLCE_BIND("pojavTerminate", "()V", pojavTerminate);
    FCLCE_BIND("pojavGetCurrentContext", "()J", pojavGetCurrentContext);
    FCLCE_BIND("pojavPumpEvents", "(J)V", pojavPumpEvents);
    FCLCE_BIND("pojavRewindEvents", "()V", pojavRewindEvents);
    FCLCE_BIND("nglfwSetShowingWindow", "(J)V", Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow);
    FCLCE_BIND("nglfwGetCursorPos", "(JLjava/nio/DoubleBuffer;Ljava/nio/DoubleBuffer;)V", Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos);
    FCLCE_BIND("nglfwGetCursorPosA", "(J[D[D)V", Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA);
    FCLCE_BIND("glfwSetCursorPos", "(JDD)V", Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos);
    FCLCE_BIND("glfwGetProcAddress", "(Ljava/lang/CharSequence;)J", fclce_glfw_get_proc_address_jni);

#define FCLCE_BIND_CALLBACK(NAME) \
    FCLCE_BIND("nglfwSet" #NAME "Callback", "(JJ)J", Java_org_lwjgl_glfw_GLFW_nglfwSet##NAME##Callback)
    FCLCE_BIND_CALLBACK(Char);
    FCLCE_BIND_CALLBACK(CharMods);
    FCLCE_BIND_CALLBACK(CursorEnter);
    FCLCE_BIND_CALLBACK(CursorPos);
    FCLCE_BIND_CALLBACK(FramebufferSize);
    FCLCE_BIND_CALLBACK(Key);
    FCLCE_BIND_CALLBACK(MouseButton);
    FCLCE_BIND_CALLBACK(Scroll);
    FCLCE_BIND_CALLBACK(WindowPos);
    FCLCE_BIND_CALLBACK(WindowSize);
#undef FCLCE_BIND_CALLBACK
#undef FCLCE_BIND

    fclce_log_msg("RegisterNatives: patched org.lwjgl/glfw/GLFW 绑定 %d 个 native 方法", count);
    return count;
}

/* glfwGetProcAddress 解析链：gl4es_GetProcAddress -> eglGetProcAddress -> dlsym(RTLD_DEFAULT)。 */
void *fclce_glfw_get_proc_address(const char *name) {
    if (!name || !*name) {
        return NULL;
    }
    typedef void *(*gl4es_proc_t)(const char *);
    gl4es_proc_t gl4esProc = (gl4es_proc_t)dlsym(RTLD_DEFAULT, "gl4es_GetProcAddress");
    void *address = gl4esProc ? gl4esProc(name) : NULL;
    if (!address && fclceEgl.eglGetProcAddress) {
        address = (void *)fclceEgl.eglGetProcAddress(name);
    }
    if (!address) {
        address = dlsym(RTLD_DEFAULT, name);
    }
    return address;
}

/* 供 RegisterNatives 绑定的 (Ljava/lang/CharSequence;)J 实现。 */
static jlong JNICALL fclce_glfw_get_proc_address_jni(JNIEnv *env, jclass clazz, jstring name) {
    (void)clazz;
    if (!env || !name) {
        return 0;
    }
    const char *symbol = (*env)->GetStringUTFChars(env, name, NULL);
    if (!symbol) {
        return 0;
    }
    void *address = fclce_glfw_get_proc_address(symbol);
    (*env)->ReleaseStringUTFChars(env, name, symbol);
    return (jlong)(uintptr_t)address;
}

JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void)reserved;
    if (!vm) {
        return JNI_VERSION_1_4;
    }
    JNIEnv *env = NULL;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_4) != JNI_OK || !env) {
        return JNI_VERSION_1_4;
    }
    fclce_input_bridge_on_load(vm, env);
    fclce_register_glfw_natives(env);
    return JNI_VERSION_1_4;
}

JNIEXPORT void JNICALL JNI_OnUnload(JavaVM *vm, void *reserved) {
    (void)vm;
    (void)reserved;
    runtimeJNIEnvPtr = NULL;
}
