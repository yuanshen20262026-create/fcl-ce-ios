/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/environ.h + Natives/utils.h 常量。
 * 第一方改造：去除 UIKit 依赖与每个翻译单元重复定义的全局变量（改为 extern + 单一定义），
 * 删除 JIT26 / dyld bypass / UIKit hook 相关声明；仅保留 R2.3 输入桥与 EGL/GLFW 契约所需部分。
 * 修改点见 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.2 A4 / §3.4。
 * 未真机验证，本版仍不能进游戏。
 */
#pragma once

#include <stdbool.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include "jni.h"

/* 来源：Amethyst-iOS Natives/utils.h（GPL-3.0），保留原常量值。 */
#define ACTION_DOWN 0
#define ACTION_UP 1
#define ACTION_MOVE 2
#define ACTION_MOVE_MOTION 3

#define BUTTON1_DOWN_MASK (1 << 10)
#define BUTTON2_DOWN_MASK (1 << 11)
#define BUTTON3_DOWN_MASK (1 << 12)

#define EVENT_TYPE_CHAR 1000
#define EVENT_TYPE_CHAR_MODS 1001
#define EVENT_TYPE_CURSOR_ENTER 1002
#define EVENT_TYPE_CURSOR_POS 1003
#define EVENT_TYPE_FRAMEBUFFER_SIZE 1004
#define EVENT_TYPE_KEY 1005
#define EVENT_TYPE_MOUSE_BUTTON 1006
#define EVENT_TYPE_SCROLL 1007
#define EVENT_TYPE_WINDOW_POS 1008
#define EVENT_TYPE_WINDOW_SIZE 1009

#define GLFW_FOCUSED 0x00020001
#define GLFW_VISIBLE 0x00020004

#define RENDERER_NAME_GL4ES "libgl4es_114.dylib"
#define RENDERER_NAME_VK_ZINK "libOSMesa.8.dylib"

#define FCLCE_MAX_EVENTS 8000

typedef struct {
    short type;
    union {
        int i1;
        float f1;
    };
    union {
        int i2;
        float f2;
    };
    short i3;
    short i4;
} GLFWInputEvent;

typedef void GLFW_invoke_Char_func(void *window, unsigned int codepoint);
typedef void GLFW_invoke_CharMods_func(void *window, unsigned int codepoint, int mods);
typedef void GLFW_invoke_CursorEnter_func(void *window, int entered);
typedef void GLFW_invoke_CursorPos_func(void *window, double xpos, double ypos);
typedef void GLFW_invoke_FramebufferSize_func(void *window, int width, int height);
typedef void GLFW_invoke_Key_func(void *window, int key, int scancode, int action, int mods);
typedef void GLFW_invoke_MouseButton_func(void *window, int button, int action, int mods);
typedef void GLFW_invoke_Scroll_func(void *window, double xoffset, double yoffset);
typedef void GLFW_invoke_WindowPos_func(void *window, int x, int y);
typedef void GLFW_invoke_WindowSize_func(void *window, int width, int height);

#define ADD_CALLBACK_WWIN(NAME) \
    GLFW_invoke_##NAME##_func *GLFW_invoke_##NAME;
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

/* 单一定定义在 fclce_native_entry.m（避免上游 environ.h 在多个 .m 中重复定义）。 */
extern atomic_size_t eventCounter;
extern GLFWInputEvent events[FCLCE_MAX_EVENTS];
extern double cursorX, cursorY, cLastX, cLastY;
extern jmethodID method_internalWindowSizeChanged;
extern jclass bridgeClazz;
extern jclass vmGlfwClass;
extern jboolean isGrabbing;
extern jbyte *keyDownBuffer;
extern JavaVM *runtimeJavaVMPtr;
extern JNIEnv *runtimeJNIEnvPtr;
extern long showingWindow;
extern bool isInputReady, isCursorEntered, isUseStackQueueCall;
extern int windowWidth, windowHeight;
extern int physicalWidth, physicalHeight;
extern int guiScale;
extern float resolutionScale;

/** 脱敏日志输出（过滤 Session ID / accessToken）；可在无 JVM 环境调用。 */
void fclce_log_msg(const char *fmt, ...);
/** NSDebugLog 等价宏（R2.3 统一走 fclce_log_msg，不依赖 NSLog）。 */
#define FCLCE_LOG(...) fclce_log_msg(__VA_ARGS__)
#define NSDebugLog(...) fclce_log_msg(__VA_ARGS__)

/** 输入事件环形队列写入（上游 utils.h 契约）。 */
void sendData(short type, int i1, int i2, short i3, short i4);
void sendDataFloat(short type, float i1, float i2, short i3, short i4);

/** 上游 input_bridge_v3.m 契约（CallbackBridge_nativeSend*）。 */
void CallbackBridge_nativeSetInputReady(bool inputReady);
bool CallbackBridge_nativeSendChar(jchar codepoint);
bool CallbackBridge_nativeSendCharMods(jchar codepoint, int mods);
void CallbackBridge_nativeSendCursorPos(char event, double x, double y);
void CallbackBridge_nativeSendKey(int key, int scancode, int action, int mods);
void CallbackBridge_nativeSendMouseButton(int button, int action, int mods);
void CallbackBridge_nativeSendScreenSize(int width, int height);
void CallbackBridge_nativeSendScroll(double xoffset, double yoffset);

/** input_bridge_v3 的 JNI_OnLoad 子步骤（由 fclce_glfw_jni.m 的 JNI_OnLoad 调度）。 */
void fclce_input_bridge_on_load(JavaVM *vm, JNIEnv *env);
void fclce_input_bridge_on_unload(void);

/** 第一方 RegisterNatives 绑定（fclce_glfw_jni.m）。 */
int fclce_register_glfw_natives(JNIEnv *env);
/** GL 函数地址解析链：gl4es_GetProcAddress -> eglGetProcAddress -> dlsym(RTLD_DEFAULT)。 */
void *fclce_glfw_get_proc_address(const char *name);

/** 剪贴板（fclce_uikit_bridge.m）；以 jstring 对齐 C 侧 JNI 签名。 */
jstring UIKit_accessClipboard(JNIEnv *env, jint action, jstring copySrc);
#define CLIPBOARD_COPY 2000
#define CLIPBOARD_PASTE 2001

/** 更新 org.lwjgl.opengl.libname（无 JVM 时写 FCLCE_LWJGL_LIBNAME 环境变量）。 */
void JNI_LWJGL_changeRenderer(const char *value_c);

/** EGL 函数表加载（fclce_gl_bridge.m）。 */
void dlsym_EGL(void);
/** 真实 EGL/GL 上下文自检（fclce_gl_bridge.m）。 */
const char *fclce_egl_selftest(void);

/** 最小 hook 初始化（fclce_hook_min.m）。 */
void fclce_hook_min_init(void);
