/*
 * 移植自 Amethyst-iOS commit f98c413（GPL-3.0）Natives/JavaLauncher.m。
 *
 * 第一方改造（见 docs/NATIVE_BRIDGE_PORT_PLAN.md §3.2 A1 / §3.7）：
 *  - 保留 validateVirtualMemorySpace、init_loadDefaultEnv（LD_LIBRARY_PATH=""、
 *    LIBGL_NOINTOVLHACK=1、LIBGL_NORMALIZE=1、MESA_GL_VERSION_OVERRIDE=4.1、
 *    HACK_IGNORE_START_ON_FIRST_THREAD=1）、libjli 探测（Java 8 lib/jli/libjli.dylib
 *    vs 17+ lib/libjli.dylib）、14 参数 JLI_Launch、5 个 signal(..., SIG_DFL)、
 *    -XX:-UseCompressedClassPointers 与 -Dorg.lwjgl.opengl.libname 默认属性；
 *  - 删除 DeviceGetJITFlags / JIT26* / init_bypassDyldLibValidation / LiveContainer /
 *    PLProfiles / showDialog / init_loadCustomJvmFlags；
 *  - 改由 fclce_amethyst_prepare_jvm_env() 接收 Swift 传入的 javaHome / ameHome /
 *    gameDir / renderer / width / height，JVM 参数由 JliGameLauncher.swift 组装。
 *  - fclce_amethyst_launch_jvm() 阻塞调用 14 参数 JLI_Launch，绝不调用 nativeShutdown。
 * 未真机验证，本版仍不能进游戏。
 */
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <signal.h>
#import <sys/mman.h>
#import <unistd.h>

#include <dlfcn.h>

#include "fclce_amethyst_env.h"
#include "fclce_native_config.h"
#include "fclce_native_entry.h"

typedef jint (*fclce_JLI_Launch_func)(
    int argc, const char **argv,
    int jargc, const char **jargv,
    int appclassc, const char **appclassv,
    const char *fullversion, const char *dotversion,
    const char *pname, const char *lname,
    jboolean javaargs, jboolean cpwildcard, jboolean javaw, jint ergo
);

int fclce_validate_virtual_memory_space(int sizeMB) {
    if (sizeMB <= 0) {
        return 0;
    }
    size_t size = ((size_t)sizeMB) << 20;
    void *map = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (map == MAP_FAILED) {
        return 0;
    }
    if (munmap(map, size) != 0) {
        return 0;
    }
    return 1;
}

void fclce_load_default_env(void) {
    setenv("LD_LIBRARY_PATH", "", 1);
    setenv("LIBGL_NOINTOVLHACK", "1", 1);
    setenv("LIBGL_NORMALIZE", "1", 1);
    setenv("MESA_GL_VERSION_OVERRIDE", "4.1", 1);
    setenv("HACK_IGNORE_START_ON_FIRST_THREAD", "1", 1);
}

int fclce_amethyst_prepare_jvm_env(
    const char *javaHome,
    const char *ameHome,
    const char *gameDir,
    const char *renderer,
    int width,
    int height
) {
    if (!javaHome || !*javaHome || !ameHome || !*ameHome) {
        return 0;
    }
    fclce_load_default_env();
    setenv("JAVA_HOME", javaHome, 1);
    setenv("AME_HOME", ameHome, 1);
    if (gameDir && *gameDir) {
        setenv("GAME_DIR", gameDir, 1);
    }
    const char *effectiveRenderer = (renderer && *renderer) ? renderer : FCLCE_DEFAULT_RENDERER;
    setenv("RENDERER", effectiveRenderer, 1);
    JNI_LWJGL_changeRenderer(effectiveRenderer);
    char screenSize[64];
    snprintf(screenSize, sizeof(screenSize), "%dx%d", width > 0 ? width : 0, height > 0 ? height : 0);
    setenv("FCLCE_SURFACE_SIZE", screenSize, 1);
    fclce_hook_min_init();
    return 1;
}

int fclce_amethyst_launch_jvm(int argc, const char **argv) {
    if (argc < 2 || !argv) {
        return -3;
    }
    const char *javaHome = getenv("JAVA_HOME");
    if (!javaHome || !*javaHome) {
        return -3;
    }
    char libjli8[1024];
    char libjli11[1024];
    snprintf(libjli8, sizeof(libjli8), "%s/lib/jli/libjli.dylib", javaHome);
    snprintf(libjli11, sizeof(libjli11), "%s/lib/libjli.dylib", javaHome);
    const char *libjliPath = access(libjli8, R_OK) == 0 ? libjli8 : libjli11;
    void *libjli = dlopen(libjliPath, RTLD_NOW | RTLD_GLOBAL);
    if (!libjli) {
        fclce_log_msg("dlopen(libjli) 失败：%s（%s）", libjliPath, dlerror() ? dlerror() : "未知");
        return -1;
    }
    fclce_JLI_Launch_func launch = (fclce_JLI_Launch_func)dlsym(libjli, "JLI_Launch");
    if (!launch) {
        fclce_log_msg("dlsym(JLI_Launch) 失败：%s", libjliPath);
        return -2;
    }
    signal(SIGSEGV, SIG_DFL);
    signal(SIGPIPE, SIG_DFL);
    signal(SIGBUS, SIG_DFL);
    signal(SIGILL, SIG_DFL);
    signal(SIGFPE, SIG_DFL);

    /* 标准 OpenJDK 14 参数 ABI（与 JliLauncher.swift 的 JliSymbolTable 一致）。 */
    return (int)launch(
        argc, argv,
        0, NULL,
        0, NULL,
        "1.8.0-internal", "1.8",
        "java", "openjdk",
        JNI_FALSE, JNI_FALSE, JNI_FALSE, 0
    );
}
