#!/bin/bash
# JDK 8 编译 patched org.lwjgl.glfw.GLFW / CallbackBridge 与 net.kdt.pojavlaunch.PojavLauncher（v0.3.7 R3 / T04）。
#
# 用法：
#   bash Tools/native-bridge/scripts/build-java-bridge.sh [JavaApp-dir] [bridge-output-dir]
#   默认：native-bridge/amethyst/JavaApp  runtime-build/runtime/bridge
#
# 依赖：CI 通过 actions/setup-java@v5（Zulu 8，macOS arm64 可用；Temurin 无 arm64 JDK 8）设置 JAVA_HOME，使用
#   javac -source 8 -target 8 -XDignore.symbol.file（class major 52，不用 --release 8，
#   因为 PojavLauncher.java 引用 sun.font.FontUtilities / com.apple.eawt.Application）。
#
# 产出（落入 FCL-CE.app/Runtime/bridge/）：
#   fclce-pojav-glfw.jar      patched GLFW + CallbackBridge（libs/lwjgl/*.jar 解包后覆盖）
#   fclce-pojav-launcher.jar  主类 net.kdt.pojavlaunch.PojavLauncher + gson/jsr305/arc_dns_injector
#   patchjna_agent.jar        -javaagent 补丁（Platform.class.patch）
#   libawt_xawt.dylib         xawt_fake.m 编译的 Caciocavallo AWT 原生桩（@rpath/libawt_xawt.dylib）
#   libs_caciocavallo/*.jar    Java 8 -Xbootclasspath/p
#   libs_caciocavallo17/*.jar  Java 17+ -Xbootclasspath/a
#
# 第一方 R3 补丁（在 staging 源码副本上执行，绝不改写上游归档）：
#   1) CallbackBridge.java：nativeClipboard (ILjava/lang/String;)Ljava/lang/String;、
#      nativeSetGrabbing (ZFF)V、nativeIsGrabbing ()Z，与 C 侧 JNIEXPORT 严格一致；
#      同步调整 GLFW.java 的调用点（原 byte[]/jboolean 单参数签名会 UnsatisfiedLinkError）。
#   2) MinecraftAccount.java：移除 AmethystAccountJNI 的 System.loadLibrary 与
#      getAccessTokenFromKeychain 原生调用（本项目不携带该 dylib，静态块会导致 ClassNotFound）。
#   3) UIKit.java 与 GLFW.java 静态块：System.load("$BUNDLE_PATH/AngelAuraAmethyst")
#      改为 System.loadLibrary("fclceamethyst")，由 Swift NativeSurfaceRegistry 已
#      RTLD_GLOBAL 加载的桥提供，避免 0600 日志打印 UnsatisfiedLinkError 栈回溯。
#
# 注意 macOS bash 3.2：${VAR}中文；set -euo pipefail 下避免 `xx | grep -q`，
# 一律先重定向到文件再 grep。诚实边界：未真机验证，本版仍不能进游戏。

set -euo pipefail

JAVA_APP="${1:-native-bridge/amethyst/JavaApp}"
OUT="${2:-runtime-build/runtime/bridge}"
BUILD_DIR="build/java-bridge"
FCLCE_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"

echo "=== 编译 patched Java 启动器与 GLFW（R3 / T04） ==="
echo "JavaApp: ${JAVA_APP}"
echo "输出目录: ${OUT}"

if [ ! -d "$JAVA_APP/src" ] || [ ! -d "$JAVA_APP/libs" ]; then
  echo "错误：缺少 $JAVA_APP/src 或 $JAVA_APP/libs（请先运行 fetch-amethyst.sh）"
  exit 1
fi

# P0（run 52967850743）：统一把路径规范化为绝对路径再进入后续流程。
# 根因：unpack_jars 会在 `(cd "$dest" && ...)` 子 shell 内解包，若 JAVA_APP 等仍是相对路径
# （如 native-bridge/amethyst/JavaApp），cd 之后相对路径全部失效。这里先确认目录存在再 cd，
# 保证 set -euo pipefail 下安全；OUT/BUILD_DIR 先建目录再取绝对路径。
if [ ! -d "$JAVA_APP" ]; then
  echo "错误：找不到 JavaApp 目录：$JAVA_APP（请先运行 fetch-amethyst.sh）"
  exit 1
fi
JAVA_APP="$(cd "$JAVA_APP" && pwd)"
FCLCE_ROOT="$(cd "$FCLCE_ROOT" && pwd)"
mkdir -p "$OUT" "$BUILD_DIR"
OUT="$(cd "$OUT" && pwd)"
BUILD_DIR="$(cd "$BUILD_DIR" && pwd)"
echo "JavaApp 绝对路径: ${JAVA_APP}"
echo "输出绝对路径: ${OUT}"

JAVAC="${JAVA_HOME:+$JAVA_HOME/bin/}javac"
JAR="${JAVA_HOME:+$JAVA_HOME/bin/}jar"
JAVAP="${JAVA_HOME:+$JAVA_HOME/bin/}javap"
if ! command -v "$JAVAC" >/dev/null 2>&1; then
  echo "错误：找不到 ${JAVAC}；CI 需 actions/setup-java@v5 安装 Zulu 8"
  exit 1
fi
JAVAC_VERSION_OUTPUT="$("$JAVAC" -version 2>&1)"
echo "编译器：${JAVAC_VERSION_OUTPUT}"
# 稳健提取纯版本号（`javac -version` 输出带 `javac ` 前缀，如 `javac 1.8.0_514`）。
# 注意 macOS bash 3.2 + set -euo pipefail：一律先拿到变量再做 sed，不写 `| grep -q`。
JAVAC_VERSION="$(printf '%s\n' "$JAVAC_VERSION_OUTPUT" | sed -n 's/.*javac[[:space:]][[:space:]]*\([0-9][0-9._]*\).*/\1/p' | tail -n 1)"
if [ -z "$JAVAC_VERSION" ]; then
  # 万一输出格式异常（无 `javac ` 前缀），退回原始输出，仍会走非 JDK 8 分支并打印实测值。
  JAVAC_VERSION="$JAVAC_VERSION_OUTPUT"
fi
echo "编译器版本号：${JAVAC_VERSION}"
case "$JAVAC_VERSION" in
  1.8.0*) ;;
  *)
    if [ "${FCLCE_ALLOW_NON_JDK8:-0}" != "1" ]; then
      echo "错误：需要 JDK 8（javac 1.8.0_*）以保证 sun.font/com.apple.eawt 内部 API 可用；实测 ${JAVAC_VERSION_OUTPUT}"
      echo "      CI 使用 actions/setup-java@v5 distribution=zulu java-version=8"
      exit 1
    fi
    echo "警告：FCLCE_ALLOW_NON_JDK8=1，仅用于本地纯 JVM 文件级验证，不能代表 CI Zulu 8 编译结果"
    ;;
esac

STAGE="$BUILD_DIR/src"
CLASSES="$BUILD_DIR/classes"
rm -rf "$STAGE" "$CLASSES"
mkdir -p "$STAGE" "$CLASSES" "$OUT" "$BUILD_DIR"
cp -R "$JAVA_APP/src/." "$STAGE/"

# v0.3.8 R4 P1-1：log4j RCE 补丁配置（Java 端 Tools.DIR_BUNDLE 读 BUNDLE_PATH → app 根）。
# 源文件已随仓库提交在 Tools/native-bridge/resources/，此处拷入 $OUT（打包阶段再拷到 .app 根）。
for l4j in log4j-rce-patch-1.12.xml log4j-rce-patch-1.7.xml; do
  L4J_SRC="$FCLCE_ROOT/Tools/native-bridge/resources/$l4j"
  if [ ! -f "$L4J_SRC" ]; then
    echo "错误：缺少 $L4J_SRC"
    exit 1
  fi
  cp "$L4J_SRC" "$OUT/$l4j"
done

# 第一方 R3 源码补丁（幂等校验：找不到精确锚点即失败，绝不静默跳过）。
python3 - "$STAGE" "$FCLCE_ROOT/Tools/native-bridge/java/fclce/launch/FclLaunchConfig.java" <<'PY'
import os, sys

stage, fclce_config = sys.argv[1], sys.argv[2]

def patch(rel_path, old, new):
    path = os.path.join(stage, rel_path)
    with open(path, "r", encoding="utf-8") as fh:
        text = fh.read()
    if old not in text:
        raise SystemExit("错误：补丁锚点缺失 %s: %r" % (rel_path, old[:80]))
    if new in text:
        return
    text = text.replace(old, new, 1)
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text)

# 1) CallbackBridge.java 与 C 侧 JNIEXPORT 签名对齐（§3.4.1 C）。
patch(
    "lwjgl/org/lwjgl/glfw/CallbackBridge.java",
    "    public static native String nativeClipboard(int action, byte[] copy);\n"
    "    public static native void nativeSetGrabbing(boolean grab);",
    "    public static native String nativeClipboard(int action, String copy);\n"
    "    public static native void nativeSetGrabbing(boolean grab, float xset, float yset);\n"
    "    public static native boolean nativeIsGrabbing();",
)
patch(
    "lwjgl/org/lwjgl/glfw/GLFW.java",
    "                    CallbackBridge.nativeSetGrabbing(true);",
    "                    CallbackBridge.nativeSetGrabbing(true, 0f, 0f);",
)
patch(
    "lwjgl/org/lwjgl/glfw/GLFW.java",
    "                default: CallbackBridge.nativeSetGrabbing(false);",
    "                default: CallbackBridge.nativeSetGrabbing(false, 0f, 0f);",
)
patch(
    "lwjgl/org/lwjgl/glfw/GLFW.java",
    "        byte[] arr = new byte[string.remaining()];\n"
    "        string.get(arr);\n"
    "        CallbackBridge.nativeClipboard(CallbackBridge.CLIPBOARD_COPY, arr);",
    "        CallbackBridge.nativeClipboard(CallbackBridge.CLIPBOARD_COPY, memUTF8Safe(string));",
)

# 2) MinecraftAccount.java：移除 AmethystAccountJNI 依赖（本项目不携带该 dylib）。
patch(
    "launcher/net/kdt/pojavlaunch/value/MinecraftAccount.java",
    "        // Read access token from keychain\n"
    "        if (account.xuid != null) {\n"
    "            account.accessToken = getAccessTokenFromKeychain(account.xuid);\n"
    "        }",
    "        // FCL-CE R3：令牌由 Swift 以 0600 账户文件注入，不调用 AmethystAccountJNI。",
)
patch(
    "launcher/net/kdt/pojavlaunch/value/MinecraftAccount.java",
    "    static {\n"
    "        System.loadLibrary(\"AmethystAccountJNI\");\n"
    "    }\n"
    "    public static native String getAccessTokenFromKeychain(String xuid);",
    "    // FCL-CE R3：移除 AmethystAccountJNI 静态加载与 keychain 原生方法。",
)

# 3) UIKit.java：改为加载第一方 libfclceamethyst.dylib。
patch(
    "launcher/net/kdt/pojavlaunch/uikit/UIKit.java",
    "    static {\n"
    "        System.load(System.getenv(\"BUNDLE_PATH\") + \"/AngelAuraAmethyst\");\n"
    "    }",
    "    static {\n"
    "        // FCL-CE R3：由 Swift NativeSurfaceRegistry dlopen(RTLD_GLOBAL) 预加载；\n"
    "        // 此处仅按 java.library.path 中的 Runtime/bridge 解析同名库。\n"
    "        try { System.loadLibrary(\"fclceamethyst\"); } catch (UnsatisfiedLinkError ignored) {}\n"
    "    }",
)
patch(
    "lwjgl/org/lwjgl/glfw/GLFW.java",
    "            System.load(System.getenv(\"BUNDLE_PATH\") + \"/AngelAuraAmethyst\");",
    "            System.loadLibrary(\"fclceamethyst\");",
)

# 5) P2-1（v0.3.8 R4）：Tools.preProcessLibraries 不再把 net.java.dev.jna:jna / org.ow2.asm:asm-all
# 硬编码改写为 5.13.0 / 5.0.4 —— .minecraft 里若没有 5.13.0 jar，classpath 该项失效导致 JNA 缺失。
# 改为保留原版本（保持 classpath 与版本 json 一致）。
patch(
    "launcher/net/kdt/pojavlaunch/Tools.java",
    '            String[] version = libItem.name.split(":")[2].split("\\\\.");\n            if (libItem.name.startsWith("net.java.dev.jna:jna:")) {\n                // Special handling for LabyMod 1.8.9 and Forge 1.12.2(?)\n                // we have libjnidispatch 5.13.0 in Frameworks directory\n                if (Integer.parseInt(version[0]) >= 5 && Integer.parseInt(version[1]) >= 13) continue;\n                //System.out.println("Library " + libItem.name + " has been changed to version 5.13.0");\n                \ncreateLibraryInfo(libItem);\n                libItem.name = "net.java.dev.jna:jna:5.13.0";\n                libItem.downloads.artifact.path = "net/java/dev/jna/jna/5.13.0/jna-5.13.0.jar";\n                libItem.downloads.artifact.url = "https://libraries.minecraft.net/net/java/dev/jna/jna/5.13.0/jna-5.13.0.jar";\n            } else if (libItem.name.startsWith("org.ow2.asm:asm-all:")) {\n                if(Integer.parseInt(version[0]) >= 5) continue;\n                //System.out.println("Library " + libItem.name + " has been changed to version 5.0.4");\n                createLibraryInfo(libItem);\n                libItem.name = "org.ow2.asm:asm-all:5.0.4";\n                libItem.url = null;\n                libItem.downloads.artifact.path = "org/ow2/asm/asm-all/5.0.4/asm-all-5.0.4.jar";\n                libItem.downloads.artifact.sha1 = "e6244859997b3d4237a552669279780876228909";\n                libItem.downloads.artifact.url = "https://repo1.maven.org/maven2/org/ow2/asm/asm-all/5.0.4/asm-all-5.0.4.jar";\n            }\n',
    '            // FCL-CE P2-1：不再硬编码改写 jna / asm-all 版本（保持 .minecraft 实际依赖与 classpath 原样）。\n',
)

# 4) 放置第一方 FclLaunchConfig.java。
target = os.path.join(stage, "fclce", "launch")
os.makedirs(target, exist_ok=True)
with open(fclce_config, "r", encoding="utf-8") as fh:
    config_src = fh.read()
with open(os.path.join(target, "FclLaunchConfig.java"), "w", encoding="utf-8") as fh:
    fh.write(config_src)
PY

# 汇总全部依赖 jar 到编译 classpath（与 JavaApp/Makefile 的 JCFLAGS 对齐）。
CLASSPATH=""
for jar in "$JAVA_APP"/libs/*/*.jar; do
  if [ -f "$jar" ]; then
    CLASSPATH="${CLASSPATH}${CLASSPATH:+:}${jar}"
  fi
done
# 本地纯 JVM 校验可选追加 classpath（例如 JDK 20 上模拟 macOS JDK 8 的 com.apple.eawt stub）；
# CI Zulu 8 无需设置，且该 stub 绝不进入任何产物 jar。
if [ -n "${FCLCE_EXTRA_CLASSPATH:-}" ]; then
  CLASSPATH="${CLASSPATH}:${FCLCE_EXTRA_CLASSPATH}"
fi
if [ -z "$CLASSPATH" ]; then
  echo "错误：JavaApp/libs 下未找到任何 jar"
  exit 1
fi

find "$STAGE" -type f -name '*.java' | sort > "$BUILD_DIR/sources.txt"
echo "编译 $(wc -l < "$BUILD_DIR/sources.txt" | tr -d ' ') 个 Java 源文件…"
"$JAVAC" -source 8 -target 8 -XDignore.symbol.file -Xlint:-options \
  -cp "$CLASSPATH" -d "$CLASSES" @"$BUILD_DIR/sources.txt"

# 检查无空 class、全部 class major 52。
EMPTY_CLASSES="$(find "$CLASSES" -type f -name '*.class' -size 0 -print)"
if [ -n "$EMPTY_CLASSES" ]; then
  echo "错误：发现空 class 文件：${EMPTY_CLASSES}"
  exit 1
fi
"$JAVAP" -verbose -cp "$CLASSES" org.lwjgl.glfw.GLFW > "$BUILD_DIR/glfw_verbose.txt"
"$JAVAP" -verbose -cp "$CLASSES" net.kdt.pojavlaunch.PojavLauncher > "$BUILD_DIR/launcher_verbose.txt"
"$JAVAP" -verbose -cp "$CLASSES" org.lwjgl.glfw.CallbackBridge > "$BUILD_DIR/callback_verbose.txt"
for verbose in "$BUILD_DIR/glfw_verbose.txt" "$BUILD_DIR/launcher_verbose.txt" "$BUILD_DIR/callback_verbose.txt"; do
  if ! grep -q "major version: 52" "$verbose"; then
    echo "错误：${verbose} 不是 class major 52（JDK 8）"
    grep "major version" "$verbose" || true
    exit 1
  fi
done
BAD_MAJOR="$(find "$CLASSES" -type f -name '*.class' -print0 |
  xargs -0 -n 1 "$JAVAP" -verbose 2>/dev/null |
  grep -c 'major version: 5[3-9]\|major version: 6[0-9]' || true)"
if [ "$BAD_MAJOR" != "0" ]; then
  echo "错误：存在 ${BAD_MAJOR} 个非 major 52 的 class 文件"
  exit 1
fi
echo "OK  无空 class，全部 class major version 52"

# JNI 描述符契约自检（与 Tools/native-bridge/src/fclce_input_bridge_v3.m 严格一致）。
"$JAVAP" -s -p -cp "$CLASSES" org.lwjgl.glfw.CallbackBridge > "$BUILD_DIR/callback_signatures.txt"
for sig in \
  "public static native java.lang.String nativeClipboard(int, java.lang.String);" \
  "    descriptor: (ILjava/lang/String;)Ljava/lang/String;" \
  "public static native void nativeSetGrabbing(boolean, float, float);" \
  "    descriptor: (ZFF)V" \
  "public static native boolean nativeIsGrabbing();" \
  "    descriptor: ()Z"; do
  if ! grep -Fq "$sig" "$BUILD_DIR/callback_signatures.txt"; then
    echo "错误：CallbackBridge JNI 描述符缺失：$sig"
    cat "$BUILD_DIR/callback_signatures.txt"
    exit 1
  fi
done
"$JAVAP" -s -p -cp "$CLASSES" org.lwjgl.glfw.GLFW > "$BUILD_DIR/glfw_signatures.txt"
for sig in \
  "nglfwSetKeyCallback" "nglfwSetCharCallback" "nglfwSetMouseButtonCallback" \
  "nglfwSetCursorPosCallback" "nglfwSetScrollCallback" "nglfwSetFramebufferSizeCallback" \
  "nglfwGetCursorPos" "nglfwGetCursorPosA" "glfwSetCursorPos"; do
  if ! grep -Fq "$sig" "$BUILD_DIR/glfw_signatures.txt"; then
    echo "错误：patched GLFW 缺少 native 方法 $sig"
    exit 1
  fi
done
echo "OK  CallbackBridge / GLFW JNI 描述符与 C 侧契约一致"

# P3-1：patched GLFW.Functions 的 10 个 pojav* 符号必须能在 C 侧找到定义
# （RegisterNatives 对未声明的 pojav* 会静默跳过，实际靠 RTLD_DEFAULT dlsym 解析）。
"$JAVAP" -c -p -cp "$CLASSES" 'org.lwjgl.glfw.GLFW$Functions' > "$BUILD_DIR/glfw_bytecode.txt"
for sym in pojavInit pojavCreateContext pojavGetCurrentContext pojavMakeCurrent \
           pojavTerminate pojavSetWindowHint pojavSwapBuffers pojavSwapInterval \
           pojavPumpEvents pojavRewindEvents; do
  if ! grep -Fq "// String ${sym}" "$BUILD_DIR/glfw_bytecode.txt"; then
    echo "错误：patched GLFW.Functions 缺少 pojav* 符号引用 ${sym}"
    exit 1
  fi
  if ! grep -Eq "^[[:space:]]*[A-Za-z_][A-Za-z0-9_ *]*\b${sym}\(" \
       "$FCLCE_ROOT/Tools/native-bridge/src/fclce_egl_bridge.m" \
       "$FCLCE_ROOT/Tools/native-bridge/src/fclce_input_bridge_v3.m"; then
    echo "错误：C 侧缺少 pojav* 定义 ${sym}"
    exit 1
  fi
done
echo "OK  patched GLFW.Functions 的 10 个 pojav* 符号与 C 侧定义一一对应"

# 解包 jar 的公共函数（去掉 META-INF，避免多 jar manifest 冲突）。
# 注意：`cd "$dest"` 会改变工作目录，因此每个 jar 先转成绝对路径再解包；
# 缺失 jar 显式报错退出（绝不静默 continue，避免「jar 不存在」被藏起来）。
unpack_jars() {
  local dest="$1"
  shift
  local j abs
  mkdir -p "$dest"
  for j in "$@"; do
    if [ ! -f "$j" ]; then
      echo "错误：缺少 jar：${j}（解包目标：${dest}）"
      exit 1
    fi
    case "$j" in
      /*) abs="$j" ;;
      *) abs="$(cd "$(dirname "$j")" && pwd)/$(basename "$j")" ;;
    esac
    (cd "$dest" && "$JAR" -xf "$abs")
  done
  rm -rf "$dest/META-INF"
}

# 1) fclce-pojav-glfw.jar：libs/lwjgl/*.jar 解包 + patched GLFW/CallbackBridge 覆盖。
# 先收集 glob 匹配（bash 默认把未匹配 glob 当字面量传入，需显式检查至少有一个 jar）。
GLFW_JAR_STAGE="$BUILD_DIR/glfw_jar"
rm -rf "$GLFW_JAR_STAGE"
LWJGL_JARS=()
for lwjgl_jar in "$JAVA_APP"/libs/lwjgl/*.jar; do
  if [ -f "$lwjgl_jar" ]; then
    LWJGL_JARS+=("$lwjgl_jar")
  fi
done
if [ "${#LWJGL_JARS[@]}" -eq 0 ]; then
  echo "错误：$JAVA_APP/libs/lwjgl/ 下未找到任何 jar（请先运行 fetch-amethyst.sh）"
  exit 1
fi
unpack_jars "$GLFW_JAR_STAGE" "${LWJGL_JARS[@]}" "$JAVA_APP/libs/others/jsr305.jar"
cp -R "$CLASSES/org/lwjgl/glfw" "$GLFW_JAR_STAGE/org/lwjgl/"
cp -R "$CLASSES/org/lwjgl/input" "$GLFW_JAR_STAGE/org/lwjgl/"
cp -R "$CLASSES/android" "$GLFW_JAR_STAGE/"
GLFW_JAR="$OUT/fclce-pojav-glfw.jar"
rm -f "$GLFW_JAR"
"$JAR" -cf "$GLFW_JAR" -C "$GLFW_JAR_STAGE" .

# 2) fclce-pojav-launcher.jar：patched launcher + gson/jsr305/arc_dns_injector + FclLaunchConfig。
LAUNCHER_JAR_STAGE="$BUILD_DIR/launcher_jar"
rm -rf "$LAUNCHER_JAR_STAGE"
unpack_jars "$LAUNCHER_JAR_STAGE" \
  "$JAVA_APP/libs/others/gson-2.13.1.jar" \
  "$JAVA_APP/libs/others/jsr305.jar" \
  "$JAVA_APP/libs/others/arc_dns_injector.jar"
mkdir -p "$LAUNCHER_JAR_STAGE/net/kdt" "$LAUNCHER_JAR_STAGE/com"
cp -R "$CLASSES/net/kdt/pojavlaunch" "$LAUNCHER_JAR_STAGE/net/kdt/"
cp -R "$CLASSES/com/mojang" "$LAUNCHER_JAR_STAGE/com/"
cp -R "$CLASSES/android" "$LAUNCHER_JAR_STAGE/"
cp -R "$CLASSES/fclce" "$LAUNCHER_JAR_STAGE/"
MANIFEST="$BUILD_DIR/launcher_manifest.txt"
printf 'Manifest-Version: 1.0\nMain-Class: net.kdt.pojavlaunch.PojavLauncher\nCreated-By: FCL-CE R3 build-java-bridge.sh\n\n' > "$MANIFEST"
LAUNCHER_JAR="$OUT/fclce-pojav-launcher.jar"
rm -f "$LAUNCHER_JAR"
"$JAR" -cfm "$LAUNCHER_JAR" "$MANIFEST" -C "$LAUNCHER_JAR_STAGE" .

# 3) patchjna_agent.jar：与 JavaApp/Makefile 一致，Platform.class 另存为 .patch。
AGENT_JAR_STAGE="$BUILD_DIR/agent_jar"
rm -rf "$AGENT_JAR_STAGE"
mkdir -p "$AGENT_JAR_STAGE/com/sun/jna"
cp -R "$CLASSES/net" "$AGENT_JAR_STAGE/"
cp "$CLASSES/com/sun/jna/Platform.class" "$AGENT_JAR_STAGE/com/sun/jna/Platform.class.patch"
AGENT_JAR="$OUT/patchjna_agent.jar"
rm -f "$AGENT_JAR"
"$JAR" -cfm "$AGENT_JAR" "$JAVA_APP/src/patchjna_agent.txt" -C "$AGENT_JAR_STAGE" .

# 4) Caciocavallo 依赖（Java 8 / 17+ 分别随包）。
rm -rf "$OUT/libs_caciocavallo" "$OUT/libs_caciocavallo17"
mkdir -p "$OUT/libs_caciocavallo" "$OUT/libs_caciocavallo17"
cp "$JAVA_APP"/libs/caciocavallo/*.jar "$OUT/libs_caciocavallo/"
cp "$JAVA_APP"/libs/caciocavallo17/*.jar "$OUT/libs_caciocavallo17/"

# 5) 产物内容与大小校验。
for entry in \
  "$GLFW_JAR|org/lwjgl/glfw/GLFW.class" \
  "$GLFW_JAR|org/lwjgl/glfw/CallbackBridge.class" \
  "$LAUNCHER_JAR|net/kdt/pojavlaunch/PojavLauncher.class" \
  "$LAUNCHER_JAR|net/kdt/pojavlaunch/PojavClassLoader.class" \
  "$LAUNCHER_JAR|net/kdt/pojavlaunch/value/MinecraftAccount.class" \
  "$LAUNCHER_JAR|fclce/launch/FclLaunchConfig.class" \
  "$LAUNCHER_JAR|com/google/gson/Gson.class" \
  "$LAUNCHER_JAR|git/artdeell/arcdns/ArcDNSInjectorAgent.class" \
  "$AGENT_JAR|net/kdt/patchjna/PatchJNAAgent.class" \
  "$AGENT_JAR|com/sun/jna/Platform.class.patch"; do
  jar_path="${entry%%|*}"
  class_rel="${entry##*|}"
  "$JAR" tf "$jar_path" > "$BUILD_DIR/jar_listing.txt"
  if ! grep -Fxq "$class_rel" "$BUILD_DIR/jar_listing.txt"; then
    echo "错误：${jar_path} 缺少 ${class_rel}"
    exit 1
  fi
  if [ ! -s "$jar_path" ]; then
    echo "错误：产物为空 ${jar_path}"
    exit 1
  fi
done

# 6) 输出 classpath 提示文件（供 CI 校验与启动参数参考）。
# P3：不把 CI runner 绝对路径写进包内，改用相对 bundle 根的提示路径。
cat > "$OUT/bridge-classpath.txt" <<EOF
Runtime/bridge/fclce-pojav-glfw.jar:Runtime/bridge/fclce-pojav-launcher.jar
EOF

file_size() {
  if stat -f%z "$1" >/dev/null 2>&1; then
    stat -f%z "$1"
  else
    stat -c%s "$1"
  fi
}
echo "OK  ${GLFW_JAR}（$(file_size "$GLFW_JAR") 字节）"
echo "OK  ${LAUNCHER_JAR}（$(file_size "$LAUNCHER_JAR") 字节）"
echo "OK  ${AGENT_JAR}（$(file_size "$AGENT_JAR") 字节）"

# 7) P2-1：编译 Caciocavallo AWT 原生桩 libawt_xawt.dylib（方案 §3.7）。
# 上游 Natives/awt_xawt/xawt_fake.m 经 JavaApp Makefile 编成 libawt_xawt.dylib 并拷入
# 4 套 JRE 的 lib/；此处产物落 Runtime/bridge/libawt_xawt.dylib，由 CI 拷入 JRE lib/。
if [ "${FCLCE_SKIP_AWT_DYLIB:-0}" = "1" ]; then
  echo "警告：FCLCE_SKIP_AWT_DYLIB=1，仅本地纯 JVM 校验跳过 iOS SDK 编译 libawt_xawt.dylib"
elif ! command -v xcrun >/dev/null 2>&1; then
  echo "错误：找不到 xcrun（需 macOS Xcode 编译 libawt_xawt.dylib）"
  exit 1
else
  if [ -f "$JAVA_APP/../Natives/awt_xawt/xawt_fake.m" ]; then
    AWT_SRC="$JAVA_APP/../Natives/awt_xawt/xawt_fake.m"
  else
    AWT_SRC="$FCLCE_ROOT/Tools/native-bridge/include/amethyst/awt_xawt/xawt_fake.m"
  fi
  AWT_STAGE="$BUILD_DIR/awt_xawt"
  rm -rf "$AWT_STAGE"
  mkdir -p "$AWT_STAGE"
  sed 's|#include "../jni.h"|#include <jni.h>|' "$AWT_SRC" > "$AWT_STAGE/xawt_fake.m"
  SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
  AWT_DYLIB="$OUT/libawt_xawt.dylib"
  xcrun --sdk iphoneos clang -target arm64-apple-ios15.0 -isysroot "$SDK" \
    -dynamiclib -Os -fobjc-arc \
    -install_name @rpath/libawt_xawt.dylib \
    -I "$FCLCE_ROOT/Tools/graphics-bridge/include" \
    -Wl,-rpath,@executable_path/Runtime/bridge \
    "$AWT_STAGE/xawt_fake.m" -o "$AWT_DYLIB"
  nm -gU "$AWT_DYLIB" > "$BUILD_DIR/awt_xawt_exports.txt"
  if ! grep -q "_Java_java_awt_AWTEvent_initIDs$" "$BUILD_DIR/awt_xawt_exports.txt"; then
    echo "错误：libawt_xawt.dylib 缺少 JNI 导出符号"
    exit 1
  fi
  echo "OK  ${AWT_DYLIB}（$(file_size "$AWT_DYLIB") 字节，arm64，含 xawt_fake JNI 桩）"
fi
echo "OK  Caciocavallo 依赖目录就绪；未真机验证，本版仍不能进游戏"
