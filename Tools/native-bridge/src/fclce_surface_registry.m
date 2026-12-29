/*
 * Swift/CAMetalLayer 表面注册器（v0.3.7 R2.3 / T02，第一方原创，GPL-3.0）。
 *
 * 主线程注册 CAMetalLayer，渲染线程只读 fclce_current_surface()。
 * 宽度/高度按偶数物理像素对齐（对齐 Amethyst updateSavedResolution 约束）。
 * eglCreateWindowSurface 的 EGLNativeWindowType 必须取自 fclce_current_surface()。
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdatomic.h>
#import "fclce_surface_registry.h"

#if defined(__APPLE__)
#import <QuartzCore/QuartzCore.h>
#endif
/* 纯 C 原子指针保存不透明 CAMetalLayer*；ARC 下避免 ObjC 对象指针与 void* 隐式互转。 */
static _Atomic(FCLCESurfaceRef) gSurface = NULL;

static _Atomic(int) gWidth = 0;
static _Atomic(int) gHeight = 0;

static int fclce_even_positive(int value) {
    if (value <= 0) {
        return 0;
    }
    return (value % 2 == 0) ? value : value - 1;
}

int fclce_register_surface(FCLCESurfaceRef layer, int width, int height) {
    if (layer == NULL) {
        return 0;
    }
#if defined(__APPLE__)
    CAMetalLayer *metalLayer = (__bridge CAMetalLayer *)layer;
    if (![metalLayer isKindOfClass:[CAMetalLayer class]]) {
        return 0;
    }
#endif
    atomic_store_explicit(&gSurface, (FCLCESurfaceRef)layer, memory_order_release);
    atomic_store_explicit(&gWidth, fclce_even_positive(width), memory_order_release);
    atomic_store_explicit(&gHeight, fclce_even_positive(height), memory_order_release);
    return 1;
}

FCLCESurfaceRef fclce_current_surface(void) {
    return atomic_load_explicit(&gSurface, memory_order_acquire);
}

int fclce_unregister_surface(void) {
    atomic_store_explicit(&gSurface, (FCLCESurfaceRef)NULL, memory_order_release);
    atomic_store_explicit(&gWidth, 0, memory_order_release);
    atomic_store_explicit(&gHeight, 0, memory_order_release);
    return 1;
}

int fclce_set_surface_size(int width, int height) {
    int w = fclce_even_positive(width);
    int h = fclce_even_positive(height);
    atomic_store_explicit(&gWidth, w, memory_order_release);
    atomic_store_explicit(&gHeight, h, memory_order_release);
    return (w > 0 && h > 0) ? 1 : 0;
}

void fclce_surface_dimensions(int *width, int *height) {
    if (width) {
        *width = atomic_load_explicit(&gWidth, memory_order_acquire);
    }
    if (height) {
        *height = atomic_load_explicit(&gHeight, memory_order_acquire);
    }
}
