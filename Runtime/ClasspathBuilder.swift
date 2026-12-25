import Foundation

/// 规则展开的目标平台上下文（iOS Beta 近似：按 `osx` 匹配 natives 与 rules.os.name）。
struct PlatformContext: Equatable {
    var osName: String
    var osArch: String
    var features: [String: Bool]

    /// iOS 侧载 Beta 近似平台；macOS natives 在 iOS arm64 上的可用性须 V9 真机校验。
    static let iosBeta = PlatformContext(osName: "osx", osArch: "aarch64", features: [:])
}

/// 单条 classpath / natives 条目（纯路径规划，不检查文件存在性）。
struct ClasspathEntry: Equatable {
    var relativePath: String
    var localURL: URL
    var sha1: String? = nil
    var origin: String
}

/// Classpath 与 natives 展开结果（确定性排序，含告警与规则剔除计数）。
struct ClasspathResolution: Equatable {
    var jars: [ClasspathEntry] = []
    var natives: [ClasspathEntry] = []
    var clientJarURL: URL
    var warnings: [String] = []
    var omittedByRules: Int = 0

    /// 确定性拼接 `-cp` 字符串：客户端 jar 在前，随后按 relativePath 字典序排列的库 jar。
    func classpathString(separator: String = ":") -> String {
        let paths = [clientJarURL.path] + jars.map { $0.localURL.path }
        return paths.joined(separator: separator)
    }

    /// 人类可读摘要（明确 Beta 近似，未检查存在性）。
    func summary() -> String {
        return "jars=\(jars.count) natives=\(natives.count) omittedByRules=\(omittedByRules) " +
            "warnings=\(warnings.count)（纯路径规划，未检查文件存在性）"
    }
}

/// M5 Classpath / natives 规则展开与确定性排序（纯函数，无文件 I/O）。
enum ClasspathBuilder {
    /// 按规则过滤并展开 classpath、natives、客户端 jar。
    /// - Parameters:
    ///   - manifest: 版本 JSON 模型。
    ///   - layout: `.minecraft` 沙盒布局。
    ///   - platform: 目标平台上下文（iOS Beta 用 `.iosBeta`）。
    /// - Returns: 确定性排序后的 `ClasspathResolution`。
    static func resolve(
        manifest: MinecraftVersionManifest,
        layout: MinecraftDirectoryLayout,
        platform: PlatformContext
    ) -> ClasspathResolution {
        var jars: [ClasspathEntry] = []
        var natives: [ClasspathEntry] = []
        var warnings: [String] = []
        var omittedByRules = 0

        for library in manifest.libraries {
            let decision = evaluateRules(library.rules, platform: platform, warnings: &warnings)
            if !decision.allowed {
                omittedByRules += 1
                continue
            }

            // 主 artifact：优先 downloads.artifact.path，否则由 Maven 坐标推导。
            let artifact = library.downloads?.artifact
            let artifactPath: String
            if let explicitPath = artifact?.path, !explicitPath.isEmpty {
                artifactPath = explicitPath
            } else {
                artifactPath = coordinateToPath(library.name)
            }
            if !artifactPath.isEmpty {
                jars.append(ClasspathEntry(
                    relativePath: artifactPath,
                    localURL: layout.libraryJarURL(artifactPath),
                    sha1: artifact?.sha1,
                    origin: "library:\(library.name)"
                ))
            }

            // natives：按平台的 osName 查 classifier，再查 downloads.classifiers。
            if let nativeClassifiers = library.natives, !nativeClassifiers.isEmpty {
                let classifierKey = nativeClassifiers[platform.osName]
                    ?? nativeClassifiers.first(where: { $0.key.lowercased() == platform.osName.lowercased() })?.value
                if let classifierKey = classifierKey {
                    let classifierSpec = library.downloads?.classifiers?[classifierKey]
                    let nativePath: String
                    if let path = classifierSpec?.path, !path.isEmpty {
                        nativePath = path
                    } else {
                        let base = coordinateToPath(library.name)
                        nativePath = base.hasSuffix(".jar")
                            ? String(base.dropLast(4)) + "-\(classifierKey).jar"
                            : base + "-\(classifierKey).jar"
                    }
                    natives.append(ClasspathEntry(
                        relativePath: nativePath,
                        localURL: layout.libraryJarURL(nativePath),
                        sha1: classifierSpec?.sha1,
                        origin: "natives:\(library.name)#\(classifierKey)"
                    ))
                } else {
                    warnings.append("未找到 \(platform.osName) 的 natives classifier：\(library.name)")
                }
            }
        }

        jars = deduplicateAndSort(jars)
        natives = deduplicateAndSort(natives)
        warnings.append("Beta 近似：iOS 无官方 natives classifier，按 \(platform.osName) 近似匹配；macOS natives 在 iOS arm64 上的可用性须 V9 真机校验")

        return ClasspathResolution(
            jars: jars,
            natives: natives,
            clientJarURL: layout.versionJarURL(manifest.id),
            warnings: warnings,
            omittedByRules: omittedByRules
        )
    }

    /// 把 Maven 坐标 `group:artifact:version` 转为相对路径 `group/artifact/version/artifact-version.jar`。
    static func coordinateToPath(_ coordinate: String) -> String {
        let parts = coordinate.split(separator: ":", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return coordinate }
        let group = parts[0].replacingOccurrences(of: ".", with: "/")
        let artifact = parts[1]
        let version = parts.count > 2 ? parts[2] : "unknown"
        return "\(group)/\(artifact)/\(version)/\(artifact)-\(version).jar"
    }

    /// 规则求值（供 ClasspathBuilder 与 LaunchService 复用，保证规则语义一致）。
    /// 含 `features` 的条件保守不匹配并记 warning；未知 action 记 warning 且不启用。
    static func evaluateRules(
        _ rules: [LibraryRule]?,
        platform: PlatformContext,
        warnings: inout [String]
    ) -> (allowed: Bool, omitted: Bool) {
        guard let rules = rules, !rules.isEmpty else {
            return (true, false)
        }
        var allowed = false
        for rule in rules {
            if let features = rule.features, !features.isEmpty {
                warnings.append("含 features 的规则保守不启用：\(features.joined(separator: ","))")
                continue
            }
            if let os = rule.os {
                if let name = os.name, name.lowercased() != platform.osName.lowercased() {
                    continue
                }
                if let arch = os.arch, !archMatches(arch, platform.osArch) {
                    continue
                }
            }
            switch rule.action.lowercased() {
            case "allow":
                allowed = true
            case "disallow":
                allowed = false
            default:
                warnings.append("不支持的规则 action：\(rule.action)")
            }
        }
        return (allowed, !allowed)
    }

    /// 仅返回是否允许（LaunchService 展开条件游戏参数用）。
    static func isRuleAllowed(
        _ rules: [LibraryRule],
        platform: PlatformContext,
        warnings: inout [String]
    ) -> Bool {
        return evaluateRules(rules, platform: platform, warnings: &warnings).allowed
    }

    // MARK: - 私有实现

    private static func deduplicateAndSort(_ entries: [ClasspathEntry]) -> [ClasspathEntry] {
        var seen = Set<String>()
        var unique: [ClasspathEntry] = []
        for entry in entries where seen.insert(entry.relativePath).inserted {
            unique.append(entry)
        }
        return unique.sorted { $0.relativePath < $1.relativePath }
    }

    private static func archMatches(_ ruleArch: String, _ platformArch: String) -> Bool {
        let rule = ruleArch.lowercased()
        let platform = platformArch.lowercased()
        if rule == platform { return true }
        if (rule == "aarch64" && platform == "arm64") || (rule == "arm64" && platform == "aarch64") {
            return true
        }
        if (rule == "x86_64" && platform == "amd64") || (rule == "amd64" && platform == "x86_64") {
            return true
        }
        return false
    }
}
