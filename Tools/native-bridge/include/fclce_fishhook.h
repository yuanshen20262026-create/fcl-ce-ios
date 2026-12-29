/*
 * Mach-O 符号重绑定最小实现（BSD-3-Clause）。
 *
 * 上游 Amethyst-iOS Natives/external/fishhook 为 git submodule，
 * codeload 固定 commit 归档中该目录为空（无 fishhook.c/h）。
 * 本实现参照 fishhook 的公开算法（Mach-O __DATA,__nl_symbol_ptr /
 * __DATA,__la_symbol_ptr + indirect symbol table + symtab），为第一方原创实现，
 * 仅支持 R2.3 的 hooked_open / hooked_abort / hooked_exit 三个 C 符号。
 * 未真机验证，本版仍不能进游戏。
 */
#pragma once

#include <stddef.h>

struct fclce_rebinding {
    const char *name;
    void *replacement;
    void **replaced;
};

/** 重绑当前进程所有加载镜像中的指定符号；返回成功重绑数量。 */
int fclce_rebind_symbols(struct fclce_rebinding rebindings[], size_t rebindings_nel);
