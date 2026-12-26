import Foundation

/// 模组清单本地解析器（M-05，v0.3.1）：纯 Swift、确定性、可离线断言。
/// 支持公开清单格式：`fabric.mod.json`、`quilt.mod.json`、`META-INF/mods.toml`、
/// `META-INF/neoforge.mods.toml`、`mcmod.info`。
/// 能力边界（诚实声明）：
/// - jar 内条目读取复用 `ArchiveService.readEntries`（系统 Compression.framework 解 raw deflate），
///   inflate 运行时正确性仍待真机确认；不支持 ZIP64 与加密条目；
/// - TOML 只解析模组清单所需子集（`[[mods]]` / `[[dependencies.*]]` 键值、三引号多行字符串、
///   布尔）；不解析依赖约束表达式语义，只保留原始约束字符串；
/// - 依赖列表过滤平台标识（minecraft / forge / neoforge / fabricloader / quilt_loader 等），
///   避免依赖检查把平台本身误报为缺失前置。
enum ModManifestParser {
    /// 解析结果（公开清单字段的并集）。
    struct Parsed: Equatable {
        var modId: String = ""
        var name: String = ""
        var version: String = ""
        var description: String = ""
        var loaders: [String] = []
        var requiredDependencies: [String] = []
        var manifestKind: String = ""
        var manifestPath: String = ""
    }

    /// 候选清单路径（按优先级，与常见加载器一致）。
    static let candidatePaths: [String] = [
        "fabric.mod.json",
        "quilt.mod.json",
        "META-INF/neoforge.mods.toml",
        "META-INF/mods.toml",
        "mcmod.info"
    ]

    /// 平台自身标识（不当作缺失前置模组）。
    static let platformIdentifiers: Set<String> = [
        "minecraft", "java", "fabricloader", "fabric-loader", "quilt_loader",
        "quiltloader", "forge", "neoforge", "javafml", "lowcodefml"
    ]

    // MARK: - 纯函数文本解析入口

    /// 按清单文件名解析文本；未知文件名时按内容兜底推断。失败返回 nil（不伪造结果）。
    static func parseManifest(path: String, text: String) -> Parsed? {
        let lower = path.lowercased()
        if lower.hasSuffix("fabric.mod.json") {
            return parseFabric(text, path: path)
        }
        if lower.hasSuffix("quilt.mod.json") {
            return parseQuilt(text, path: path)
        }
        if lower.hasSuffix("neoforge.mods.toml") {
            return parseToml(text, kind: "neoforge", path: path)
        }
        if lower.hasSuffix("mods.toml") {
            return parseToml(text, kind: "forge", path: path)
        }
        if lower.hasSuffix("mcmod.info") {
            return parseMcmodInfo(text, path: path)
        }
        // 未知名兜底：先试 fabric 形态，再试 mcmod.info 数组，再试 TOML。
        if let fabric = parseFabric(text, path: path) { return fabric }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("["),
           let legacy = parseMcmodInfo(text, path: path) {
            return legacy
        }
        if text.contains("[[mods]]") {
            return parseToml(text, kind: "forge", path: path)
        }
        return nil
    }

    /// 解析模组 jar 内的清单（按 `candidatePaths` 优先级取第一个可解析的）。
    static func parseJar(at url: URL) -> Result<Parsed, FclError> {
        switch ArchiveService.readEntries(zip: url, names: Set(candidatePaths)) {
        case .failure(let error):
            return .failure(error)
        case .success(let entries):
            for path in candidatePaths {
                guard let data = entries[path],
                      let text = String(data: data, encoding: .utf8) else { continue }
                if let parsed = parseManifest(path: path, text: text) {
                    return .success(parsed)
                }
            }
            return .failure(FclError.make(
                "MOD_MANIFEST_NOT_FOUND",
                "jar 内未找到可解析的模组清单（fabric/quilt/forge/neoforge/mcmod.info）"
            ))
        }
    }

    // MARK: - fabric / quilt

    private static func parseFabric(_ text: String, path: String) -> Parsed? {
        guard let dict = jsonObject(text) else { return nil }
        var result = Parsed()
        result.manifestKind = "fabric"
        result.manifestPath = path
        result.modId = stringValue(dict["id"])
        result.name = stringValue(dict["name"])
        result.version = stringValue(dict["version"])
        result.description = stringValue(dict["description"])
        result.loaders = ["fabric"]
        if let depends = dict["depends"] as? [String: Any] {
            result.requiredDependencies = filterPlatformDependencies(orderedDependencies(depends))
        }
        if result.name.isEmpty { result.name = result.modId }
        return (result.modId.isEmpty && result.name.isEmpty) ? nil : result
    }

    private static func parseQuilt(_ text: String, path: String) -> Parsed? {
        guard let dict = jsonObject(text) else { return nil }
        // quilt.mod.json 可能使用 quilt_loader 段；缺失时按 fabric 结构兜底。
        guard let loader = dict["quilt_loader"] as? [String: Any] else {
            return parseFabric(text, path: path)
        }
        var result = Parsed()
        result.manifestKind = "quilt"
        result.manifestPath = path
        result.modId = stringValue(loader["id"])
        result.version = stringValue(loader["version"])
        if let metadata = loader["metadata"] as? [String: Any] {
            result.name = stringValue(metadata["name"])
            result.description = stringValue(metadata["description"])
        }
        if result.name.isEmpty { result.name = result.modId }
        result.loaders = ["quilt"]
        var deps: [String] = []
        if let depends = loader["depends"] as? [Any] {
            for item in depends {
                if let entry = item as? [String: Any] {
                    let depId = stringValue(entry["id"])
                    guard !depId.isEmpty else { continue }
                    let constraint = stringValue(entry["versions"])
                    deps.append(constraint.isEmpty ? depId : "\(depId)@\(constraint)")
                } else {
                    let depId = stringValue(item)
                    if !depId.isEmpty { deps.append(depId) }
                }
            }
        } else if let depends = loader["depends"] as? [String: Any] {
            deps = orderedDependencies(depends)
        }
        result.requiredDependencies = filterPlatformDependencies(deps)
        return result.modId.isEmpty ? nil : result
    }

    private static func orderedDependencies(_ depends: [String: Any]) -> [String] {
        return depends.keys.sorted().compactMap { key in
            let constraint = dependencyConstraint(depends[key])
            return constraint.isEmpty ? key : "\(key)@\(constraint)"
        }
    }

    private static func dependencyConstraint(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let list = value as? [String] { return list.joined(separator: "||") }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    // MARK: - mcmod.info（旧版 Forge）

    private static func parseMcmodInfo(_ text: String, path: String) -> Parsed? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []) else {
            return nil
        }
        var first: [String: Any]? = nil
        if let list = object as? [[String: Any]] {
            first = list.first
        } else if let dict = object as? [String: Any],
                  let list = dict["modList"] as? [[String: Any]] {
            first = list.first
        }
        guard let entry = first else { return nil }
        var result = Parsed()
        result.manifestKind = "mcmod_info"
        result.manifestPath = path
        result.modId = stringValue(entry["modid"])
        if result.modId.isEmpty { result.modId = stringValue(entry["modId"]) }
        result.name = stringValue(entry["name"])
        result.version = stringValue(entry["version"])
        result.description = stringValue(entry["description"])
        result.loaders = ["forge"]
        var deps: [String] = []
        if let list = entry["dependencies"] as? [Any] {
            for item in list {
                if let depText = item as? String {
                    if !depText.isEmpty { deps.append(depText) }
                } else if let dict = item as? [String: Any] {
                    let depId = stringValue(dict["modid"])
                    if !depId.isEmpty { deps.append(depId) }
                }
            }
        }
        result.requiredDependencies = filterPlatformDependencies(deps)
        if result.name.isEmpty { result.name = result.modId }
        return result.modId.isEmpty && result.name.isEmpty ? nil : result
    }

    // MARK: - mods.toml / neoforge.mods.toml（最小子集扫描）

    private enum TomlTarget {
        case none
        case mod
        case dependency
    }

    private static func parseToml(_ text: String, kind: String, path: String) -> Parsed? {
        let rawLines = text.components(separatedBy: CharacterSet.newlines)
        var mods: [[String: String]] = []
        var dependencies: [[String: String]] = []
        var target: TomlTarget = .none

        var captureKey = ""
        var captureTarget: TomlTarget = .none
        var captureDelimiter = "\"\"\""
        var captureLines: [String] = []

        func assign(key: String, value: String, to destination: TomlTarget) {
            switch destination {
            case .mod:
                if !mods.isEmpty { mods[mods.count - 1][key] = value }
            case .dependency:
                if !dependencies.isEmpty { dependencies[dependencies.count - 1][key] = value }
            case .none:
                break
            }
        }

        for rawLine in rawLines {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if !captureKey.isEmpty {
                if let range = line.range(of: captureDelimiter) {
                    let head = String(line[..<range.lowerBound])
                    if !head.isEmpty { captureLines.append(head) }
                    assign(key: captureKey, value: captureLines.joined(separator: "\n"), to: captureTarget)
                    captureKey = ""
                    captureLines = []
                } else {
                    captureLines.append(line)
                }
                continue
            }
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[[") && line.hasSuffix("]]") && line.count >= 4 {
                let name = String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                if name == "mods" {
                    mods.append([:])
                    target = .mod
                } else if name.hasPrefix("dependencies") {
                    dependencies.append([:])
                    target = .dependency
                } else {
                    target = .none
                }
                continue
            }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                target = .none
                continue
            }
            guard let equalsIndex = line.firstIndex(of: "=") else { continue }
            let key = unquoted(String(line[..<equalsIndex]))
            guard !key.isEmpty else { continue }
            var value = String(line[line.index(after: equalsIndex)...])
                .trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\"\"\"") || value.hasPrefix("'''") {
                let delimiter = value.hasPrefix("\"\"\"") ? "\"\"\"" : "'''"
                let rest = String(value.dropFirst(3))
                if let endRange = rest.range(of: delimiter) {
                    assign(key: key, value: String(rest[..<endRange.lowerBound]), to: target)
                } else {
                    captureKey = key
                    captureTarget = target
                    captureDelimiter = delimiter
                    captureLines = rest.isEmpty ? [] : [rest]
                }
                continue
            }
            if value.hasPrefix("\"") || value.hasPrefix("'") {
                value = unquoted(value)
            } else if let hashIndex = value.firstIndex(of: "#") {
                value = String(value[..<hashIndex]).trimmingCharacters(in: .whitespaces)
            }
            assign(key: key, value: value, to: target)
        }

        guard let first = mods.first else { return nil }
        var result = Parsed()
        result.manifestKind = kind
        result.manifestPath = path
        result.modId = first["modId"] ?? ""
        result.version = first["version"] ?? ""
        let displayName = first["displayName"] ?? first["name"] ?? ""
        result.name = displayName.isEmpty ? result.modId : displayName
        result.description = first["description"] ?? ""
        result.loaders = kind == "neoforge" ? ["neoforge"] : ["forge"]
        var deps: [String] = []
        for dependency in dependencies {
            let depId = dependency["modId"] ?? ""
            guard !depId.isEmpty else { continue }
            let mandatory = (dependency["mandatory"] ?? "true").lowercased() != "false"
            guard mandatory else { continue }
            let range = dependency["versionRange"] ?? ""
            deps.append(range.isEmpty ? depId : "\(depId)@\(range)")
        }
        result.requiredDependencies = filterPlatformDependencies(deps)
        return result.modId.isEmpty && result.name.isEmpty ? nil : result
    }

    // MARK: - 工具

    private static func jsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = object as? [String: Any] else { return nil }
        return dict
    }

    private static func stringValue(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    /// 单个依赖条目形式统一为 `id` 或 `id@约束`，并过滤平台标识。
    private static func filterPlatformDependencies(_ deps: [String]) -> [String] {
        var result: [String] = []
        for token in deps {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let base = trimmed.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: true)
                .first.map { String($0) } ?? trimmed
            let normalized = base.lowercased()
            guard !platformIdentifiers.contains(normalized) else { continue }
            if !result.contains(trimmed) { result.append(trimmed) }
        }
        return result
    }

    private static func unquoted(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespaces)
        if let first = text.first, let last = text.last, text.count >= 2 {
            if (first == "\"" && last == "\"") || (first == "'" && last == "'") {
                text = String(text.dropFirst().dropLast())
            }
        }
        return text
    }
}
