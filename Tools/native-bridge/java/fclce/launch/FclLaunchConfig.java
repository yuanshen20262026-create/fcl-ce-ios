/*
 * Copyright (C) FCL-CE Contributors. GPL-3.0.
 * 第一方启动契约（v0.3.7 R3 / T04）：把 Swift LaunchService 与 Amethyst
 * net.kdt.pojavlaunch.PojavLauncher 之间的环境变量、argv 与账户文件约定固定为
 * 一份可被 JVM 侧读取的常量表，避免两套启动器语义漂移。
 *
 * 与 Tools.java 的对应关系（pinned Amethyst commit f98c413）：
 *   System.getenv("AME_HOME")  -> Tools.DIR_GAME_HOME / DIR_APP_DATA
 *   System.getenv("GAME_DIR")  -> Tools.DIR_GAME_NEW
 *   AME_HOME + "/accounts"     -> Tools.DIR_ACCOUNT_NEW
 *   PojavLauncher.main(args)   -> args[0]=username, args[1]=versionId
 *
 * 诚实边界：本文件仅为契约常量与纯函数校验；未真机验证，本版仍不能进游戏。
 */
package fclce.launch;

import java.io.File;

public final class FclLaunchConfig {
    /** 环境变量：Amethyst 应用数据根（等于 Swift Paths.applicationSupportRoot）。 */
    public static final String ENV_AME_HOME = "AME_HOME";
    /** 环境变量：Minecraft 游戏目录（等于 AME_HOME/.minecraft）。 */
    public static final String ENV_GAME_DIR = "GAME_DIR";
    /** 环境变量：App Bundle 路径（用于定位 Runtime/bridge）。 */
    public static final String ENV_BUNDLE_PATH = "BUNDLE_PATH";
    /** Java 系统属性：渲染后端动态库名（libgl4es_114.dylib）。 */
    public static final String PROP_LWJGL_LIBNAME = "org.lwjgl.opengl.libname";
    /** patched GLFW / CallbackBridge 的原生桥库名。 */
    public static final String BRIDGE_LIBRARY_NAME = "fclceamethyst";
    /** 主类：程序参数固定为 <username> <versionId>。 */
    public static final String MAIN_CLASS = "net.kdt.pojavlaunch.PojavLauncher";
    /** patched GLFW jar 必须位于版本自带 lwjgl-glfw-*.jar 之前。 */
    public static final String BRIDGE_GLFW_JAR = "fclce-pojav-glfw.jar";
    public static final String BRIDGE_LAUNCHER_JAR = "fclce-pojav-launcher.jar";

    /** 账户目录 AME_HOME/accounts/<username>.json，权限 0600。 */
    public static String accountFilePath(String ameHome, String username) {
        return new File(new File(ameHome, "accounts"), username + ".json").getAbsolutePath();
    }

    /** 账户 JSON 字段（与 MinecraftAccount 完全一致，xuid 省略以避免 Keychain 原生依赖）。 */
    public static String accountJson(String username, String profileId, String accessToken, String clientToken) {
        String safeUser = jsonEscape(username);
        String safeUUID = jsonEscape(profileId == null || profileId.isEmpty()
                ? "00000000-0000-0000-0000-000000000000" : profileId);
        String safeToken = jsonEscape(accessToken == null || accessToken.isEmpty() ? "0" : accessToken);
        String safeClient = jsonEscape(clientToken == null || clientToken.isEmpty() ? "0" : clientToken);
        return "{\"accessToken\":\"" + safeToken + "\",\"clientToken\":\"" + safeClient
                + "\",\"profileId\":\"" + safeUUID + "\",\"username\":\"" + safeUser + "\"}";
    }

    /** 校验 CLI/环境契约是否完整；不读取账户文件、不打印令牌。 */
    public static boolean isEnvironmentValid(String ameHome, String gameDir, String username, String versionId) {
        return ameHome != null && !ameHome.isEmpty()
                && gameDir != null && !gameDir.isEmpty()
                && username != null && !username.isEmpty()
                && versionId != null && !versionId.isEmpty()
                && !username.contains("/") && !username.contains("\\")
                && !versionId.contains("/") && !versionId.contains("\\");
    }

    private static String jsonEscape(String raw) {
        StringBuilder sb = new StringBuilder(raw.length());
        for (int i = 0; i < raw.length(); i++) {
            char c = raw.charAt(i);
            switch (c) {
                case '\\': sb.append("\\\\"); break;
                case '"': sb.append("\\\""); break;
                case '\n': sb.append("\\n"); break;
                case '\r': sb.append("\\r"); break;
                case '\t': sb.append("\\t"); break;
                default:
                    if (c < 0x20) {
                        sb.append(String.format("\\u%04x", (int) c));
                    } else {
                        sb.append(c);
                    }
            }
        }
        return sb.toString();
    }

    private FclLaunchConfig() {
        throw new UnsupportedOperationException();
    }
}
