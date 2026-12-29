/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/ios_uikit_bridge.m。
 *
 * 第一方改造（见 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.2 A5 / §3.4.1 C）：
 *  - 仅保留 Java_net_kdt_pojavlaunch_uikit_UIKit_showError（改为调用 fclce_show_error
 *    脱敏日志 / Swift 回调，不弹 UIAlertController、不 exit 进程）与 UIKit_accessClipboard
 *    （UIPasteboard.generalPasteboard）；
 *  - 统一 UIKit_accessClipboard 的 copy 参数为 jstring（对齐 C 侧，
 *    消除上游 CallbackBridge.java 的 jbyteArray 冲突）；
 *  - 删除 UIKit_launchMinecraftSurfaceVC / UIKit_returnToSplitView /
 *    launchInitialViewController / internal_showDialog / showDialog。
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

#include "fclce_amethyst_env.h"
#include "fclce_native_entry.h"

#if defined(__APPLE__)
#import <UIKit/UIKit.h>
#endif

jstring UIKit_accessClipboard(JNIEnv *env, jint action, jstring copySrc) {
    if (!env) {
        return NULL;
    }
    if (action == CLIPBOARD_PASTE) {
#if defined(__APPLE__)
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        if (pasteboard.hasStrings && pasteboard.string.length > 0) {
            return (*env)->NewStringUTF(env, [pasteboard.string UTF8String]);
        }
#endif
        return (*env)->NewStringUTF(env, "");
    }
    if (action == CLIPBOARD_COPY) {
        if (copySrc) {
            const char *text = (*env)->GetStringUTFChars(env, copySrc, NULL);
            if (text) {
#if defined(__APPLE__)
                [UIPasteboard generalPasteboard].string = @(text);
#else
                (void)text;
#endif
                (*env)->ReleaseStringUTFChars(env, copySrc, text);
            }
        }
        return NULL;
    }
    fclce_log_msg("UIKit_accessClipboard: 未知 action=%d", action);
    return NULL;
}

JNIEXPORT void JNICALL
Java_net_kdt_pojavlaunch_uikit_UIKit_showError(JNIEnv *env, jclass clazz, jstring title, jstring message, jboolean exitIfOk) {
    (void)clazz;
    (void)exitIfOk; /* R2.3 不 exit 进程，交由 Swift 侧状态机处理。 */
    const char *titleC = title ? (*env)->GetStringUTFChars(env, title, NULL) : NULL;
    const char *messageC = message ? (*env)->GetStringUTFChars(env, message, NULL) : NULL;
    fclce_show_error(titleC ? titleC : "FCL-CE", messageC ? messageC : "");
    if (titleC) { (*env)->ReleaseStringUTFChars(env, title, titleC); }
    if (messageC) { (*env)->ReleaseStringUTFChars(env, message, messageC); }
}
