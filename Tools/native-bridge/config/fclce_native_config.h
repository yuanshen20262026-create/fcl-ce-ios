/*
 * FCL-CE iOS 原生桥配置宏（v0.3.7 R2.3 / T01，第一方原创，GPL-3.0）。
 *
 * 替代上游 Natives/config.h.in（CMake @CONFIG_*@ 宏），不引入 CMake 依赖。
 * 固定上游：AngelAuraMC/Amethyst-iOS @ f98c4133c72d39e06ceac42b57cc4477c52105fc（GPL-3.0）。
 * 诚实边界：代码就绪、未真机验证，本版仍不能进游戏。
 */
#pragma once

#define FCLCE_AMETHYST_COMMIT "f98c4133c72d39e06ceac42b57cc4477c52105fc"
#define FCLCE_AMETHYST_ARCHIVE_SHA256 "b8cdd0bb8b541b3baf87b86f36a5cd9b8634455c512b80fd525696d8f2ffde5b"
#define FCLCE_BRIDGE_API_VERSION 3

#define FCLCE_CONFIG_TYPE "development"
#define FCLCE_CONFIG_BRANCH "r2.3-native-bridge"

/* R2.3 渲染器固定为 GL4ES 1.1.4 + MetalANGLE EGL/GLESv2；OSMesa 留待 R3。 */
#define FCLCE_DEFAULT_RENDERER "libgl4es_114.dylib"
#define FCLCE_EGL_LIB_PATH "@rpath/libEGL.framework/libEGL"
#define FCLCE_GLESV2_LIB_PATH "@rpath/libGLESv2.framework/libGLESv2"
#define FCLCE_EGL_SELFTEST_OK "FCLCE_EGL_SELFTEST_OK"
#define FCLCE_EGL_SELFTEST_FAIL "FCLCE_EGL_SELFTEST_FAIL"

/* 第一方桥安装名，与 build-native-bridge.sh 的 -install_name 一致。 */
#define FCLCE_AMETHYST_DYLIB_INSTALL_NAME "@rpath/libfclceamethyst.dylib"
