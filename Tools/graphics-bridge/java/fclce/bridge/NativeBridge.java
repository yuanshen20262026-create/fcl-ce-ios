package fclce.bridge;

/**
 * FCL-CE 图形桥的 JNI 入口（原创，仅使用 Java 8 API）。
 *
 * 5 个 native 方法由第一方 JNI 桥 dylib（Runtime/bridge/libfclcebridge.dylib）实现；
 * GraphicsBridgeProbe 通过 System.load 加载该 dylib 后调用。
 *
 * 生命周期：本项目单进程只跑一次 JLI_Launch，OpenJDK launcher 在 main 返回后立即 DestroyJavaVM。
 * 因此 GraphicsBridgeProbe 在 main 返回前调用 {@link #nativeShutdown()} 清空 C 侧状态
 *（JavaVM 指针 + InputSink 全局引用），避免之后对已销毁的 JavaVM 调用 JNI 函数。
 *
 * 诚实边界：只做「库加载/符号探测、MetalANGLE EGL 初始化探测、JVM 内 native→Java 输入回环自检」，
 * 不创建游戏表面或 GL 上下文、不注入游戏；未真机验证，本版仍不能进游戏。
 */
public final class NativeBridge {
    private NativeBridge() {
        // 工具类不可实例化
    }

    /** 桥 API 版本（当前 1，与 fclce_bridge.h 的 FCLCE_BRIDGE_API_VERSION 一致）。 */
    public static native int nativeApiVersion();

    /** 7 库 dlopen/符号探测（单行结果，失败也用普通字符串返回，不抛异常）。 */
    public static native String nativeGraphicsProbe(String runtimeRoot);

    /** MetalANGLE EGL 初始化探测（单行结果）。 */
    public static native String nativeEglProbe(String runtimeRoot);

    /** JVM 内 native→Java 输入回环自检：reset → 推 4 个事件 → snapshot。 */
    public static native String nativeInputSelfTest();

    /**
     * 在 JVM 退出前清空 C 侧状态（JavaVM 指针 + InputSink 全局引用/方法 ID）。
     * 由 GraphicsBridgeProbe 在 main 返回前调用；调用后 fclce_bridge_input_ready() 恒为 0、
     * fclce_bridge_input_push() 返回 -1（不再对已销毁 JavaVM 调 GetEnv/AttachCurrentThread）。
     */
    public static native void nativeShutdown();
}
