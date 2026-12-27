package fclce.bridge;

import java.util.Locale;

/**
 * 输入事件接收端（原创，仅使用 Java 8 API）。
 *
 * 只保存事件计数与最近一次事件的文本形式，供 JVM 内 native→Java 输入回环自检读取；
 * 不把事件注入任何游戏、不持有任何图形对象、不做 IO。
 *
 * kind 编码与 C 侧（fclce_bridge.h）一致：
 * 0=keyDown、1=keyUp、2=pointerDown、3=pointerMove、4=pointerUp、
 * 5=gamepadButton、6=gamepadAxis、7=gyroscope。
 */
public final class InputSink {
    private static int eventCount = 0;
    private static String lastEvent = "none";

    private InputSink() {
        // 工具类不可实例化
    }

    /** 接收一个事件：累加计数并更新最近事件描述（线程安全）。 */
    public static synchronized void onEvent(int kind, int code, float x, float y) {
        eventCount += 1;
        lastEvent = describe(kind, code, x, y);
    }

    /** 当前快照：形如 {@code count=4 last=keyUp(code=87)}。 */
    public static synchronized String snapshot() {
        return "count=" + eventCount + " last=" + lastEvent;
    }

    /** 复位计数与最近事件。 */
    public static synchronized void reset() {
        eventCount = 0;
        lastEvent = "none";
    }

    /** 把事件描述成稳定文本（固定 2 位小数，Locale.ROOT 避免本地化差异）。 */
    private static String describe(int kind, int code, float x, float y) {
        switch (kind) {
            case 0:
                return "keyDown(code=" + code + ")";
            case 1:
                return "keyUp(code=" + code + ")";
            case 2:
                return String.format(Locale.ROOT, "pointerDown(%.2f,%.2f)", x, y);
            case 3:
                return String.format(Locale.ROOT, "pointerMove(%.2f,%.2f)", x, y);
            case 4:
                return String.format(Locale.ROOT, "pointerUp(%.2f,%.2f)", x, y);
            case 5:
                return "gamepadButton(index=" + code + ",pressed=" + (x != 0.0f ? "true" : "false") + ")";
            case 6:
                return String.format(Locale.ROOT, "gamepadAxis(index=%d,%.2f,%.2f)", code, x, y);
            case 7:
                return String.format(Locale.ROOT, "gyroscope(x=%.2f,z=%.2f)", x, y);
            default:
                return "unknown(kind=" + kind + ",code=" + code + ")";
        }
    }
}
