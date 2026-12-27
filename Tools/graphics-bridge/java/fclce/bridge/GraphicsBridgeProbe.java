package fclce.bridge;

/**
 * FCL-CE 图形桥自检主类（原创，仅使用 Java 8 API；v0.3.6 R2.2）。
 *
 * 由 JLI_Launch 以最小主类方式启动（见 Runtime/JliLauncher.swift 的 graphicsBridge 模式）：
 * 1) 解析唯一程序参数 {@code --runtime-root=<Runtime 目录>}；
 * 2) System.load 加载第一方 JNI 桥 {@code <root>/bridge/libfclcebridge.dylib}；
 * 3) 依次调用 7 库 dlopen/符号探测、MetalANGLE EGL 初始化探测、JVM 内 native→Java 输入回环自检；
 * 4) 三条结果逐行打印，全绿才打印 FCLCE_GRAPHICS_BRIDGE_OK，否则打印 FCLCE_GRAPHICS_BRIDGE_FAIL；
 * 5) 结论打印后调用 {@code NativeBridge.nativeShutdown()} 清空 C 侧状态（此时 JVM 仍存活）——因为
 *    OpenJDK launcher 在 main 返回后会立即 DestroyJavaVM，之后不应再对旧 JavaVM 调 JNI。
 *
 * 诚实边界：本自检只证明「库能被 dlopen、符号能解析、EGL 能被初始化到探测级别、事件能在 JVM 内
 * native→Java 回环」；**Swift 侧向 JVM 推送输入在本轮不可达**（JLI 返回前 JVM 已销毁，常驻 JVM 后
 * 即 R2.3 再接通）。不创建游戏表面/GL 上下文、不绑定 UIView/CAMetalLayer、不注入游戏，未真机验证，
 * 本版仍不能进游戏。全程不调用 System.exit，失败也不改写退出码。
 */
public final class GraphicsBridgeProbe {
    private static final String BRIDGE_FAIL = "FCLCE_GRAPHICS_BRIDGE_FAIL";
    private static final String BRIDGE_OK = "FCLCE_GRAPHICS_BRIDGE_OK";
    private static final String ARGUMENT_PREFIX = "--runtime-root=";

    private GraphicsBridgeProbe() {
        // 工具类不可实例化
    }

    public static void main(String[] args) {
        String runtimeRoot = parseRuntimeRoot(args);
        if (runtimeRoot == null) {
            System.out.println(BRIDGE_FAIL + " reason=missing_runtime_root");
            return;
        }

        String bridgePath = runtimeRoot + "/bridge/libfclcebridge.dylib";
        try {
            System.load(bridgePath);
        } catch (Throwable error) {
            System.out.println(BRIDGE_FAIL + " stage=load_bridge error=" + singleLine(String.valueOf(error)));
            return;
        }

        String graphics;
        String egl;
        String input;
        try {
            graphics = callGraphicsProbe(runtimeRoot);
            egl = callEglProbe(runtimeRoot);
            input = callInputSelfTest();
        } catch (Throwable error) {
            // 探针阶段抛出的任何 Throwable 都如实打印（不打印栈），随后仍会执行 finally 里的 shutdown。
            System.out.println(BRIDGE_FAIL + " stage=probe error=" + singleLine(String.valueOf(error)));
            shutdownBridge();
            return;
        }

        System.out.println("FCLCE_GRAPHICS_PROBE " + singleLine(graphics));
        System.out.println("FCLCE_EGL_PROBE " + singleLine(egl));
        System.out.println("FCLCE_INPUT_PROBE " + singleLine(input));

        boolean graphicsReady = graphics.contains("gl4es=loaded")
                && graphics.contains("metalangle_egl=loaded")
                && graphics.contains("metalangle_gles=loaded");
        boolean eglReady = egl.startsWith("egl=ok");
        boolean inputReady = input.startsWith("inputSelfTest=ok");

        if (graphicsReady && eglReady && inputReady) {
            System.out.println(BRIDGE_OK + " primary=gl4es+metalangle egl=ok input=ok");
        } else {
            System.out.println(BRIDGE_FAIL + " stage=probe");
        }

        // 已打印结论之后才清空 C 侧状态：shutdown 异常不得覆盖上面的 OK/FAIL，也不改退出码。
        shutdownBridge();
    }

    /**
     * 在 main 返回前清空 C 侧状态（JavaVM 指针 + InputSink 全局引用），避免 OpenJDK launcher
     * 在 main 返回后 DestroyJavaVM 造成「对已销毁 JavaVM 调 JNI」。
     * 失败只打印一行 FAIL（不改退出码、不抛异常），不影响已打印的自检结论。
     */
    private static void shutdownBridge() {
        try {
            NativeBridge.nativeShutdown();
        } catch (Throwable error) {
            System.out.println(BRIDGE_FAIL + " stage=shutdown error=" + singleLine(String.valueOf(error)));
        }
    }

    /** 解析唯一程序参数 {@code --runtime-root=<目录>}；缺失或为空返回 null（不抛异常、不退出进程）。 */
    private static String parseRuntimeRoot(String[] args) {
        if (args == null) {
            return null;
        }
        for (int index = 0; index < args.length; index++) {
            String argument = args[index];
            if (argument == null || !argument.startsWith(ARGUMENT_PREFIX)) {
                continue;
            }
            String value = argument.substring(ARGUMENT_PREFIX.length()).trim();
            if (!value.isEmpty()) {
                return value;
            }
        }
        return null;
    }

    private static String callGraphicsProbe(String runtimeRoot) {
        try {
            String value = NativeBridge.nativeGraphicsProbe(runtimeRoot);
            return value == null ? "probe=fail internal_error" : value;
        } catch (Throwable error) {
            return "probe=fail internal_error " + singleLine(String.valueOf(error));
        }
    }

    private static String callEglProbe(String runtimeRoot) {
        try {
            String value = NativeBridge.nativeEglProbe(runtimeRoot);
            return value == null ? "egl=fail internal_error" : value;
        } catch (Throwable error) {
            return "egl=fail internal_error " + singleLine(String.valueOf(error));
        }
    }

    private static String callInputSelfTest() {
        try {
            String value = NativeBridge.nativeInputSelfTest();
            return value == null ? "inputSelfTest=fail code=-1" : value;
        } catch (Throwable error) {
            return "inputSelfTest=fail code=-1 " + singleLine(String.valueOf(error));
        }
    }

    /** 单行化：把换行/回车替换为 " | "，便于在单行日志里保留信息。 */
    private static String singleLine(String value) {
        if (value == null) {
            return "null";
        }
        return value.replace("\r\n", " | ").replace("\n", " | ").replace("\r", " | ");
    }
}
