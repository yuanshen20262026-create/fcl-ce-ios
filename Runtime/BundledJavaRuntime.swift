import Foundation

/// 随 IPA 内置的 Java 主版本（v0.3.5 R2.1）：8 / 17 / 21 / 25。
/// 与 `EmbeddedRuntimeCatalog` 的 4 套 JRE（`Runtime/java_runtimes/java-<major>-openjdk`）一一对应。
enum BundledJavaMajor: Int, CaseIterable, Hashable {
    case java8 = 8
    case java17 = 17
    case java21 = 21
    case java25 = 25

    /// 默认选中主版本（建议 21：较新 LTS 且与 17 同为 `lib/libjli.dylib` 布局）。
    static let `default`: BundledJavaMajor = .java21
}

/// 单个内置 JRE 的静态描述（v0.3.5 R2.1，纯元数据，不含加载行为）。
struct BundledJavaRuntime: Equatable, Hashable {
    /// Java 主版本。
    let major: BundledJavaMajor
    /// 面向 UI 的展示名。
    let displayName: String
    /// 与 `EmbeddedRuntimeCatalog` 对齐的资产 id（`jre8` / `jre17` / `jre21` / `jre25`）。
    let assetId: String
    /// `release` 中 `JAVA_VERSION` 的预期值。
    let expectedVersion: String
    /// 相对 `Runtime/` 的目录（如 `java_runtimes/java-21-openjdk`）。
    let relativeDirectory: String
    /// 相对 JRE 根目录的 `libjvm.dylib` 路径。
    let libjvmRelativePath: String
    /// 相对 JRE 根目录的 `libjli.dylib` 路径（8 在 `lib/jli/`，17/21/25 在 `lib/`）。
    let libjliRelativePath: String
}

/// 内置 JRE 目录与部署计划（v0.3.5 R2.1）。
/// 路径约定：`Bundle.main.bundleURL`（`FCL-CE.app/`）下的 `Runtime/` 与 `JliSelfCheck/`；
/// 所有 `locate` / `deploymentPlan` 只做路径拼接与存在性检查，不下载、不解压、不 dlopen。
enum BundledJavaRuntimeCatalog {
    // MARK: - 4 套内置 JRE 元数据

    static let java8 = BundledJavaRuntime(
        major: .java8,
        displayName: "OpenJDK 8 (iOS arm64)",
        assetId: "jre8",
        expectedVersion: "1.8.0_472",
        relativeDirectory: "java_runtimes/java-8-openjdk",
        libjvmRelativePath: "lib/server/libjvm.dylib",
        libjliRelativePath: "lib/jli/libjli.dylib"
    )

    static let java17 = BundledJavaRuntime(
        major: .java17,
        displayName: "OpenJDK 17 (iOS arm64)",
        assetId: "jre17",
        expectedVersion: "17.0.20",
        relativeDirectory: "java_runtimes/java-17-openjdk",
        libjvmRelativePath: "lib/server/libjvm.dylib",
        libjliRelativePath: "lib/libjli.dylib"
    )

    static let java21 = BundledJavaRuntime(
        major: .java21,
        displayName: "OpenJDK 21 (iOS arm64)",
        assetId: "jre21",
        expectedVersion: "21.0.8",
        relativeDirectory: "java_runtimes/java-21-openjdk",
        libjvmRelativePath: "lib/server/libjvm.dylib",
        libjliRelativePath: "lib/libjli.dylib"
    )

    static let java25 = BundledJavaRuntime(
        major: .java25,
        displayName: "OpenJDK 25 (iOS arm64)",
        assetId: "jre25",
        expectedVersion: "25.0.4",
        relativeDirectory: "java_runtimes/java-25-openjdk",
        libjvmRelativePath: "lib/server/libjvm.dylib",
        libjliRelativePath: "lib/libjli.dylib"
    )

    /// 固定顺序：8 → 17 → 21 → 25。
    static let runtimes: [BundledJavaRuntime] = [java8, java17, java21, java25]

    /// 按主版本返回静态描述（使用 switch 保证非空且确定）。
    static func runtime(for major: BundledJavaMajor) -> BundledJavaRuntime {
        switch major {
        case .java8:
            return java8
        case .java17:
            return java17
        case .java21:
            return java21
        case .java25:
            return java25
        }
    }

    /// 默认主版本对应描述。
    static var defaultRuntime: BundledJavaRuntime {
        return runtime(for: .default)
    }

    // MARK: - 路径定位

    /// App 包根：优先 `bundle.bundleURL`；若其下无 `Runtime/`（个别 Bundle 结构），回退 `bundle.resourceURL`。
    static func bundleRoot(bundle: Bundle = .main, fileManager: FileManager = .default) -> URL {
        let bundleURL = bundle.bundleURL
        if fileManager.fileExists(atPath: bundleURL.appendingPathComponent("Runtime", isDirectory: true).path) {
            return bundleURL
        }
        if let resourceURL = bundle.resourceURL,
           fileManager.fileExists(atPath: resourceURL.appendingPathComponent("Runtime", isDirectory: true).path) {
            return resourceURL
        }
        return bundleURL
    }

    /// 内置运行时根目录：`<bundleRoot>/Runtime/`。
    static func runtimeBaseURL(bundle: Bundle = .main, fileManager: FileManager = .default) -> URL {
        return bundleRoot(bundle: bundle, fileManager: fileManager)
            .appendingPathComponent("Runtime", isDirectory: true)
    }

    /// JLI 最小自检主类（`fclce/Bootstrap.class`）所在目录：`<bundleRoot>/JliSelfCheck/`。
    static func selfCheckDirectory(bundle: Bundle = .main, fileManager: FileManager = .default) -> URL {
        return bundleRoot(bundle: bundle, fileManager: fileManager)
            .appendingPathComponent("JliSelfCheck", isDirectory: true)
    }

    /// 定位内置 JRE 根目录：检查 `release`、`libjvm.dylib`、`libjli.dylib` 均存在时返回目录，否则 nil。
    static func locate(
        major: BundledJavaMajor,
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> URL? {
        let runtime = Self.runtime(for: major)
        let directory = runtimeBaseURL(bundle: bundle, fileManager: fileManager)
            .appendingPathComponent(runtime.relativeDirectory, isDirectory: true)
        let required: [String] = [
            "release",
            runtime.libjvmRelativePath,
            runtime.libjliRelativePath
        ]
        for relative in required {
            let candidate = directory.appendingPathComponent(relative)
            if !fileManager.fileExists(atPath: candidate.path) {
                return nil
            }
        }
        return directory
    }

    // MARK: - 部署计划

    /// 为内置 JRE 生成 `JreDeploymentPlan`（纯路径规划 + 存在性检查，不 dlopen）。
    /// - `extractedRoot` 即内置 JRE 根目录（`<bundleRoot>/Runtime/java_runtimes/java-<major>-openjdk`）；
    /// - `keyDylibURLs` 恒含 `libjvm.dylib` 与 `libjli.dylib`，若 `lib/libjava.dylib` 存在一并纳入；
    /// - `assetIdentifier` 为 `bundled-java-<major>`（区别于历史 `JreAssetCatalog` 的下载资产 id）；
    /// - `archiveURL` 指向不存在的占位路径（包内无压缩归档，`verifyArchiveSHA256` 默认 false 会跳过）。
    static func deploymentPlan(
        for major: BundledJavaMajor,
        bundle: Bundle = .main,
        fileManager: FileManager = .default
    ) -> JreDeploymentPlan {
        let runtime = Self.runtime(for: major)
        let root = bundleRoot(bundle: bundle, fileManager: fileManager)
        let runtimeRoot = runtimeBaseURL(bundle: bundle, fileManager: fileManager)
        let extractedRoot = runtimeRoot.appendingPathComponent(runtime.relativeDirectory, isDirectory: true)
        let libjvmURL = extractedRoot.appendingPathComponent(runtime.libjvmRelativePath)
        let libjliURL = extractedRoot.appendingPathComponent(runtime.libjliRelativePath)
        var keyDylibURLs: [URL] = [libjvmURL, libjliURL]
        let libjavaURL = extractedRoot.appendingPathComponent("lib/libjava.dylib")
        if fileManager.fileExists(atPath: libjavaURL.path) {
            keyDylibURLs.append(libjavaURL)
        }
        let notes = "v0.3.5 R2.1：内置 JRE（\(runtime.relativeDirectory)，\(runtime.expectedVersion)）已进入 JNI/JLI 自检链路（libjvm=\(runtime.libjvmRelativePath)、libjli=\(runtime.libjliRelativePath)）；v0.3.6 R2.2 起同一 JLI 链路新增图形桥自检（第一方 JNI 桥 Runtime/bridge/libfclcebridge.dylib：7 库 dlopen/符号探测 + MetalANGLE EGL 初始化探测 + JVM 内 native→Java 输入回环自检，未真机验证；不创建表面/GL 上下文、不注入游戏）；真机需 TrollStore/StikDebug 等侧载并开启 JIT/TX 才可能加载 libjvm；模拟器与无 JIT 环境会失败；未真机验证，本版仍不能进游戏，游戏启动/图形表面与输入注入未接通"
        return JreDeploymentPlan(
            assetIdentifier: "bundled-java-\(major.rawValue)",
            supportRoot: root,
            runtimeRoot: runtimeRoot,
            archiveURL: runtimeRoot.appendingPathComponent("bundled-java-\(major.rawValue)-archive-not-present"),
            extractedRoot: extractedRoot,
            keyDylibURLs: keyDylibURLs,
            requiresJIT: true,
            sandboxNotes: notes
        )
    }

    // MARK: - JVM / JLI 参数（纯函数）

    /// 纯函数：在 baseline JVM 参数后追加 `-Djava.home=<javaHome>`（baseline 已含 `-Djava.home=` 则不重复），
    /// 过滤空参数；若提供非空 `classpath` 则追加 `-cp`、`classpath`（及非空 `mainClass`）。
    static func jvmArguments(
        baseline: [String],
        javaHome: String,
        classpath: String? = nil,
        mainClass: String? = nil
    ) -> [String] {
        var result = baseline.filter { !$0.isEmpty }
        let trimmedHome = javaHome.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasJavaHome = result.contains { $0.hasPrefix("-Djava.home=") }
        if !trimmedHome.isEmpty && !hasJavaHome {
            result.append("-Djava.home=\(trimmedHome)")
        }
        let trimmedClasspath = classpath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedMainClass = mainClass?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedClasspath.isEmpty {
            result.append("-cp")
            result.append(trimmedClasspath)
            if !trimmedMainClass.isEmpty {
                result.append(trimmedMainClass)
            }
        } else if !trimmedMainClass.isEmpty {
            result.append(trimmedMainClass)
        }
        return result
    }

    /// 纯函数：JLI_Launch 参数列表（**不含 argv[0]**）。
    /// 固定顺序：`-Djava.home=<javaHome>`、`-Xmx256m`、`-cp`、`classpathDirectory`、`mainClass`，
    /// 再按传入顺序追加非空 `extra`。
    /// `executableName` 仅用于与 argv[0] 约定对齐显示，本函数按契约不返回 argv[0]。
    static func jliLaunchArguments(
        executableName: String = "fclce-jli",
        classpathDirectory: String,
        mainClass: String,
        javaHome: String,
        extra: [String] = []
    ) -> [String] {
        _ = executableName
        var args: [String] = []
        let trimmedHome = javaHome.trimmingCharacters(in: .whitespacesAndNewlines)
        args.append("-Djava.home=\(trimmedHome)")
        args.append("-Xmx256m")
        args.append("-cp")
        args.append(classpathDirectory.trimmingCharacters(in: .whitespacesAndNewlines))
        args.append(mainClass.trimmingCharacters(in: .whitespacesAndNewlines))
        for item in extra {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                continue
            }
            // 固定顺序已包含 -Djava.home=，跳过 extra 中重复的 -Djava.home= 参数。
            if trimmed.hasPrefix("-Djava.home=") {
                continue
            }
            args.append(item)
        }
        return args
    }

    /// 纯函数：图形桥自检程序参数（v0.3.6 R2.2）。
    /// 返回 `["--runtime-root=<去空白后的 Runtime 目录>"]`；空串 / 纯空白返回 `[]`（不猜默认路径）。
    static func graphicsBridgeProgramArguments(runtimeRoot: String) -> [String] {
        let trimmed = runtimeRoot.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return []
        }
        return ["--runtime-root=\(trimmed)"]
    }

    /// 纯函数：完整 argv（含 `argv[0] = executableName`）。
    static func jliArgv(
        executableName: String = "fclce-jli",
        classpathDirectory: String,
        mainClass: String,
        javaHome: String,
        extra: [String] = []
    ) -> [String] {
        let head = executableName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = head.isEmpty ? "fclce-jli" : head
        return [name] + jliLaunchArguments(
            executableName: name,
            classpathDirectory: classpathDirectory,
            mainClass: mainClass,
            javaHome: javaHome,
            extra: extra
        )
    }
}
