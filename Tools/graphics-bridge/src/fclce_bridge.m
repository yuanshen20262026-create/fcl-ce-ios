/*
 * fclce_bridge.m —— FCL-CE 第一方 JNI 桥（v0.3.6 R2.2，原创）。
 *
 * 职责（明确且有限）：
 *   1) 实现 C API：fclce_bridge_api_version / fclce_bridge_input_ready /
 *      fclce_bridge_input_push / fclce_bridge_input_snapshot；
 *   2) 实现 JNI 导出函数（Java 侧 fclce.bridge.NativeBridge 的 5 个 native 方法）；
 *   3) 通过 JavaVM 把输入事件回环到 Java 侧 fclce.bridge.InputSink（**仅 JVM 存活期间**）。
 *
 * 生命周期（重要）：本项目单进程只跑一次 `JLI_Launch`，标准 OpenJDK launcher 在 Java `main`
 * 返回后立即 `DestroyJavaVM`。因此本轮 Swift 侧的 `fclce_bridge_input_push` / `input_snapshot`
 * **不可达**（C API 与编码枚举保留为 R2.3 常驻 JVM 的契约）。Java 探针 `main` 返回前会调用
 * `NativeBridge.nativeShutdown()` 清掉 `gFclceVm` 与 `InputSink` 全局引用，确保 JLI 返回后
 * `fclce_bridge_input_ready() == 0`、`fclce_bridge_input_push()` 返回 -1，绝不对已销毁的
 * JavaVM 调 `GetEnv` / `AttachCurrentThread`。
 *
 * 诚实边界：这里只做「库加载/符号解析、MetalANGLE EGL 初始化探测、JVM 内 native→Java 输入回环自检」，
 * 不创建任何游戏表面或 GL 上下文、不绑定 UIView/CAMetalLayer、不注入游戏；未真机验证，本版仍不能进游戏。
 *
 * 构建：xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -dynamiclib -Os -fobjc-arc \
 *         -install_name @rpath/libfclcebridge.dylib -ITools/graphics-bridge/include \
 *         Tools/graphics-bridge/src/fclce_bridge.m Tools/graphics-bridge/src/fclce_graphics.m \
 *         -framework Foundation -o runtime-build/runtime/bridge/libfclcebridge.dylib
 */

#include "fclce_bridge.h"

#include "jni.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

/* ------------------------------------------------------------------------- */
/* 进程级状态（一个 JVM 进程内只有一份）                                       */
/* ------------------------------------------------------------------------- */

/// 由 `JNI_OnLoad` 保存的 JavaVM 指针；为空表示本桥尚未被任何 JVM 加载。
static JavaVM *gFclceVm = NULL;
/// `fclce.bridge.InputSink` 的全局引用（避免类被卸载）。
static jclass gFclceSinkClass = NULL;
/// `InputSink.onEvent(int, int, float, float)` 静态方法 ID。
static jmethodID gFclceOnEventMethod = NULL;
/// `InputSink.snapshot()` 静态方法 ID。
static jmethodID gFclceSnapshotMethod = NULL;
/// `InputSink.reset()` 静态方法 ID。
static jmethodID gFclceResetMethod = NULL;
/// 保护上述 5 个全局量的互斥锁（静态初始化，无需显式销毁）。
static pthread_mutex_t gFclceStateLock = PTHREAD_MUTEX_INITIALIZER;

/// 清空缓存并删除全局引用（要求调用方已持有锁；env 可空）。
static void fclce_reset_sink_locked(JNIEnv *env) {
    jclass sink = gFclceSinkClass;
    gFclceSinkClass = NULL;
    gFclceOnEventMethod = NULL;
    gFclceSnapshotMethod = NULL;
    gFclceResetMethod = NULL;
    if (env != NULL && sink != NULL) {
        (*env)->DeleteGlobalRef(env, sink);
    }
}

/// 缓存 `InputSink` 全局引用与 3 个方法 ID。成功返回 0；-3 表示类/方法缺失（已清异常）。
static int fclce_ensure_sink(JNIEnv *env) {
    if (env == NULL) {
        return -3;
    }
    pthread_mutex_lock(&gFclceStateLock);
    if (gFclceSinkClass != NULL && gFclceOnEventMethod != NULL
        && gFclceSnapshotMethod != NULL && gFclceResetMethod != NULL) {
        pthread_mutex_unlock(&gFclceStateLock);
        return 0;
    }
    if (gFclceSinkClass == NULL) {
        jclass local = (*env)->FindClass(env, "fclce/bridge/InputSink");
        if (local == NULL) {
            (*env)->ExceptionClear(env);
            pthread_mutex_unlock(&gFclceStateLock);
            return -3;
        }
        gFclceSinkClass = (jclass)(*env)->NewGlobalRef(env, local);
        (*env)->DeleteLocalRef(env, local);
        if (gFclceSinkClass == NULL) {
            (*env)->ExceptionClear(env);
            pthread_mutex_unlock(&gFclceStateLock);
            return -3;
        }
    }
    if (gFclceOnEventMethod == NULL) {
        gFclceOnEventMethod = (*env)->GetStaticMethodID(env, gFclceSinkClass, "onEvent", "(IIFF)V");
        if (gFclceOnEventMethod == NULL) {
            (*env)->ExceptionClear(env);
            fclce_reset_sink_locked(env);
            pthread_mutex_unlock(&gFclceStateLock);
            return -3;
        }
    }
    if (gFclceSnapshotMethod == NULL) {
        gFclceSnapshotMethod = (*env)->GetStaticMethodID(env, gFclceSinkClass, "snapshot", "()Ljava/lang/String;");
        if (gFclceSnapshotMethod == NULL) {
            (*env)->ExceptionClear(env);
            fclce_reset_sink_locked(env);
            pthread_mutex_unlock(&gFclceStateLock);
            return -3;
        }
    }
    if (gFclceResetMethod == NULL) {
        gFclceResetMethod = (*env)->GetStaticMethodID(env, gFclceSinkClass, "reset", "()V");
        if (gFclceResetMethod == NULL) {
            (*env)->ExceptionClear(env);
            fclce_reset_sink_locked(env);
            pthread_mutex_unlock(&gFclceStateLock);
            return -3;
        }
    }
    pthread_mutex_unlock(&gFclceStateLock);
    return 0;
}

/// 取当前 JavaVM（加锁读）；未加载返回 NULL。
static JavaVM *fclce_current_vm(void) {
    pthread_mutex_lock(&gFclceStateLock);
    JavaVM *vm = gFclceVm;
    pthread_mutex_unlock(&gFclceStateLock);
    return vm;
}

/// 取缓存的 InputSink 全局引用与 3 个方法 ID（加锁读）。任一缺失返回 0。
static int fclce_cached_sink(jclass *outClass, jmethodID *outOnEvent, jmethodID *outSnapshot, jmethodID *outReset) {
    pthread_mutex_lock(&gFclceStateLock);
    jclass sink = gFclceSinkClass;
    jmethodID onEvent = gFclceOnEventMethod;
    jmethodID snapshot = gFclceSnapshotMethod;
    jmethodID reset = gFclceResetMethod;
    pthread_mutex_unlock(&gFclceStateLock);
    if (sink == NULL || onEvent == NULL || snapshot == NULL || reset == NULL) {
        return 0;
    }
    if (outClass != NULL) { *outClass = sink; }
    if (outOnEvent != NULL) { *outOnEvent = onEvent; }
    if (outSnapshot != NULL) { *outSnapshot = snapshot; }
    if (outReset != NULL) { *outReset = reset; }
    return 1;
}

/// 取得当前线程的 JNIEnv：已附着则直接返回，未附着则附着（`outAttached` 记录本次是否新附着）。
/// 成功返回 0；无 JavaVM 或附着失败返回 -1。
static int fclce_acquire_env(JNIEnv **outEnv, int *outAttached, JavaVM **outVm) {
    if (outEnv == NULL) {
        return -1;
    }
    *outEnv = NULL;
    if (outAttached != NULL) { *outAttached = 0; }
    JavaVM *vm = fclce_current_vm();
    if (vm == NULL) {
        return -1;
    }
    if (outVm != NULL) { *outVm = vm; }
    JNIEnv *env = NULL;
    if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_8) == JNI_OK && env != NULL) {
        *outEnv = env;
        return 0;
    }
    JNIEnv *attachedEnv = NULL;
    if ((*vm)->AttachCurrentThread(vm, (void **)&attachedEnv, NULL) != JNI_OK || attachedEnv == NULL) {
        return -1;
    }
    *outEnv = attachedEnv;
    if (outAttached != NULL) { *outAttached = 1; }
    return 0;
}

/// 释放本次新附着的线程（`attached == 0` 时不动作）。
static void fclce_release_env(JavaVM *vm, int attached) {
    if (attached != 0 && vm != NULL) {
        (*vm)->DetachCurrentThread(vm);
    }
}

/* ------------------------------------------------------------------------- */
/* JNI 生命周期                                                               */
/* ------------------------------------------------------------------------- */

/// JVM 通过 `System.load` 加载本 dylib 时调用：保存 JavaVM。
JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *reserved) {
    (void)reserved;
    pthread_mutex_lock(&gFclceStateLock);
    gFclceVm = vm;
    pthread_mutex_unlock(&gFclceStateLock);
    return JNI_VERSION_1_8;
}

/// 卸载时清理全局引用并置空（JVM 关闭阶段通常已无法取 env，此时只置空指针）。
JNIEXPORT void JNICALL JNI_OnUnload(JavaVM *vm, void *reserved) {
    (void)reserved;
    JNIEnv *env = NULL;
    if (vm != NULL) {
        if ((*vm)->GetEnv(vm, (void **)&env, JNI_VERSION_1_8) != JNI_OK) {
            env = NULL;
        }
    }
    pthread_mutex_lock(&gFclceStateLock);
    fclce_reset_sink_locked(env);
    gFclceVm = NULL;
    pthread_mutex_unlock(&gFclceStateLock);
}

/* ------------------------------------------------------------------------- */
/* C API（供 Swift 侧 dlsym 使用）                                            */
/* ------------------------------------------------------------------------- */

int fclce_bridge_api_version(void) {
    return FCLCE_BRIDGE_API_VERSION;
}

/// 仅在 JavaVM 存活期间有效：`gFclceVm` 与缓存的 `InputSink` 全局引用/方法 ID 都非空才返回 1。
/// Java 探针在 `main` 返回前调用 `NativeBridge.nativeShutdown()`（见下方 JNI 导出），
/// 因此 `JLI_Launch` 返回后本函数恒为 0（不会对已销毁 JavaVM 作答）。
int fclce_bridge_input_ready(void) {
    pthread_mutex_lock(&gFclceStateLock);
    int ready = (gFclceVm != NULL && gFclceSinkClass != NULL
                 && gFclceOnEventMethod != NULL && gFclceSnapshotMethod != NULL) ? 1 : 0;
    pthread_mutex_unlock(&gFclceStateLock);
    return ready;
}

/// 把事件推给 Java 侧 `InputSink.onEvent`。**仅在 JVM 存活期间有效**：本轮 JLI 自检中
/// JVM 在 `JLI_Launch` 返回前已 `DestroyJavaVM`，Swift 侧不可达（C API 保留供 R2.3 常驻 JVM）。
/// 返回 0=成功；-1=无 JavaVM（含 `nativeShutdown` 之后）或环境不可用；-2=JNI 异常；-3=类/方法缺失。
int fclce_bridge_input_push(int kind, int code, float x, float y) {
    JNIEnv *env = NULL;
    int attached = 0;
    JavaVM *vm = NULL;
    if (fclce_acquire_env(&env, &attached, &vm) != 0) {
        return -1;
    }
    int status = 0;
    if (fclce_ensure_sink(env) != 0) {
        status = -3;
    } else {
        jclass sink = NULL;
        jmethodID onEvent = NULL;
        if (fclce_cached_sink(&sink, &onEvent, NULL, NULL) != 0) {
            (*env)->CallStaticVoidMethod(env, sink, onEvent,
                                         (jint)kind, (jint)code, (jfloat)x, (jfloat)y);
            if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
                status = -2;
            }
        } else {
            status = -3;
        }
    }
    fclce_release_env(vm, attached);
    return status;
}

/// 读取 Java 侧 `InputSink.snapshot()` 写入 `out`（最多 cap-1 字节 + NUL）。
/// **仅在 JVM 存活期间有效**（JLI 自检返回前 JVM 已销毁，Swift 侧本轮不可达；C API 保留供 R2.3 常驻 JVM）。
/// 返回写入字节数（0 表示合法空串）；-1=无 JavaVM（含 `nativeShutdown` 之后）或入参非法；-2=JNI 异常；
/// -3=`fclce.bridge.InputSink` 类或 `snapshot` 方法缺失（与 `fclce_bridge_input_push` 口径统一）。
int fclce_bridge_input_snapshot(char *out, size_t cap) {
    if (out == NULL || cap == 0) {
        return -1;
    }
    out[0] = '\0';
    JNIEnv *env = NULL;
    int attached = 0;
    JavaVM *vm = NULL;
    if (fclce_acquire_env(&env, &attached, &vm) != 0) {
        return -1;
    }
    int status = -1;
    if (fclce_ensure_sink(env) != 0) {
        status = -3;
    } else {
        jclass sink = NULL;
        jmethodID snapshot = NULL;
        if (fclce_cached_sink(&sink, NULL, &snapshot, NULL) == 0) {
            status = -3;
        } else {
            jstring result = (jstring)(*env)->CallStaticObjectMethod(env, sink, snapshot);
            if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
                status = -2;
            } else if (result == NULL) {
                status = -1;
            } else {
                const char *characters = (*env)->GetStringUTFChars(env, result, NULL);
                if (characters == NULL) {
                    (*env)->ExceptionClear(env);
                    status = -2;
                } else {
                    size_t length = strlen(characters);
                    size_t maximum = cap - 1;
                    if (length > maximum) {
                        length = maximum;
                    }
                    memcpy(out, characters, length);
                    out[length] = '\0';
                    (*env)->ReleaseStringUTFChars(env, result, characters);
                    status = (int)length;
                }
                (*env)->DeleteLocalRef(env, result);
            }
        }
    }
    fclce_release_env(vm, attached);
    if (status < 0) {
        out[0] = '\0';
    }
    return status;
}

/* ------------------------------------------------------------------------- */
/* JNI 导出函数（Java 侧 fclce.bridge.NativeBridge）                           */
/* ------------------------------------------------------------------------- */

/// `NativeBridge.nativeApiVersion()` → 返回桥 API 版本（当前 1）。
JNIEXPORT jint JNICALL Java_fclce_bridge_NativeBridge_nativeApiVersion(JNIEnv *env, jclass cls) {
    (void)env;
    (void)cls;
    return (jint)FCLCE_BRIDGE_API_VERSION;
}

/// `NativeBridge.nativeGraphicsProbe(String runtimeRoot)` → 7 库 dlopen/符号探测的单行结果。
JNIEXPORT jstring JNICALL Java_fclce_bridge_NativeBridge_nativeGraphicsProbe(
    JNIEnv *env, jclass cls, jstring runtimeRoot
) {
    (void)cls;
    if (env == NULL) {
        return NULL;
    }
    const char *fallback = "probe=fail internal_error";
    if (runtimeRoot == NULL) {
        return (*env)->NewStringUTF(env, fallback);
    }
    const char *rootCharacters = (*env)->GetStringUTFChars(env, runtimeRoot, NULL);
    if (rootCharacters == NULL) {
        (*env)->ExceptionClear(env);
        return (*env)->NewStringUTF(env, fallback);
    }
    char buffer[4096];
    int written = -1;
    @autoreleasepool {
        written = fclce_graphics_probe(rootCharacters, buffer, sizeof(buffer));
    }
    (*env)->ReleaseStringUTFChars(env, runtimeRoot, rootCharacters);
    if (written < 0) {
        return (*env)->NewStringUTF(env, fallback);
    }
    return (*env)->NewStringUTF(env, buffer);
}

/// `NativeBridge.nativeEglProbe(String runtimeRoot)` → MetalANGLE EGL 初始化探测的单行结果。
JNIEXPORT jstring JNICALL Java_fclce_bridge_NativeBridge_nativeEglProbe(
    JNIEnv *env, jclass cls, jstring runtimeRoot
) {
    (void)cls;
    if (env == NULL) {
        return NULL;
    }
    const char *fallback = "egl=fail internal_error";
    if (runtimeRoot == NULL) {
        return (*env)->NewStringUTF(env, fallback);
    }
    const char *rootCharacters = (*env)->GetStringUTFChars(env, runtimeRoot, NULL);
    if (rootCharacters == NULL) {
        (*env)->ExceptionClear(env);
        return (*env)->NewStringUTF(env, fallback);
    }
    char buffer[2048];
    int written = -1;
    @autoreleasepool {
        written = fclce_graphics_egl_probe(rootCharacters, buffer, sizeof(buffer));
    }
    (*env)->ReleaseStringUTFChars(env, runtimeRoot, rootCharacters);
    if (written < 0) {
        return (*env)->NewStringUTF(env, fallback);
    }
    return (*env)->NewStringUTF(env, buffer);
}

/// `NativeBridge.nativeInputSelfTest()` → reset → 直接推 4 个事件 → snapshot 的单行结果。
/// 失败时返回 `inputSelfTest=fail code=<n>`：-2=JNI 异常、-3=类/方法缺失、-4=snapshot 返回空。
JNIEXPORT jstring JNICALL Java_fclce_bridge_NativeBridge_nativeInputSelfTest(JNIEnv *env, jclass cls) {
    (void)cls;
    if (env == NULL) {
        return NULL;
    }
    @autoreleasepool {
        if (fclce_ensure_sink(env) != 0) {
            return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-3");
        }
        jclass sink = NULL;
        jmethodID onEvent = NULL;
        jmethodID snapshot = NULL;
        jmethodID reset = NULL;
        if (fclce_cached_sink(&sink, &onEvent, &snapshot, &reset) == 0) {
            return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-3");
        }

        (*env)->CallStaticVoidMethod(env, sink, reset);
        if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-2");
        }

        // kind 编码固定：0=keyDown、1=keyUp、2=pointerDown、3=pointerMove。
        const jint eventKinds[4] = { 0, 2, 3, 1 };
        const jint eventCodes[4] = { 87, 0, 0, 87 };
        const jfloat eventX[4] = { 0.0f, 0.5f, 0.25f, 0.0f };
        const jfloat eventY[4] = { 0.0f, 0.5f, 0.75f, 0.0f };
        for (int index = 0; index < 4; index++) {
            (*env)->CallStaticVoidMethod(env, sink, onEvent,
                                         eventKinds[index], eventCodes[index],
                                         eventX[index], eventY[index]);
            if ((*env)->ExceptionCheck(env)) {
                (*env)->ExceptionClear(env);
                return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-2");
            }
        }

        jstring snapshotValue = (jstring)(*env)->CallStaticObjectMethod(env, sink, snapshot);
        if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-2");
        }
        if (snapshotValue == NULL) {
            return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-4");
        }

        const char *snapshotCharacters = (*env)->GetStringUTFChars(env, snapshotValue, NULL);
        if (snapshotCharacters == NULL) {
            (*env)->ExceptionClear(env);
            (*env)->DeleteLocalRef(env, snapshotValue);
            return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-2");
        }
        char message[1024];
        int written = snprintf(message, sizeof(message), "inputSelfTest=ok %s", snapshotCharacters);
        (*env)->ReleaseStringUTFChars(env, snapshotValue, snapshotCharacters);
        (*env)->DeleteLocalRef(env, snapshotValue);
        if (written < 0 || (size_t)written >= sizeof(message)) {
            return (*env)->NewStringUTF(env, "inputSelfTest=fail code=-4");
        }
        return (*env)->NewStringUTF(env, message);
    }
}

/// `NativeBridge.nativeShutdown()` → JVM 退出前清空 C 侧状态（v0.3.6 R2.2）。
/// 由 Java 探针 `fclce.bridge.GraphicsBridgeProbe` 在 `main` 返回前调用（此时 JVM 仍存活，
/// `DeleteGlobalRef` 合法）：清掉 `InputSink` 全局引用与 3 个方法 ID 并置 `gFclceVm = NULL`。
/// 目的：JLI 返回后 `fclce_bridge_input_ready() == 0`、`fclce_bridge_input_push()` 返回 -1，
/// 不再对已 `DestroyJavaVM` 的 JavaVM 调 `GetEnv` / `AttachCurrentThread`。
/// 说明：`JNI_OnUnload` 在 HotSpot 退出时并不保证被调用，故必须有这条显式路径。
JNIEXPORT void JNICALL Java_fclce_bridge_NativeBridge_nativeShutdown(JNIEnv *env, jclass cls) {
    (void)cls;
    pthread_mutex_lock(&gFclceStateLock);
    fclce_reset_sink_locked(env);
    gFclceVm = NULL;
    pthread_mutex_unlock(&gFclceStateLock);
}
