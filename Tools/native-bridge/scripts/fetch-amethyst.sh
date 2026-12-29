#!/bin/bash
# 固定来源获取脚本（v0.3.7 R2.3 / T01，第一方原创，GPL-3.0）。
#
# 从固定 commit 归档下载 Amethyst-iOS GPL-3.0 源码并校验 SHA-256，
# 然后**按需抽取** T02/T04 所需的原生头文件、辅助源码与 Java 源码，
# 不把上游 82 MB 完整树（Frameworks / assets / Xcode 工程等）塞进 IPA。
#
# 用法：
#   bash Tools/native-bridge/scripts/fetch-amethyst.sh [extract-dir] [license-dest]
#     extract-dir  默认 native-bridge/amethyst
#     license-dest 默认 runtime-build/runtime/licenses/AMETHYST-GPL-3.0.txt
#
# 环境变量：
#   AMETHYST_ARCHIVE  若已存在本地归档（例如 /tmp/amethyst-f98c413.tar.gz），直接复用并仍校验 SHA-256。
#   AMETHYST_SKIP_DOWNLOAD=1  仅校验并抽取已有归档，绝不跳过 SHA-256 校验。
#
# 注意 macOS bash 3.2：变量紧跟中文写 ${VAR}；set -euo pipefail 下避免 `xx | grep -q`，
# 一律先重定向到文件再 grep。

set -euo pipefail

AMETHYST_COMMIT="f98c4133c72d39e06ceac42b57cc4477c52105fc"
AMETHYST_ARCHIVE_SHA="b8cdd0bb8b541b3baf87b86f36a5cd9b8634455c512b80fd525696d8f2ffde5b"
AMETHYST_ARCHIVE_URL="https://codeload.github.com/AngelAuraMC/Amethyst-iOS/tar.gz/${AMETHYST_COMMIT}"
EXPECTED_LICENSE_BYTES=35156

DEST_DIR="${1:-native-bridge/amethyst}"
LICENSE_DEST="${2:-runtime-build/runtime/licenses/AMETHYST-GPL-3.0.txt}"
ARCHIVE_PATH="${AMETHYST_ARCHIVE:-build/amethyst-f98c413.tar.gz}"

echo "=== Amethyst-iOS 固定来源获取（commit ${AMETHYST_COMMIT}） ==="

file_size() {
  if stat -f%z "$1" >/dev/null 2>&1; then
    stat -f%z "$1"
  else
    stat -c%s "$1"
  fi
}

sha256_of() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

mkdir -p build "$(dirname "$DEST_DIR")"

# 1) 下载固定 commit 归档（或复用已核实的本地归档）。
if [ ! -f "$ARCHIVE_PATH" ]; then
  if [ "${AMETHYST_SKIP_DOWNLOAD:-0}" = "1" ]; then
    echo "错误：AMETHYST_SKIP_DOWNLOAD=1 但归档不存在：$ARCHIVE_PATH"
    exit 1
  fi
  echo "下载：${AMETHYST_ARCHIVE_URL}"
  curl -fL --retry 3 --retry-delay 2 -o "$ARCHIVE_PATH" "$AMETHYST_ARCHIVE_URL"
fi

ACTUAL_SHA="$(sha256_of "$ARCHIVE_PATH")"
if [ "$ACTUAL_SHA" != "$AMETHYST_ARCHIVE_SHA" ]; then
  echo "错误：Amethyst 归档 SHA-256 不匹配"
  echo "  期望：${AMETHYST_ARCHIVE_SHA}"
  echo "  实际：${ACTUAL_SHA}"
  echo "  归档：${ARCHIVE_PATH}"
  exit 1
fi
ARCHIVE_BYTES="$(file_size "$ARCHIVE_PATH")"
echo "OK  SHA-256=${ACTUAL_SHA}（${ARCHIVE_BYTES} 字节）"

# 2) 解压到临时目录（--strip-components=1 去掉归档顶层 amethyst-<sha>/ 前缀）。
EXTRACT_ROOT="${DEST_DIR}"
if [ -d "$EXTRACT_ROOT/Natives" ] && [ -f "$EXTRACT_ROOT/LICENSE" ]; then
  echo "目标目录已含完整上游树，跳过重复解压：${EXTRACT_ROOT}"
else
  STAGE="$(mktemp -d "${TMPDIR:-/tmp}/fclce-amethyst.XXXXXX")"
  trap 'rm -rf "$STAGE"' EXIT
  tar -xzf "$ARCHIVE_PATH" -C "$STAGE" --strip-components=1
  mkdir -p "$EXTRACT_ROOT"
  # 仅拷贝按需清单，不拷贝 82 MB 全量资源/Frameworks。
  KEEP_FILES=(
    "LICENSE"
    "README.md"
    "Makefile"
    "JavaApp/Makefile"
    "Natives/utils.h"
    "Natives/utils.m"
    "Natives/environ.h"
    "Natives/config.h.in"
    "Natives/glfw_keycodes.h"
    "Natives/JavaLauncher.h"
    "Natives/JavaLauncher.m"
    "Natives/SurfaceViewController.h"
    "Natives/ios_uikit_bridge.h"
    "Natives/ios_uikit_bridge.m"
    "Natives/egl_bridge.m"
    "Natives/input_bridge_v3.m"
    "Natives/main_hook.m"
    "Natives/main.m"
    "Natives/dyld_bypass_validation.m"
    "Natives/dyld_patch_platform.m"
    "Natives/ctxbridges/bridge_tbl.h"
    "Natives/ctxbridges/gl_bridge.h"
    "Natives/ctxbridges/gl_bridge.m"
    "Natives/ctxbridges/osm_bridge.h"
    "Natives/ctxbridges/osm_bridge.m"
    "Natives/ctxbridges/osmesa_internal.h"
    "Natives/awt_xawt/empty.m"
    "Natives/awt_xawt/xawt_fake.m"
    "Natives/external/mesa/EGL/egl.h"
    "Natives/external/mesa/EGL/eglext.h"
    "Natives/external/mesa/EGL/eglext_angle.h"
    "Natives/external/mesa/EGL/eglplatform.h"
    "Natives/external/mesa/KHR/khrplatform.h"
    "Natives/external/mesa/GL/gl.h"
    "Natives/external/mesa/GL/osmesa.h"
    "Natives/external/gl4es/tinygl4angle.c"
    "Natives/external/gl4es/string_utils.c"
    "Natives/external/gl4es/string_utils.h"
    "Natives/external/mach/mach_excServer.c"
    "Natives/external/mach/mach_excServer.h"
  )
  for rel in "${KEEP_FILES[@]}"; do
    if [ -f "$STAGE/$rel" ]; then
      mkdir -p "$EXTRACT_ROOT/$(dirname "$rel")"
      cp "$STAGE/$rel" "$EXTRACT_ROOT/$rel"
    else
      echo "警告：归档缺少上游文件 $rel（继续，不伪造存在）"
    fi
  done
  # R3 Java 源码全部按需抽取（.java 与 patchjna_agent.txt）。
  (cd "$STAGE" && find JavaApp/src -type f \( -name '*.java' -o -name 'patchjna_agent.txt' \) -print0) |
    while IFS= read -r -d '' rel; do
      mkdir -p "$EXTRACT_ROOT/$(dirname "$rel")"
      cp "$STAGE/$rel" "$EXTRACT_ROOT/$rel"
    done
  # R3/T04：build-java-bridge.sh 需要 JavaApp/libs 下 lwjgl / others / caciocavallo* jars。
  (cd "$STAGE" && find JavaApp/libs -type f -name '*.jar' -print0) |
    while IFS= read -r -d '' rel; do
      mkdir -p "$EXTRACT_ROOT/$(dirname "$rel")"
      cp "$STAGE/$rel" "$EXTRACT_ROOT/$rel"
    done
  echo "已按需抽取 ${#KEEP_FILES[@]} 项原生/许可文件 + Java 源码与依赖 jar 到 ${EXTRACT_ROOT}"
fi

# 3) 校验 GPL-3.0 LICENSE 大小并落盘到 IPA 许可目录。
LICENSE_SRC="$EXTRACT_ROOT/LICENSE"
if [ ! -f "$LICENSE_SRC" ]; then
  echo "错误：缺少上游 LICENSE：$LICENSE_SRC"
  exit 1
fi
LICENSE_BYTES="$(file_size "$LICENSE_SRC")"
if [ "$LICENSE_BYTES" -ne "$EXPECTED_LICENSE_BYTES" ]; then
  echo "错误：Amethyst LICENSE 大小 ${LICENSE_BYTES} != ${EXPECTED_LICENSE_BYTES}"
  exit 1
fi
mkdir -p "$(dirname "$LICENSE_DEST")"
cp "$LICENSE_SRC" "$LICENSE_DEST"
echo "OK  GPL-3.0 LICENSE（${LICENSE_BYTES} 字节）-> ${LICENSE_DEST}"

# 4) 关键上游文件存在性与来源清单核对（不静默通过）。
for required in \
  "Natives/utils.h" \
  "Natives/environ.h" \
  "Natives/glfw_keycodes.h" \
  "Natives/ctxbridges/bridge_tbl.h" \
  "Natives/ctxbridges/gl_bridge.h" \
  "Natives/external/mesa/EGL/eglext_angle.h" \
  "Natives/external/mesa/KHR/khrplatform.h" \
  "Natives/egl_bridge.m" \
  "Natives/ctxbridges/gl_bridge.m" \
  "Natives/input_bridge_v3.m" \
  "JavaApp/src/lwjgl/org/lwjgl/glfw/GLFW.java" \
  "JavaApp/src/launcher/net/kdt/pojavlaunch/PojavLauncher.java"; do
  if [ ! -f "$EXTRACT_ROOT/$required" ]; then
    echo "错误：缺少必需上游文件 $required"
    exit 1
  fi
done
echo "OK  必需上游原生/Java 文件齐全；未真机验证，本版仍不能进游戏"
