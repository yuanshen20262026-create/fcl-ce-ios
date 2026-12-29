/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/ctxbridges/bridge_tbl.h。
 * 第一方改造：R2.3 不编入 OSMesa 分支（osm_bridge.h 依赖不在本阶段），
 * 且将 currentBundle 由 static __thread 改为跨翻译单元共享的 extern __thread，
 * 修复上游 gl_bridge.m 与 egl_bridge.m 各自持有一份静态副本的问题。
 * 未真机验证，本版仍不能进游戏。
 */
#pragma once

#include <stdbool.h>
#include "EGL/egl.h"

typedef struct {
    EGLConfig config;
    EGLint format;
    EGLContext context;
    EGLSurface surface;
} gl_render_window_t;

typedef struct {
    gl_render_window_t gl;
} basic_render_window_t;

typedef bool (*fclce_br_init_t)(void);
typedef basic_render_window_t *(*fclce_br_init_context_t)(basic_render_window_t *share);
typedef void (*fclce_br_make_current_t)(basic_render_window_t *bundle);
typedef void (*fclce_br_swap_buffers_t)(void);
typedef void (*fclce_br_swap_interval_t)(int swapInterval);
typedef void (*fclce_br_terminate_t)(void);

extern fclce_br_init_t br_init;
extern fclce_br_init_context_t br_init_context;
extern fclce_br_make_current_t br_make_current;
extern fclce_br_swap_buffers_t br_swap_buffers;
extern fclce_br_swap_interval_t br_swap_interval;
extern fclce_br_terminate_t br_terminate;
extern __thread basic_render_window_t *fclce_current_bundle;

static inline basic_render_window_t *br_get_current(void) {
    return fclce_current_bundle;
}

/** 绑定 EGL/GL 桥函数指针表（fclce_gl_bridge.m）。 */
void set_gl_bridge_tbl(void);
