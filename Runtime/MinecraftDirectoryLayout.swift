import Foundation
import Darwin

/// `.minecraft` 沙盒目录布局（M5 纯函数）：统一计算 `<Application Support/FCL-CE>/.minecraft` 及子目录。
/// 不改 `Paths.swift`（保持启动器既有资源目录语义），与 V9 的 `-Duser.home/-Duser.dir` 重定向约定一致。
/// 本类型只做路径计算，不做任何文件 I/O、不检查文件存在性。
struct MinecraftDirectoryLayout: Equatable {
    var minecraftRoot: URL

    /// 默认沙盒布局：`Paths.applicationSupportRoot/.minecraft`。
    static let defaultLayout = MinecraftDirectoryLayout(
        minecraftRoot: Paths.applicationSupportRoot.appendingPathComponent(".minecraft", isDirectory: true)
    )

    var versionsDirectory: URL {
        return minecraftRoot.appendingPathComponent("versions", isDirectory: true)
    }

    var librariesDirectory: URL {
        return minecraftRoot.appendingPathComponent("libraries", isDirectory: true)
    }

    var assetsDirectory: URL {
        return minecraftRoot.appendingPathComponent("assets", isDirectory: true)
    }

    var savesDirectory: URL {
        return minecraftRoot.appendingPathComponent("saves", isDirectory: true)
    }

    var modsDirectory: URL {
        return minecraftRoot.appendingPathComponent("mods", isDirectory: true)
    }

    /// 版本目录：`versions/<id>`。对 id 中的路径分隔符做安全替换，避免越界拼接。
    func versionDirectory(_ versionID: String) -> URL {
        let safeID = versionID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return versionsDirectory.appendingPathComponent(safeID, isDirectory: true)
    }

    /// 版本 JSON：`versions/<id>/<id>.json`。
    func versionJsonURL(_ versionID: String) -> URL {
        let safeID = versionID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return versionDirectory(versionID).appendingPathComponent("\(safeID).json", isDirectory: false)
    }

    /// 版本客户端 jar：`versions/<id>/<id>.jar`。
    func versionJarURL(_ versionID: String) -> URL {
        let safeID = versionID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return versionDirectory(versionID).appendingPathComponent("\(safeID).jar", isDirectory: false)
    }

    /// 依赖库 jar：`libraries/<relativePath>`。
    func libraryJarURL(_ relativePath: String) -> URL {
        return librariesDirectory.appendingPathComponent(relativePath, isDirectory: false)
    }

    /// assetIndex JSON：`assets/indexes/<indexID>.json`（对 id 中的路径分隔符做安全替换）。
    func assetIndexJsonURL(_ indexID: String) -> URL {
        let safeID = indexID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return assetsDirectory
            .appendingPathComponent("indexes", isDirectory: true)
            .appendingPathComponent("\(safeID).json", isDirectory: false)
    }

    /// 资源对象：`assets/objects/<hash前2位>/<hash>`。hash 不足 2 位时用 "00" 兜底（非法 hash 由 AssetIndexLoader 记 warning）。
    func assetObjectURL(_ hash: String) -> URL {
        let prefix = hash.count >= 2 ? String(hash.prefix(2)) : "00"
        return assetsDirectory
            .appendingPathComponent("objects", isDirectory: true)
            .appendingPathComponent(prefix, isDirectory: true)
            .appendingPathComponent(hash, isDirectory: false)
    }

    /// 供自检页展示的布局清单（相对路径 + 沙盒根）。
    func layoutLines() -> [String] {
        return [
            ".minecraft 根：\(minecraftRoot.path)",
            ".minecraft/versions/（版本 JSON 与客户端 jar）",
            ".minecraft/libraries/（依赖库 jar）",
            ".minecraft/assets/objects/<hash前2位>/<hash>（资源对象）",
            ".minecraft/saves/（世界存档）",
            ".minecraft/mods/（模组）",
            "说明：位于 App 容器沙盒，V9 真机校验；本版仅路径规划，不读真实 .minecraft"
        ]
    }
}

// MARK: - v0.3.7 R3（T04）：AME_HOME / GAME_DIR / 账户 / Caciocavallo / native 启动参数

/// Amethyst `MinecraftAccount.load(name)` 可识别的账户 JSON 载荷（纯值语义）。
/// 与 pinned commit f98c413 的 `net.kdt.pojavlaunch.value.MinecraftAccount` 字段一致；
/// 刻意省略 `xuid`，避免触发已移除的 AmethystAccountJNI keychain 调用。
struct AmethystAccountPayload: Equatable {
    var username: String
    var profileId: String
    var accessToken: String
    var clientToken: String = "0"

    /// 序列化为紧凑 JSON（不含换行、不写日志；调用方负责以 0600 落盘）。
    func jsonString() -> String {
        return "{\"accessToken\":\"\(Self.escape(accessToken))\","
            + "\"clientToken\":\"\(Self.escape(clientToken))\","
            + "\"profileId\":\"\(Self.escape(profileId))\","
            + "\"username\":\"\(Self.escape(username))\"}"
    }

    /// 文件名安全化：仅保留字母/数字/下划线/连字符/点，避免路径穿越。
    static func sanitizedUsername(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-."))
        let cleaned = String(raw.unicodeScalars.filter { allowed.contains($0) })
        return cleaned.isEmpty ? "FCLCEPlayer" : cleaned
    }

    private static func escape(_ raw: String) -> String {
        var out = ""
        for scalar in raw.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }
}

/// Caciocavallo AWT 预检结论（诚实返回缺失项，不伪造通过）。
struct CaciocavalloPreflight: Equatable {
    var jars: [String] = []
    var libawtXawtFound: Bool = false
    var missing: [String] = []
    var javaMajor: Int = 8

    var summary: String {
        return "Java \(javaMajor) Caciocavallo jars=\(jars.count) libawt_xawt=\(libawtXawtFound) missing=\(missing.count)"
    }
}

/// 真实启动参数包（JVM 选项 + 程序参数 + 环境变量），不含令牌明文。
struct NativeLaunchArguments: Equatable {
    var jvmArguments: [String] = []
    var appArguments: [String] = []
    var environment: [String: String] = [:]
    var classpath: String = ""
    var warnings: [String] = []
}

extension MinecraftDirectoryLayout {
    /// `AME_HOME` = `Paths.applicationSupportRoot`（与 `defaultLayout` 的上级严格一致）。
    var ameHome: URL {
        return minecraftRoot.deletingLastPathComponent()
    }

    /// `AME_HOME/accounts`（对应 Java `Tools.DIR_ACCOUNT_NEW`）。
    var accountsDirectory: URL {
        return ameHome.appendingPathComponent("accounts", isDirectory: true)
    }

    /// `AME_HOME/accounts/<username>.json`（权限 0600）。
    func accountFileURL(username: String) -> URL {
        return accountsDirectory.appendingPathComponent(
            "\(AmethystAccountPayload.sanitizedUsername(username)).json",
            isDirectory: false
        )
    }

    /// 对应 Amethyst `main.m:init_setupMultiDir` 的软链目标：
    /// `AME_HOME/Library/Application Support/minecraft` -> `AME_HOME/.minecraft`。
    var minecraftSymlinkURL: URL {
        return ameHome
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("minecraft", isDirectory: true)
    }

    /// 建立多目录软链；已存在且指向同一目录则直接成功，指向别处/为普通文件则报错，绝不静默覆盖。
    /// 先读 `attributesOfItem` 判定 `.symbolicLink`（不跟随链接），因此目标 .minecraft
    /// 尚不存在造成的悬空软链不会被误判为不存在而触发 EEXIST（P2-4）。
    @discardableResult
    func ensureMultiDirSymlink(fileManager: FileManager = .default) throws -> Bool {
        let link = minecraftSymlinkURL
        try fileManager.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        let attributes = try? fileManager.attributesOfItem(atPath: link.path)
        if let attributes = attributes {
            if let type = attributes[.type] as? FileAttributeType, type == .typeSymbolicLink {
                let destination = try fileManager.destinationOfSymbolicLink(atPath: link.path)
                let resolved = destination.hasPrefix("/")
                    ? destination
                    : link.deletingLastPathComponent().appendingPathComponent(destination).path
                guard resolved == minecraftRoot.path else {
                    throw NSError(domain: "FCLCELayout", code: 2, userInfo: [
                        NSLocalizedDescriptionKey: "多目录软链已指向其它位置：\(link.path) -> \(resolved)"
                    ])
                }
                // 悬空但指向正确的目录：补建目标目录，使软链恢复可用。
                try fileManager.createDirectory(at: minecraftRoot, withIntermediateDirectories: true)
                return true
            }
            throw NSError(domain: "FCLCELayout", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "多目录软链位置已被普通文件占用：\(link.path)"
            ])
        }
        try fileManager.createSymbolicLink(at: link, withDestinationURL: minecraftRoot)
        return true
    }

    /// 写入 Amethyst 账户文件（严格 0600）。令牌只落该文件与启动参数，绝不写日志。
    /// 使用 `open(O_CREAT, 0o600)` + `fchmod(0600)` + `write` 直接落盘，
    /// 避免 `.atomic` 先生成默认 umask 权限临时文件的短窗口（P3-4）。
    @discardableResult
    func writeAccountFile(
        _ payload: AmethystAccountPayload,
        fileManager: FileManager = .default
    ) throws -> URL {
        try fileManager.createDirectory(at: accountsDirectory, withIntermediateDirectories: true)
        let url = accountFileURL(username: payload.username)
        let data = Data(payload.jsonString().utf8)
        let fd = url.path.withCString { open($0, O_WRONLY | O_CREAT | O_TRUNC, mode_t(0o600)) }
        guard fd >= 0 else {
            throw NSError(domain: "FCLCELayout", code: 4, userInfo: [
                NSLocalizedDescriptionKey: "无法以 0600 打开账户文件：\(url.path)"
            ])
        }
        defer { _ = close(fd) }
        guard fchmod(fd, mode_t(0o600)) == 0 else {
            throw NSError(domain: "FCLCELayout", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "无法设置账户文件权限 0600：\(url.path)"
            ])
        }
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let written = write(fd, base.advanced(by: offset), raw.count - offset)
                if written <= 0 {
                    throw NSError(domain: "FCLCELayout", code: 6, userInfo: [
                        NSLocalizedDescriptionKey: "账户文件写入失败：\(url.path)"
                    ])
                }
                offset += written
            }
        }
        return url
    }

    /// 检查 packaged Caciocavallo jar 与 JRE 的 libawt_xawt.dylib。
    func caciocavalloPreflight(
        bridgeRoot: URL,
        javaHome: URL,
        javaMajor: Int,
        fileManager: FileManager = .default
    ) -> CaciocavalloPreflight {
        let folderName = javaMajor >= 17 ? "libs_caciocavallo17" : "libs_caciocavallo"
        let dir = bridgeRoot.appendingPathComponent(folderName, isDirectory: true)
        let jars = (try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))
            .map { $0.filter { $0.pathExtension == "jar" }.map { $0.path }.sorted() } ?? []
        let candidates = [
            javaHome.appendingPathComponent("lib/libawt_xawt.dylib", isDirectory: false),
            javaHome.appendingPathComponent("lib/server/libawt_xawt.dylib", isDirectory: false)
        ]
        let awtFound = candidates.contains { fileManager.fileExists(atPath: $0.path) }
        var missing: [String] = []
        if jars.isEmpty { missing.append("\(folderName)/*.jar") }
        if !awtFound { missing.append("libawt_xawt.dylib") }
        return CaciocavalloPreflight(
            jars: jars,
            libawtXawtFound: awtFound,
            missing: missing,
            javaMajor: javaMajor
        )
    }

    /// 组装 `JLI_Launch` → `net.kdt.pojavlaunch.PojavLauncher <username> <versionId>` 的真实参数。
    /// 纯函数：全部路径由参数注入，不读真实 .minecraft、不打印令牌。
    /// `-cp` 固定把两个 patched jar 置于版本自带 `lwjgl-glfw-*.jar` 之前。
    func assembleNativeArgs(
        profileID: String,
        minecraftVersion: String,
        playerName: String,
        javaHome: URL,
        bridgeRoot: URL,
        versionClasspath: [String],
        javaMajor: Int = 8,
        renderer: String = "libgl4es_114.dylib",
        allocmemMB: Int = 1024,
        hasPatchJNAAgent: Bool = true,
        caciocavallo: CaciocavalloPreflight? = nil,
        screenWidth: Int = 1280,
        screenHeight: Int = 720
    ) -> NativeLaunchArguments {
        let ame = ameHome.path
        let game = minecraftRoot.path
        let nativesIOS = ameHome.appendingPathComponent("natives-ios", isDirectory: true).path
        // v0.3.8 R4 P2-2：java.library.path 追加 Runtime/renderers（覆盖 LWJGL 走 System.loadLibrary
        // 找 gl4es 的情况；dlopen 仍靠主二进制 rpath 解析）。
        let renderersPath = bridgeRoot.deletingLastPathComponent()
            .appendingPathComponent("renderers", isDirectory: true).path
        let libPath = "\(bridgeRoot.path):\(renderersPath):\(nativesIOS)"
        let glfwJar = bridgeRoot.appendingPathComponent("fclce-pojav-glfw.jar", isDirectory: false).path
        let launcherJar = bridgeRoot.appendingPathComponent("fclce-pojav-launcher.jar", isDirectory: false).path
        let agentJar = bridgeRoot.appendingPathComponent("patchjna_agent.jar", isDirectory: false).path

        var args: [String] = [
            "-Djava.home=\(javaHome.path)",
            "-XstartOnFirstThread",
            "-Xms128M",
            "-Xmx\(max(256, allocmemMB))M",
            "-Djava.library.path=\(libPath)",
            "-Duser.home=\(ame)",
            "-Duser.dir=\(game)",
            "-Dorg.lwjgl.glfw.checkThread0=false",
            "-Dorg.lwjgl.system.allocator=system",
            "-Dlog4j2.formatMsgNoLookups=true",
            "-Dorg.lwjgl.opengl.libname=\(renderer)",
            "-Dorg.lwjgl.vulkan.libname=libMoltenVK.dylib",
            "-Djava.awt.headless=false",
            "-Dcacio.font.fontmanager=sun.awt.X11FontManager",
            "-Dcacio.font.fontscaler=sun.font.FreetypeFontScaler",
            // v0.3.8 R4 P1-2：改为真实物理像素尺寸（与 CAMetalLayer/光标同一坐标系）。
            "-Dcacio.managed.screensize=\(max(1, screenWidth))x\(max(1, screenHeight))",
            "-Dswing.defaultlaf=javax.swing.plaf.metal.MetalLookAndFeel",
            "-XX:+UnlockExperimentalVMOptions",
            "-XX:+DisablePrimordialThreadGuardPages",
            "-XX:-UseCompressedClassPointers",
            "-Dfml.earlyprogresswindow=false",
            "-Dfclce.profile=\(profileID)",
            "-Dfclce.version=\(minecraftVersion)",
            "-Djava.system.class.loader=net.kdt.pojavlaunch.PojavClassLoader"
        ]
        var warnings: [String] = []

        if javaMajor >= 17 {
            args.append("-Dawt.toolkit=com.github.caciocavallosilano.cacio.ctc.CTCToolkit")
            args.append("-Djava.awt.graphicsenv=com.github.caciocavallosilano.cacio.ctc.CTCGraphicsEnvironment")
            if let caciocavallo = caciocavallo, !caciocavallo.jars.isEmpty {
                args.append("-Xbootclasspath/a:\(caciocavallo.jars.joined(separator: ":"))")
            }
            args.append(contentsOf: java17ModuleExports())
        } else {
            args.append("-Dawt.toolkit=net.java.openjdk.cacio.ctc.CTCToolkit")
            args.append("-Djava.awt.graphicsenv=net.java.openjdk.cacio.ctc.CTCGraphicsEnvironment")
            if let caciocavallo = caciocavallo, !caciocavallo.jars.isEmpty {
                args.append("-Xbootclasspath/p:\(caciocavallo.jars.joined(separator: ":"))")
            }
        }
        if let caciocavallo = caciocavallo, !caciocavallo.missing.isEmpty {
            warnings.append("Caciocavallo 预检缺失：\(caciocavallo.missing.joined(separator: ", "))（未真机验证，本版仍不能进游戏）")
        }
        if hasPatchJNAAgent {
            args.append("-javaagent:\(agentJar)=")
        }

        // patched jar 必须排在版本 classpath 之前（覆盖 lwjgl-glfw-*.jar）。
        var cpEntries = [glfwJar, launcherJar]
        cpEntries.append(contentsOf: versionClasspath.filter { !$0.isEmpty && $0 != glfwJar && $0 != launcherJar })
        let classpath = cpEntries.joined(separator: ":")
        args.append("-cp")
        args.append(classpath)

        let safeName = AmethystAccountPayload.sanitizedUsername(playerName)
        return NativeLaunchArguments(
            jvmArguments: args,
            appArguments: [safeName, minecraftVersion],
            environment: [
                "AME_HOME": ame,
                "GAME_DIR": game,
                "BUNDLE_PATH": Bundle.main.bundlePath,
                "FCLCE_JAVA_HOME": javaHome.path,
                "FCLCE_RENDERER": renderer,
                "LD_LIBRARY_PATH": ""
            ],
            classpath: classpath,
            warnings: warnings
        )
    }

    /// Java 17+ Caciocavallo 模块导出白名单（源自 Amethyst JavaLauncher.m 的等价集合）。
    private func java17ModuleExports() -> [String] {
        return [
            "--add-exports", "java.base/sun.nio.ch=ALL-UNNAMED",
            "--add-exports", "java.base/sun.security.action=ALL-UNNAMED",
            "--add-exports", "java.base/sun.awt.image=ALL-UNNAMED",
            "--add-exports", "java.desktop/sun.awt=ALL-UNNAMED",
            "--add-exports", "java.desktop/sun.java2d=ALL-UNNAMED",
            "--add-exports", "java.desktop/sun.font=ALL-UNNAMED",
            "--add-exports", "java.desktop/java.awt.peer=ALL-UNNAMED",
            "--add-opens", "java.base/java.lang=ALL-UNNAMED",
            "--add-opens", "java.base/java.nio=ALL-UNNAMED",
            "--add-opens", "java.desktop/java.awt=ALL-UNNAMED",
            "--add-opens", "java.desktop/sun.awt=ALL-UNNAMED"
        ]
    }
}
