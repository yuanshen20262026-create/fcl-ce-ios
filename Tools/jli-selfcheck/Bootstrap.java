package fclce;

/**
 * FCL-CE JLI 最小自检主类（原创，仅使用 Java 8 API）。
 *
 * 仅读取 java.version / java.home / java.vm.name 并打印一行带
 * FCLCE_BOOTSTRAP_OK 标记的输出，随后正常返回（不调用 System.exit）。
 * 该输出用于 JLI_Launch 启动链路是否真正进入 JVM 的诚实判定，
 * 不代表游戏启动、图形桥或输入桥已接通，也不代表真机已验证。
 */
public final class Bootstrap {
    private Bootstrap() {
        // 工具类不可实例化
    }

    public static void main(String[] args) {
        String javaVersion = System.getProperty("java.version", "unknown");
        String javaHome = System.getProperty("java.home", "unknown");
        String vmName = System.getProperty("java.vm.name", "unknown");
        System.out.println("FCLCE_BOOTSTRAP_OK java.version=" + sanitize(javaVersion)
                + " java.home=" + sanitize(javaHome)
                + " vm=" + sanitize(vmName));
    }

    private static String sanitize(String value) {
        if (value == null) {
            return "unknown";
        }
        String cleaned = value.replace('\n', ' ').replace('\r', ' ');
        cleaned = cleaned.trim();
        return cleaned.isEmpty() ? "unknown" : cleaned;
    }
}
