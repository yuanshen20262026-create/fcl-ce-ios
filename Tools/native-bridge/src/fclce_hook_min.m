/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/main_hook.m 的裁剪版。
 *
 * 第一方改造（见 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.2 A7）：
 *  - 仅保留 hooked_open（/etc/resolv.conf -> $AME_HOME/resolv.conf）与
 *    hooked_abort / hooked_exit 结构化脱敏日志；
 *  - 不含 hooked_dlopen / hooked_dlopen_26_ppl / mach_excServer.c / dyld bypass；
 *  - 使用第一方 BSD-3-Clause fclce_fishhook.c（上游 fishhook submodule 在归档中为空）。
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdarg.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <fcntl.h>
#import <limits.h>
#import <signal.h>
#import <sys/types.h>
#import <unistd.h>

#include "fclce_amethyst_env.h"
#include "fclce_fishhook.h"

static void (*orig_abort)(void) = NULL;
static void (*orig_exit)(int) = NULL;
static int (*orig_open)(const char *, int, ...) = NULL;

static void hooked_abort(void) {
    fclce_log_msg("abort() called（未真机验证，本版仍不能进游戏）");
    if (orig_abort) {
        orig_abort();
    }
    _exit(SIGABRT);
}

static void hooked_exit(int code) {
    fclce_log_msg("exit(%d) called（未真机验证，本版仍不能进游戏）", code);
    if (orig_exit) {
        orig_exit(code);
    }
    _exit(code);
}

static int hooked_open(const char *path, int oflag, ...) {
    /* 仅当 O_CREAT 置位时变参列表才带 mode，避免读取未初始化值。 */
    mode_t mode = 0;
    if (oflag & O_CREAT) {
        va_list args;
        va_start(args, oflag);
        mode = (mode_t)va_arg(args, int);
        va_end(args);
    }

    if (path && strcmp(path, "/etc/resolv.conf") == 0) {
        const char *ameHome = getenv("AME_HOME");
        if (ameHome && *ameHome) {
            char redirect[PATH_MAX];
            snprintf(redirect, sizeof(redirect), "%s/resolv.conf", ameHome);
            return orig_open ? orig_open(redirect, oflag, mode) : open(redirect, oflag, mode);
        }
    }
    return orig_open ? orig_open(path, oflag, mode) : open(path, oflag, mode);
}

void fclce_hook_min_init(void) {
    static bool installed = false;
    if (installed) {
        return;
    }
    installed = true;
    struct fclce_rebinding rebindings[] = {
        { "abort", (void *)hooked_abort, (void **)&orig_abort },
        { "exit", (void *)hooked_exit, (void **)&orig_exit },
        { "open", (void *)hooked_open, (void **)&orig_open }
    };
    int bound = fclce_rebind_symbols(rebindings, sizeof(rebindings) / sizeof(rebindings[0]));
    fclce_log_msg("hook_min_init：重绑 %d/3 个符号", bound);
}
