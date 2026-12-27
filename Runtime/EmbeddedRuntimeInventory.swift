import Foundation

/// 内置运行时资产类别（v0.3.4 R1）：JRE / 渲染库 / LWJGL 三类。
enum EmbeddedRuntimeAssetKind: String, Equatable {
    /// OpenJDK 派生 JRE（随 IPA 内置；v0.3.5 R2.1 起进入 JNI/JLI 自检链路，未真机验证）。
    case jre
    /// 图形渲染库（GL4ES / MetalANGLE / MoltenVK / OSMesa·Zink / virglrenderer）。
    case renderer
    /// LWJGL 3 Java 库与 iOS 原生库。
    case lwjgl

    /// 面向 UI 的分类展示名。
    var displayName: String {
        switch self {
        case .jre:
            return "JRE"
        case .renderer:
            return "渲染器"
        case .lwjgl:
            return "LWJGL"
        }
    }
}

/// 单个内置运行时资产的静态元数据（v0.3.4 R1）。
/// 只描述「已随 IPA 内置什么、放在哪、需要校验哪些文件」，不包含任何加载/启动行为。
struct EmbeddedRuntimeAsset: Equatable {
    /// 资产唯一标识（`jre8` / `lwjgl333` / `gl4es` 等）。
    var id: String
    /// 面向 UI 的展示名。
    var displayName: String
    /// 版本号（JRE 用 8u472 / 17.0.20 / 21.0.8 / 25.0.4；LWJGL 用 3.3.3 等）。
    var version: String
    /// 许可证（SPDX 表达式或诚实说明）。
    var license: String
    /// 资产类别。
    var kind: EmbeddedRuntimeAssetKind
    /// 相对运行时根目录的路径（例如 `java_runtimes/java-21-openjdk`、`renderers`）。
    var relativePath: String
    /// 相对该资产目录必须存在的路径列表（文件或目录）。
    var requiredPaths: [String]
    /// 固定来源 URL（CI 按该来源 + 固定 SHA-256 下载）。
    var source: String

    /// 人类可读摘要（含类别、版本、许可证）。
    func summary() -> String {
        return "\(displayName)（\(version)，\(license)，\(kind.displayName)）@ Runtime/\(relativePath)"
    }
}

/// 内置运行时资产目录（v0.3.4 R1）：恰好 12 项 = 4 JRE + 3 LWJGL + 5 渲染器资产。
/// 二进制由 CI 按固定 SHA-256 下载并注入 IPA 的 `Runtime/` 目录（仓库不存二进制）；
/// 本清单只做静态登记与清点，绝不宣称已接通游戏启动/图形表面/输入注入（R2.2 图形桥仅接入库加载/符号探测与 EGL 初始化探测，未真机验证）。
enum EmbeddedRuntimeCatalog {
    /// 统一上游 release 地址前缀（Witch-Launcher/JDK-Java_iOS `jre-runtimes-20261108`）。
    static let runtimeReleaseTag = "jre-runtimes-20261108"
    static let runtimeReleaseBaseURL =
        "https://github.com/Witch-Launcher/JDK-Java_iOS/releases/download/jre-runtimes-20261108/"

    /// 渲染库来源：Amethyst-iOS 固定 commit 的 raw 基址。
    static let rendererSnapshotCommit = "f98c4133c72d39e06ceac42b57cc4477c52105fc"
    static let rendererRawBaseURL =
        "https://raw.githubusercontent.com/AngelAuraMC/Amethyst-iOS/f98c4133c72d39e06ceac42b57cc4477c52105fc/Natives/resources/Frameworks/"

    /// JRE 许可证（OpenJDK：GPL-2.0-only + Classpath Exception）。
    static let jreLicense = "GPL-2.0-only + Classpath Exception"

    /// LWJGL 许可证。
    static let lwjglLicense = "BSD-3-Clause"

    // MARK: - JRE（4 项）

    static let jre8 = EmbeddedRuntimeAsset(
        id: "jre8",
        displayName: "OpenJDK 8 (iOS arm64)",
        version: "8u472",
        license: jreLicense,
        kind: .jre,
        relativePath: "java_runtimes/java-8-openjdk",
        requiredPaths: [
            "release",
            "lib/server/libjvm.dylib",
            "lib/jli/libjli.dylib"
        ],
        source: runtimeReleaseBaseURL + "jre8-ios-aarch64.tar.xz"
    )

    static let jre17 = EmbeddedRuntimeAsset(
        id: "jre17",
        displayName: "OpenJDK 17 (iOS arm64)",
        version: "17.0.20",
        license: jreLicense,
        kind: .jre,
        relativePath: "java_runtimes/java-17-openjdk",
        requiredPaths: [
            "release",
            "lib/server/libjvm.dylib",
            "lib/libjli.dylib"
        ],
        source: runtimeReleaseBaseURL + "jre17-ios-aarch64.tar.xz"
    )

    static let jre21 = EmbeddedRuntimeAsset(
        id: "jre21",
        displayName: "OpenJDK 21 (iOS arm64)",
        version: "21.0.8",
        license: jreLicense,
        kind: .jre,
        relativePath: "java_runtimes/java-21-openjdk",
        requiredPaths: [
            "release",
            "lib/server/libjvm.dylib",
            "lib/libjli.dylib"
        ],
        source: runtimeReleaseBaseURL + "jre21-ios-aarch64.tar.xz"
    )

    static let jre25 = EmbeddedRuntimeAsset(
        id: "jre25",
        displayName: "OpenJDK 25 (iOS arm64)",
        version: "25.0.4",
        license: jreLicense,
        kind: .jre,
        relativePath: "java_runtimes/java-25-openjdk",
        requiredPaths: [
            "release",
            "lib/server/libjvm.dylib",
            "lib/libjli.dylib"
        ],
        source: runtimeReleaseBaseURL + "jre25-ios-aarch64.tar.xz"
    )

    // MARK: - LWJGL（3 项）

    static let lwjgl333 = EmbeddedRuntimeAsset(
        id: "lwjgl333",
        displayName: "LWJGL 3.3.3 (iOS natives)",
        version: "3.3.3",
        license: lwjglLicense,
        kind: .lwjgl,
        relativePath: "lwjgl/3.3.3",
        requiredPaths: [
            "lwjgl-3.3.3.jar",
            "natives/liblwjgl.dylib",
            "natives/libglfw.dylib",
            "natives/liblwjgl_opengl.dylib",
            "natives/libopenal.dylib"
        ],
        source: runtimeReleaseBaseURL + "lwjgl-3.3.3.jar"
    )

    static let lwjgl336 = EmbeddedRuntimeAsset(
        id: "lwjgl336",
        displayName: "LWJGL 3.3.6 (iOS natives)",
        version: "3.3.6",
        license: lwjglLicense,
        kind: .lwjgl,
        relativePath: "lwjgl/3.3.6",
        requiredPaths: [
            "lwjgl-3.3.6.jar",
            "natives/liblwjgl.dylib",
            "natives/libglfw.dylib",
            "natives/liblwjgl_opengl.dylib",
            "natives/libopenal.dylib"
        ],
        source: runtimeReleaseBaseURL + "lwjgl-3.3.6.jar"
    )

    static let lwjgl341 = EmbeddedRuntimeAsset(
        id: "lwjgl341",
        displayName: "LWJGL 3.4.1 (iOS natives)",
        version: "3.4.1",
        license: lwjglLicense,
        kind: .lwjgl,
        relativePath: "lwjgl/3.4.1",
        requiredPaths: [
            "lwjgl-3.4.1.jar",
            "natives/liblwjgl.dylib",
            "natives/libglfw.dylib",
            "natives/liblwjgl_opengl.dylib",
            "natives/libopenal.dylib"
        ],
        source: runtimeReleaseBaseURL + "lwjgl-3.4.1.jar"
    )

    // MARK: - 渲染器组件（5 项，均落在 Runtime/renderers/）

    static let gl4es = EmbeddedRuntimeAsset(
        id: "gl4es",
        displayName: "GL4ES (OpenGL ES 兼容层)",
        version: "1.1.4",
        license: "MIT",
        kind: .renderer,
        relativePath: "renderers",
        requiredPaths: ["libgl4es_114.dylib"],
        source: rendererRawBaseURL + "libgl4es_114.dylib"
    )

    static let metalangle = EmbeddedRuntimeAsset(
        id: "metalangle",
        displayName: "MetalANGLE (libEGL + libGLESv2 framework)",
        version: "MetalANGLE (fork)",
        license: "BSD-3-Clause",
        kind: .renderer,
        relativePath: "renderers",
        requiredPaths: [
            "libEGL.framework/libEGL",
            "libEGL.framework/Info.plist",
            "libGLESv2.framework/libGLESv2",
            "libGLESv2.framework/Info.plist"
        ],
        source: rendererRawBaseURL + "libEGL.framework/Info.plist"
    )

    static let moltenvk = EmbeddedRuntimeAsset(
        id: "moltenvk",
        displayName: "MoltenVK (Vulkan → Metal)",
        version: "Amethyst snapshot (f98c413)",
        license: "Apache-2.0",
        kind: .renderer,
        relativePath: "renderers",
        requiredPaths: ["libMoltenVK.dylib"],
        source: rendererRawBaseURL + "libMoltenVK.dylib"
    )

    static let osmesaZink = EmbeddedRuntimeAsset(
        id: "osmesa_zink",
        displayName: "Mesa OSMesa / Zink",
        version: "Amethyst snapshot (f98c413)",
        license: "MIT",
        kind: .renderer,
        relativePath: "renderers",
        requiredPaths: [
            "libOSMesa.8.dylib",
            "libglapi.0.dylib"
        ],
        source: rendererRawBaseURL + "libOSMesa.8.dylib"
    )

    static let virglrenderer = EmbeddedRuntimeAsset(
        id: "virglrenderer",
        displayName: "virglrenderer (libvirgl_test_server)",
        version: "Amethyst snapshot (f98c413)",
        license: "MIT",
        kind: .renderer,
        relativePath: "renderers",
        requiredPaths: ["libvirgl_test_server.dylib"],
        source: rendererRawBaseURL + "libvirgl_test_server.dylib"
    )

    // MARK: - 清单（恰好 12 项）

    /// 内置运行时资产全量清单（固定顺序：4 JRE → 3 LWJGL → 5 渲染器）。
    static let expectedAssets: [EmbeddedRuntimeAsset] = [
        jre8, jre17, jre21, jre25,
        lwjgl333, lwjgl336, lwjgl341,
        gl4es, metalangle, moltenvk, osmesaZink, virglrenderer
    ]

    /// 按 id 查询资产。
    static func asset(withID id: String) -> EmbeddedRuntimeAsset? {
        return expectedAssets.first { $0.id == id }
    }

    /// JRE `release` 文件中 JAVA_VERSION 的预期值（`8u472` → `1.8.0_472`；其余版本号一致）。
    /// 非 JRE 资产返回 nil。
    static func expectedJavaVersion(for asset: EmbeddedRuntimeAsset) -> String? {
        guard asset.kind == .jre else { return nil }
        if asset.version == "8u472" {
            return "1.8.0_472"
        }
        return asset.version
    }

    /// 纯函数：解析 JRE `release` 文件的 `KEY="VALUE"` 行（去引号，忽略注释与空行）。
    /// 也接受无引号值（如 `OS_ARCH=aarch64`）；不触碰文件系统。
    static func parseRelease(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") {
                continue
            }
            guard let separatorIndex = line.firstIndex(of: "=") else {
                continue
            }
            let key = String(line[line.startIndex..<separatorIndex])
                .trimmingCharacters(in: .whitespaces)
            if key.isEmpty {
                continue
            }
            var value = String(line[line.index(after: separatorIndex)...])
                .trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            } else if value.count >= 2, value.hasPrefix("'"), value.hasSuffix("'") {
                value = String(value.dropFirst().dropLast())
            }
            result[key] = value
        }
        return result
    }
}

/// 单个内置资产的清点结果（v0.3.4 R1）。
struct EmbeddedRuntimeAssetStatus: Equatable {
    /// 对应资产元数据。
    var asset: EmbeddedRuntimeAsset
    /// 所有 requiredPaths 均存在时为 true。
    var isComplete: Bool
    /// 缺失的相对路径（相对该资产目录），无缺失为空数组。
    var missingPaths: [String]
    /// 检测到的版本：JRE 取 `release` 里的 JAVA_VERSION；其它资产为 nil。
    var detectedVersion: String?
    /// 检测到的版本与目录预期是否一致（非 JRE 恒 true；JRE 缺失或解析失败为 false）。
    var versionMatchesExpectation: Bool
    /// 该资产目录下递归统计的文件数（目录缺失为 0）。
    var fileCount: Int
    /// 该资产目录下递归统计的字节数（目录缺失为 0）。
    var totalBytes: Int64

    /// 面向 UI 的状态行（✓/✗ + 版本 + 许可证 + 文件数/大小）。
    func summaryLine() -> String {
        let mark = isComplete ? "✓" : "✗"
        var parts: [String] = [
            "\(mark) \(asset.displayName) \(asset.version)",
            asset.license,
            "\(fileCount) 个文件 / \(Self.formattedBytes(totalBytes))"
        ]
        if let detected = detectedVersion, !detected.isEmpty {
            parts.append("release JAVA_VERSION=\(detected)")
        }
        if !missingPaths.isEmpty {
            parts.append("缺失：\(missingPaths.joined(separator: "、"))")
        }
        return parts.joined(separator: " · ")
    }

    /// 字节数可读格式。
    static func formattedBytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 1.0 {
            return String(format: "%.1f MB", mb)
        }
        let kb = Double(bytes) / 1_024.0
        if kb >= 1.0 {
            return String(format: "%.1f KB", kb)
        }
        return "\(bytes) B"
    }
}

/// 内置运行时资产整体清点报告（v0.3.4 R1）。
struct EmbeddedRuntimeInventoryReport: Equatable {
    /// 运行时根目录路径（bundle 内 `Runtime/`）。
    var runtimeRootPath: String
    /// 逐资产清点结果（固定顺序，与清单一致）。
    var assets: [EmbeddedRuntimeAssetStatus]
    /// 完整资产数。
    var bundledCount: Int
    /// 缺失或不完整资产数。
    var missingCount: Int
    /// 全部资产是否均完整。
    var isComplete: Bool
    /// 全部资产递归文件总数。
    var totalFiles: Int
    /// 全部资产递归字节总数。
    var totalBytes: Int64

    /// 按类别统计（完整/总数）。
    func kindCounts(_ kind: EmbeddedRuntimeAssetKind) -> (complete: Int, total: Int) {
        let filtered = assets.filter { $0.asset.kind == kind }
        let complete = filtered.filter { $0.isComplete }.count
        return (complete, filtered.count)
    }

    /// 诚实摘要：完整时明确「已随包内置」，但固定声明「不能进游戏、未真机验证」。
    func summary() -> String {
        let jre = kindCounts(.jre)
        let lwjgl = kindCounts(.lwjgl)
        let renderer = kindCounts(.renderer)
        let sizeText = String(format: "%.1f MB", Double(totalBytes) / 1_048_576.0)
        var text = "内置运行时资产：\(jre.complete)/\(jre.total) 套 JRE（8/17/21/25）、" +
            "\(lwjgl.complete)/\(lwjgl.total) 套 LWJGL（3.3.3/3.3.6/3.4.1）、" +
            "\(renderer.complete)/\(renderer.total) 个渲染器组件已随包内置，" +
            "共 \(totalFiles) 个文件 / \(sizeText)；" +
            "内置 JRE 已进入 JNI/JLI 自检链路（R2.1），R2.2 图形桥已接入 JNI 探测/EGL 初始化自检与 JVM 内 native→Java 输入回环自检（未真机验证），但表面/GL 上下文与游戏输入注入未接通，本版不能进游戏、未真机验证"
        let missingLines = assets.filter { !$0.isComplete }.map { status -> String in
            let paths = status.missingPaths.isEmpty ? "(目录或文件缺失)" : status.missingPaths.joined(separator: "、")
            return "\(status.asset.id)@Runtime/\(status.asset.relativePath)：\(paths)"
        }
        if !missingLines.isEmpty {
            text += "。缺失路径：" + missingLines.joined(separator: "；")
        }
        return text
    }
}

/// 内置运行时资产清点器：只读递归统计与 `release` 解析，不 dlopen、不启动任何进程。
enum EmbeddedRuntimeInventoryInspector {
    /// 默认 bundle 内运行时根目录：`bundle.bundleURL/Runtime`。
    static func defaultRuntimeRoot(bundle: Bundle = .main) -> URL {
        return bundle.bundleURL.appendingPathComponent("Runtime", isDirectory: true)
    }

    /// 按 bundle 清点（根目录 = bundle.bundleURL/Runtime）。
    static func inspect(
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> EmbeddedRuntimeInventoryReport {
        return inspect(runtimeRoot: defaultRuntimeRoot(bundle: bundle), fileManager: fileManager)
    }

    /// 按目录清点：递归统计文件数与字节数、校验 requiredPaths、解析 JRE `release`。
    /// 根目录不存在时不崩溃，返回「全缺失」报告。
    static func inspect(
        runtimeRoot: URL,
        fileManager: FileManager = .default
    ) -> EmbeddedRuntimeInventoryReport {
        var statuses: [EmbeddedRuntimeAssetStatus] = []
        statuses.reserveCapacity(EmbeddedRuntimeCatalog.expectedAssets.count)

        for asset in EmbeddedRuntimeCatalog.expectedAssets {
            let assetDirectory = runtimeRoot.appendingPathComponent(asset.relativePath, isDirectory: true)
            var missingPaths: [String] = []
            for required in asset.requiredPaths {
                let url = assetDirectory.appendingPathComponent(required)
                var isDirectory: ObjCBool = false
                if !fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) {
                    missingPaths.append(required)
                }
            }

            let stats = directoryStats(at: assetDirectory, fileManager: fileManager)

            var detectedVersion: String? = nil
            var versionMatches = true
            if asset.kind == .jre {
                let releaseURL = assetDirectory.appendingPathComponent("release")
                if let expected = EmbeddedRuntimeCatalog.expectedJavaVersion(for: asset),
                   let text = try? String(contentsOf: releaseURL, encoding: .utf8) {
                    let parsed = EmbeddedRuntimeCatalog.parseRelease(text)
                    let detected = parsed["JAVA_VERSION"]
                    detectedVersion = detected
                    versionMatches = (detected == expected)
                } else {
                    versionMatches = false
                }
            }

            let isComplete = missingPaths.isEmpty && versionMatches
            statuses.append(EmbeddedRuntimeAssetStatus(
                asset: asset,
                isComplete: isComplete,
                missingPaths: missingPaths,
                detectedVersion: detectedVersion,
                versionMatchesExpectation: versionMatches,
                fileCount: stats.fileCount,
                totalBytes: stats.totalBytes
            ))
        }

        let bundled = statuses.filter { $0.isComplete }.count
        let missing = statuses.count - bundled
        return EmbeddedRuntimeInventoryReport(
            runtimeRootPath: runtimeRoot.path,
            assets: statuses,
            bundledCount: bundled,
            missingCount: missing,
            isComplete: missing == 0 && !statuses.isEmpty,
            totalFiles: statuses.reduce(0) { $0 + $1.fileCount },
            totalBytes: statuses.reduce(Int64(0)) { $0 + $1.totalBytes }
        )
    }

    /// 递归统计目录下的常规文件数与总字节数；目录不存在或无法枚举时返回 (0, 0)。
    private static func directoryStats(
        at directory: URL,
        fileManager: FileManager
    ) -> (fileCount: Int, totalBytes: Int64) {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return (0, 0)
        }
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return (0, 0)
        }
        var fileCount = 0
        var totalBytes: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isRegularFile == true {
                fileCount += 1
                totalBytes += Int64(values?.fileSize ?? 0)
            }
        }
        return (fileCount, totalBytes)
    }
}
