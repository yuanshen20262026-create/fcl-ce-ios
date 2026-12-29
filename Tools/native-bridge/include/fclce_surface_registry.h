/*
 * Swift/CAMetalLayer 表面注册器 C ABI（v0.3.7 R2.3 / T01，第一方原创，GPL-3.0）。
 *
 * Swift 侧不经 bridging header，使用 dlopen/dlsym 调用本头文件声明的 C 函数。
 * `FCLCESurfaceRef` 在 iOS 上为 (__bridge void *)CAMetalLayer *；
 * 注册器以原子指针保存 layer，eglCreateWindowSurface 用 fclce_current_surface() 取回。
 * 未真机验证，本版仍不能进游戏。
 */
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void *FCLCESurfaceRef;

/** 注册 CAMetalLayer 与当前物理像素尺寸（偶数对齐）；返回 1 成功、0 失败（layer 为空或非 CAMetalLayer）。 */
int fclce_register_surface(FCLCESurfaceRef layer, int width, int height);

/** 取当前注册的 CAMetalLayer；未注册时返回 NULL（绝不能伪造表面）。 */
FCLCESurfaceRef fclce_current_surface(void);

/** 注销表面引用；返回 1。 */
int fclce_unregister_surface(void);

/** 同步物理像素尺寸（偶数对齐）；返回 1。 */
int fclce_set_surface_size(int width, int height);

/** 读取最近一次注册/同步的宽高（可为 NULL 指针表示不关心）。 */
void fclce_surface_dimensions(int *width, int *height);

#ifdef __cplusplus
}
#endif
