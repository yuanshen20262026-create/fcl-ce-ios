#!/bin/bash
# 编译第一方 Amethyst 原生桥 libfclceamethyst.dylib（v0.3.7 R2.3 / T02，第一方原创，GPL-3.0）。
#
# 用法：bash Tools/native-bridge/scripts/build-native-bridge.sh [output-dylib]
# 默认输出：runtime-build/runtime/bridge/libfclceamethyst.dylib
#
# 注意 macOS bash 3.2：${VAR}中文；set -euo pipefail 下避免 `xx | grep -q`，
# 导出符号/加载命令一律先重定向到文件再 grep。

set -euo pipefail

OUT="${1:-runtime-build/runtime/bridge/libfclceamethyst.dylib}"
BUILD_DIR="build"
mkdir -p "$(dirname "$OUT")" "$BUILD_DIR"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"

xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" \
  -dynamiclib -Os -fobjc-arc -fcommon \
  -install_name @rpath/libfclceamethyst.dylib \
  -ITools/graphics-bridge/include \
  -ITools/native-bridge/include \
  -ITools/native-bridge/include/amethyst \
  -ITools/native-bridge/include/amethyst/external/mesa \
  -ITools/native-bridge/config \
  -Wl,-rpath,@loader_path/../renderers \
  -Wl,-rpath,@executable_path/Runtime/renderers \
  Tools/native-bridge/src/fclce_fishhook.c \
  Tools/native-bridge/src/fclce_surface_registry.m \
  Tools/native-bridge/src/fclce_native_entry.m \
  Tools/native-bridge/src/fclce_hook_min.m \
  Tools/native-bridge/src/fclce_java_launcher.m \
  Tools/native-bridge/src/fclce_egl_bridge.m \
  Tools/native-bridge/src/fclce_gl_bridge.m \
  Tools/native-bridge/src/fclce_input_bridge_v3.m \
  Tools/native-bridge/src/fclce_uikit_bridge.m \
  Tools/native-bridge/src/fclce_glfw_jni.m \
  -framework Foundation -framework QuartzCore -framework UIKit \
  -framework CoreGraphics -framework CoreFoundation \
  -o "$OUT"

ls -la "$OUT"

# 1) 导出符号自检（nm 输出带前导下划线；先重定向到文件再 grep）。
EXPORTS_FILE="$BUILD_DIR/amethyst_bridge_exports.txt"
nm -gU "$OUT" > "$EXPORTS_FILE"
REQUIRED_SYMBOLS=(
  _JNI_OnLoad
  _JNI_OnUnload
  _pojavInit
  _pojavInitOpenGL
  _pojavCreateContext
  _pojavMakeCurrent
  _pojavSwapBuffers
  _pojavSwapInterval
  _pojavTerminate
  _pojavPumpEvents
  _pojavRewindEvents
  _pojavGetCurrentContext
  _Java_org_lwjgl_glfw_CallbackBridge_nativeClipboard
  _Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing
  _Java_org_lwjgl_glfw_CallbackBridge_nativeIsGrabbing
  _Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow
  _Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos
  _Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA
  _Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos
  _Java_org_lwjgl_glfw_GLFW_nglfwSetCharCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetCharModsCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetCursorEnterCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetCursorPosCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetFramebufferSizeCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetKeyCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetMouseButtonCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetScrollCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetWindowPosCallback
  _Java_org_lwjgl_glfw_GLFW_nglfwSetWindowSizeCallback
  _Java_net_kdt_pojavlaunch_uikit_UIKit_showError
  _fclce_register_surface
  _fclce_current_surface
  _fclce_unregister_surface
  _fclce_set_surface_size
  _fclce_surface_dimensions
  _fclce_amethyst_bridge_api_version
  _fclce_amethyst_input_key
  _fclce_amethyst_input_mouse
  _fclce_amethyst_input_scroll
  _fclce_amethyst_input_size
  _fclce_amethyst_input_cursor
  _fclce_amethyst_prepare_jvm_env
  _fclce_validate_virtual_memory_space
  _fclce_amethyst_launch_jvm
  _fclce_amethyst_egl_selftest
  _fclce_egl_selftest
  _fclce_show_error
  _fclce_set_error_handler
  _dlsym_EGL
  _set_gl_bridge_tbl
  _JNI_LWJGL_changeRenderer
  _CallbackBridge_nativeSendKey
  _CallbackBridge_nativeSendMouseButton
  _CallbackBridge_nativeSendScreenSize
  _CallbackBridge_nativeSendScroll
  _pojavPumpEvents
  _pojavRewindEvents
  _sendData
  _sendDataFloat
)
for sym in "${REQUIRED_SYMBOLS[@]}"; do
  if ! grep -q "${sym}$" "$EXPORTS_FILE"; then
    echo "错误：libfclceamethyst.dylib 缺少导出符号 ${sym}"
    cat "$EXPORTS_FILE"
    exit 1
  fi
done
echo "OK  libfclceamethyst.dylib 导出符号齐全（${#REQUIRED_SYMBOLS[@]} 项关键符号，总导出 $(wc -l < "$EXPORTS_FILE" | tr -d ' ') 个）"

# 2) rpath / install_name 校验。
LOAD_CMDS="$BUILD_DIR/amethyst_bridge_load_commands.txt"
otool -l "$OUT" > "$LOAD_CMDS"
if ! grep -q "Runtime/renderers" "$LOAD_CMDS"; then
  echo "错误：libfclceamethyst.dylib 缺少 Runtime/renderers rpath"
  exit 1
fi
if ! grep -q "@loader_path/../renderers" "$LOAD_CMDS"; then
  echo "错误：libfclceamethyst.dylib 缺少 @loader_path/../renderers rpath"
  exit 1
fi

# 3) 无 macOS libglfw 依赖校验。
LINKED_LIBS="$BUILD_DIR/amethyst_bridge_linked.txt"
otool -L "$OUT" > "$LINKED_LIBS"
if grep -q "libglfw" "$LINKED_LIBS"; then
  echo "错误：libfclceamethyst.dylib 不应链接 macOS libglfw"
  cat "$LINKED_LIBS"
  exit 1
fi
echo "OK  rpath / install_name 正确，且无 macOS libglfw 依赖；未真机验证，本版仍不能进游戏"
