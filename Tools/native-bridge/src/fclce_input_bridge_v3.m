/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/input_bridge_v3.m。
 *
 * 第一方改造（见 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.2 A4 / §3.4 / §3.8）：
 *  - 删除 registerOpenHandler（forkAndExec / ProcessHandleImpl / CTCClipboard / CTCDesktopPeer）、
 *    hackFix18LWJGL、openURLGlobal / processPath 及对 SurfaceViewController / MinecraftOptionUtils
 *    的依赖；
 *  - JNI_OnLoad 由 fclce_glfw_jni.m 统一调度，本文件提供 fclce_input_bridge_on_load；
 *  - 保留 events[]/eventCounter 环形队列、ADD_CALLBACK_WWIN ×10、
 *    handleFramebufferSizeJava、pojavPumpEvents / pojavRewindEvents、sendData / sendDataFloat、
 *    CallbackBridge_nativeSend* 与 GLFW/CallbackBridge 的 JNIEXPORT 命名导出；
 *  - nativeSetGrabbing 对齐 C 侧签名 (ZFF)V，nativeClipboard 对齐 (ILjava/lang/String;)Ljava/lang/String;。
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdatomic.h>
#import <math.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

#include "fclce_amethyst_env.h"
#include "fclce_native_entry.h"
#include "glfw_keycodes.h"

void fclce_input_bridge_on_load(JavaVM *vm, JNIEnv *env) {
    runtimeJavaVMPtr = vm;
    runtimeJNIEnvPtr = env;
    if (!env) {
        return;
    }
    jclass glfwClass = (*env)->FindClass(env, "org/lwjgl/glfw/GLFW");
    if (!glfwClass) {
        (*env)->ExceptionClear(env);
        fclce_log_msg("JNI_OnLoadGLFW: 未找到 org/lwjgl/glfw/GLFW（R2.3 自检或 Java 桥未部署）");
        return;
    }
    vmGlfwClass = (jclass)(*env)->NewGlobalRef(env, glfwClass);
    method_internalWindowSizeChanged = (*env)->GetStaticMethodID(env, vmGlfwClass, "internalWindowSizeChanged", "(JII)V");
    jfieldID field_keyDownBuffer = (*env)->GetStaticFieldID(env, vmGlfwClass, "keyDownBuffer", "Ljava/nio/ByteBuffer;");
    if (field_keyDownBuffer) {
        jobject keyDownBufferJ = (*env)->GetStaticObjectField(env, vmGlfwClass, field_keyDownBuffer);
        if (keyDownBufferJ) {
            keyDownBuffer = (*env)->GetDirectBufferAddress(env, keyDownBufferJ);
        }
    }
    if (!method_internalWindowSizeChanged) {
        (*env)->ExceptionClear(env);
    }
}

void fclce_input_bridge_on_unload(void) {
    runtimeJNIEnvPtr = NULL;
}

#define ADD_CALLBACK_WWIN(NAME) \
JNIEXPORT jlong JNICALL Java_org_lwjgl_glfw_GLFW_nglfwSet##NAME##Callback(JNIEnv *env, jclass cls, jlong window, jlong callbackptr) { \
    (void)env; (void)cls; (void)window; \
    void **oldCallback = (void **)&GLFW_invoke_##NAME; \
    GLFW_invoke_##NAME = (GLFW_invoke_##NAME##_func *)(uintptr_t)callbackptr; \
    return (jlong)(uintptr_t)(*oldCallback); \
}

ADD_CALLBACK_WWIN(Char)
ADD_CALLBACK_WWIN(CharMods)
ADD_CALLBACK_WWIN(CursorEnter)
ADD_CALLBACK_WWIN(CursorPos)
ADD_CALLBACK_WWIN(FramebufferSize)
ADD_CALLBACK_WWIN(Key)
ADD_CALLBACK_WWIN(MouseButton)
ADD_CALLBACK_WWIN(Scroll)
ADD_CALLBACK_WWIN(WindowPos)
ADD_CALLBACK_WWIN(WindowSize)

#undef ADD_CALLBACK_WWIN

void sendData(short type, int i1, int i2, short i3, short i4) {
    size_t counter = atomic_load_explicit(&eventCounter, memory_order_acquire);
    if (counter < FCLCE_MAX_EVENTS - 1) {
        GLFWInputEvent *event = &events[counter++];
        event->type = type;
        event->i1 = i1;
        event->i2 = i2;
        event->i3 = i3;
        event->i4 = i4;
    }
    atomic_store_explicit(&eventCounter, counter, memory_order_release);
}

void sendDataFloat(short type, float i1, float i2, short i3, short i4) {
    size_t counter = atomic_load_explicit(&eventCounter, memory_order_acquire);
    if (counter < FCLCE_MAX_EVENTS - 1) {
        GLFWInputEvent *event = &events[counter++];
        event->type = type;
        event->f1 = i1;
        event->f2 = i2;
        event->i3 = i3;
        event->i4 = i4;
    }
    atomic_store_explicit(&eventCounter, counter, memory_order_release);
}

void handleFramebufferSizeJava(void *window, int w, int h) {
    if (GLFW_invoke_CursorEnter) {
        GLFW_invoke_CursorEnter(window, 1);
    }
    if (GLFW_invoke_WindowPos) {
        GLFW_invoke_WindowPos(window, 0, 0);
    }
    if (runtimeJNIEnvPtr && vmGlfwClass && method_internalWindowSizeChanged) {
        (*runtimeJNIEnvPtr)->CallStaticVoidMethod(runtimeJNIEnvPtr, vmGlfwClass,
                                                  method_internalWindowSizeChanged, (jlong)(uintptr_t)window, w, h);
    }
}

void pojavPumpEvents(void *window) {
    static bool setInputReady = false;
    if (!setInputReady) {
        setInputReady = true;
        CallbackBridge_nativeSetInputReady(true);
    }
    size_t counter = atomic_load_explicit(&eventCounter, memory_order_acquire);
    if (counter > FCLCE_MAX_EVENTS) {
        counter = FCLCE_MAX_EVENTS;
    }
    if ((cLastX != cursorX || cLastY != cursorY) && GLFW_invoke_CursorPos && isUseStackQueueCall) {
        cLastX = cursorX;
        cLastY = cursorY;
        GLFW_invoke_CursorPos(window, cursorX, cursorY);
    }
    for (size_t i = 0; i < counter; i++) {
        GLFWInputEvent event = events[i];
        switch (event.type) {
            case EVENT_TYPE_CHAR:
                if (GLFW_invoke_Char) { GLFW_invoke_Char(window, (unsigned int)event.i1); }
                break;
            case EVENT_TYPE_CHAR_MODS:
                if (GLFW_invoke_CharMods) { GLFW_invoke_CharMods(window, (unsigned int)event.i1, event.i2); }
                break;
            case EVENT_TYPE_KEY:
                if (GLFW_invoke_Key) { GLFW_invoke_Key(window, event.i1, event.i2, event.i3, event.i4); }
                break;
            case EVENT_TYPE_MOUSE_BUTTON:
                if (GLFW_invoke_MouseButton) { GLFW_invoke_MouseButton(window, event.i1, event.i2, event.i3); }
                break;
            case EVENT_TYPE_SCROLL:
                if (GLFW_invoke_Scroll) { GLFW_invoke_Scroll(window, event.f1, event.f2); }
                break;
            case EVENT_TYPE_FRAMEBUFFER_SIZE:
                handleFramebufferSizeJava(window, event.i1, event.i2);
                if (GLFW_invoke_FramebufferSize) { GLFW_invoke_FramebufferSize(window, event.i1, event.i2); }
                break;
            case EVENT_TYPE_WINDOW_SIZE:
                handleFramebufferSizeJava(window, event.i1, event.i2);
                if (GLFW_invoke_WindowSize) { GLFW_invoke_WindowSize(window, event.i1, event.i2); }
                break;
            default:
                break;
        }
    }
    atomic_store_explicit(&eventCounter, counter, memory_order_release);
}

void pojavRewindEvents(void) {
    atomic_store_explicit(&eventCounter, 0, memory_order_release);
}

JNIEXPORT void JNICALL
Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos(JNIEnv *env, jclass clazz, jlong window, jobject xpos, jobject ypos) {
    (void)clazz; (void)window;
    double *x = (double *)(*env)->GetDirectBufferAddress(env, xpos);
    double *y = (double *)(*env)->GetDirectBufferAddress(env, ypos);
    if (x) { *x = cursorX; }
    if (y) { *y = cursorY; }
}

JNIEXPORT void JNICALL
Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA(JNIEnv *env, jclass clazz, jlong window, jdoubleArray xpos, jdoubleArray ypos) {
    (void)clazz; (void)window;
    (*env)->SetDoubleArrayRegion(env, xpos, 0, 1, &cursorX);
    (*env)->SetDoubleArrayRegion(env, ypos, 0, 1, &cursorY);
}

JNIEXPORT void JNICALL
Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos(JNIEnv *env, jclass clazz, jlong window, jdouble xpos, jdouble ypos) {
    (void)env; (void)clazz; (void)window;
    cLastX = cursorX = xpos;
    cLastY = cursorY = ypos;
}

JNIEXPORT void JNICALL
Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow(JNIEnv *env, jclass clazz, jlong window) {
    (void)env; (void)clazz;
    showingWindow = (long)window;
}

static char fclce_get_key_modifiers(int key, int action) {
    static char currMods = 0;
    char mod = 0;
    switch (key) {
        case GLFW_KEY_LEFT_SHIFT: mod = GLFW_MOD_SHIFT; break;
        case GLFW_KEY_LEFT_CONTROL: mod = GLFW_MOD_CONTROL; break;
        case GLFW_KEY_LEFT_ALT: mod = GLFW_MOD_ALT; break;
        case GLFW_KEY_CAPS_LOCK: mod = GLFW_MOD_CAPS_LOCK; break;
        case GLFW_KEY_NUM_LOCK: mod = GLFW_MOD_NUM_LOCK; break;
        default: return currMods;
    }
    if (action) { currMods |= mod; } else { currMods &= (char)~mod; }
    return currMods;
}

void CallbackBridge_nativeSetInputReady(bool inputReady) {
    isInputReady = inputReady;
    if (inputReady) {
        if (GLFW_invoke_FramebufferSize) {
            GLFW_invoke_FramebufferSize((void *)(uintptr_t)showingWindow, windowWidth, windowHeight);
        }
        if (GLFW_invoke_WindowSize) {
            GLFW_invoke_WindowSize((void *)(uintptr_t)showingWindow, windowWidth, windowHeight);
        }
    }
}

bool CallbackBridge_nativeSendChar(jchar codepoint) {
    if (GLFW_invoke_Char && isInputReady) {
        if (isUseStackQueueCall) {
            sendData(EVENT_TYPE_CHAR, (unsigned int)codepoint, 0, 0, 0);
        } else {
            GLFW_invoke_Char((void *)(uintptr_t)showingWindow, (unsigned int)codepoint);
        }
        return true;
    }
    return false;
}

bool CallbackBridge_nativeSendCharMods(jchar codepoint, int mods) {
    if (GLFW_invoke_CharMods && isInputReady) {
        if (isUseStackQueueCall) {
            sendData(EVENT_TYPE_CHAR_MODS, (unsigned int)codepoint, mods, 0, 0);
        } else {
            GLFW_invoke_CharMods((void *)(uintptr_t)showingWindow, (unsigned int)codepoint, mods);
        }
        return true;
    }
    return false;
}

void CallbackBridge_nativeSendCursorPos(char event, double x, double y) {
    if (!GLFW_invoke_CursorPos || !isInputReady) {
        return;
    }
    switch (event) {
        case ACTION_DOWN:
        case ACTION_UP:
            if (!isGrabbing) {
                cursorX = x;
                cursorY = y;
            }
            break;
        case ACTION_MOVE:
            if (isGrabbing) {
                cursorX += x - cLastX;
                cursorY += y - cLastY;
            } else {
                cursorX = x;
                cursorY = y;
            }
            break;
        case ACTION_MOVE_MOTION:
            cursorX += x;
            cursorY += y;
            break;
        default:
            break;
    }
    if (!isUseStackQueueCall) {
        GLFW_invoke_CursorPos((void *)(uintptr_t)showingWindow, cursorX, cursorY);
    }
}

void CallbackBridge_nativeSendKey(int key, int scancode, int action, int mods) {
    if (GLFW_invoke_Key && isInputReady) {
        if (keyDownBuffer && key >= 32) {
            size_t idx = (size_t)(key - 32);
            /* keyDownBuffer 为 patched GLFW 的 keyDownBuffer 直接内存（512 字节）。 */
            if (idx < 512) {
                keyDownBuffer[idx] = (jbyte)action;
            }
        }
        if (mods == 0) {
            mods = fclce_get_key_modifiers(key, action);
        }
        if (isUseStackQueueCall) {
            sendData(EVENT_TYPE_KEY, key, scancode, (short)action, (short)mods);
        } else {
            GLFW_invoke_Key((void *)(uintptr_t)showingWindow, key, scancode, action, mods);
        }
    }
    /* Minecraft on macOS expects Command key for shortcuts. */
    if (key == GLFW_KEY_LEFT_CONTROL) {
        CallbackBridge_nativeSendKey(GLFW_KEY_LEFT_SUPER, 0, action, mods);
    } else if (key == GLFW_KEY_RIGHT_CONTROL) {
        CallbackBridge_nativeSendKey(GLFW_KEY_RIGHT_SUPER, 0, action, mods);
    }
}

void CallbackBridge_nativeSendMouseButton(int button, int action, int mods) {
    if (!isInputReady || button < 0 || !GLFW_invoke_MouseButton) {
        return;
    }
    if (mods == 0) {
        mods = fclce_get_key_modifiers(0, action);
    }
    if (isUseStackQueueCall) {
        sendData(EVENT_TYPE_MOUSE_BUTTON, button, action, (short)mods, 0);
    } else {
        GLFW_invoke_MouseButton((void *)(uintptr_t)showingWindow, button, action, mods);
    }
}

void CallbackBridge_nativeSendScreenSize(int width, int height) {
    windowWidth = width;
    windowHeight = height;
    if (!isInputReady) {
        return;
    }
    if (GLFW_invoke_FramebufferSize) {
        if (isUseStackQueueCall) {
            sendData(EVENT_TYPE_FRAMEBUFFER_SIZE, width, height, 0, 0);
        } else {
            GLFW_invoke_FramebufferSize((void *)(uintptr_t)showingWindow, width, height);
        }
    }
    if (GLFW_invoke_WindowSize) {
        if (isUseStackQueueCall) {
            sendData(EVENT_TYPE_WINDOW_SIZE, width, height, 0, 0);
        } else {
            GLFW_invoke_WindowSize((void *)(uintptr_t)showingWindow, width, height);
        }
    }
}

void CallbackBridge_nativeSendScroll(double xoffset, double yoffset) {
    if (GLFW_invoke_Scroll && isInputReady) {
        if (isUseStackQueueCall) {
            sendDataFloat(EVENT_TYPE_SCROLL, (float)xoffset, (float)yoffset, 0, 0);
        } else {
            GLFW_invoke_Scroll((void *)(uintptr_t)showingWindow, xoffset, yoffset);
        }
    }
}

JNIEXPORT jstring JNICALL
Java_org_lwjgl_glfw_CallbackBridge_nativeClipboard(JNIEnv *env, jclass clazz, jint action, jstring copySrc) {
    (void)clazz;
    return UIKit_accessClipboard(env, action, copySrc);
}

JNIEXPORT void JNICALL
Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing(JNIEnv *env, jclass clazz, jboolean grabbing, jfloat xset, jfloat yset) {
    (void)env; (void)clazz; (void)xset; (void)yset;
    isGrabbing = grabbing;
    /* 不操作 UIViewController / UIWindow；Swift 表面注册器独占视图生命周期。 */
}

JNIEXPORT jboolean JNICALL
Java_org_lwjgl_glfw_CallbackBridge_nativeIsGrabbing(JNIEnv *env, jclass clazz) {
    (void)env; (void)clazz;
    return isGrabbing;
}
