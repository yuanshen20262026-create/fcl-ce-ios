import Foundation

/// 光影包目录真实扫描（SH-01，v0.3.2）：扫描 `shaderpacks/` 下的**目录与 zip 文件**，
/// 判定是否含 `shaders/` 目录结构（目录含 `shaders/` 子目录或 zip 内含 `shaders/` 条目 /
/// `shaders.properties`），可选读取 `shaders/lang/zh_cn.lang` 或 `en_us.lang` 的 `profile.*`
/// 展示名，并输出兼容提示（`iris` → 「可能需要 Iris」；`optifine` → 「OptiFine 风格」；
/// 无 shaders 目录 → 「未发现 shaders 目录」）。
/// 能力边界：
/// - 只读目录/zip 结构、`shaders.properties` 与语言文件前若干字节，不解析 GLSL 代码；
/// - 不做真实渲染期光影注入（依赖运行时）。
enum ShaderPackScanner {
    /// 扫描结果摘要。
    struct ScanResult: Equatable {
        var rootPath: String = ""
        var entries: [ScannedEntry] = []
        var directoryCount: Int = 0
        var zipCount: Int = 0
        var validShaderCount: Int = 0
        var emptyDirectory: Bool = false
    }

    /// 单个光影包扫描条目。
    struct ScannedEntry: Equatable {
        var fileName: String
        var displayName: String
        var fileSize: Int64
        var isDirectory: Bool
        var hasShaders: Bool
        var profileName: String
        var compatibilityNote: String
        var features: [String]
    }

    /// 纯函数：分析光影包结构/属性/语言文件，产出是否有效光影、展示名、特性与兼容提示。
    static func analyze(entryNames: [String], propertiesText: String, langText: String) -> (hasShaders: Bool, profileName: String, features: [String], note: String) {
        let names = entryNames.map { normalize($0) }
        let loweredNames = names.map { $0.lowercased() }
        let loweredProperties = propertiesText.lowercased()

        let hasShadersDir = loweredNames.contains(where: { $0 == "shaders" || $0.hasPrefix("shaders/") })
        let hasShadersProperties = loweredNames.contains(where: { $0 == "shaders.properties" || $0.hasSuffix("/shaders.properties") })
        let hasShaders = hasShadersDir || hasShadersProperties

        var features: [String] = []
        let hasIris = loweredNames.contains(where: { $0.contains("iris") }) || loweredProperties.contains("iris")
        let hasOptifine = loweredNames.contains(where: { $0.contains("optifine") }) || loweredProperties.contains("optifine")
        if hasIris { features.append("iris") }
        if hasOptifine { features.append("optifine") }

        var notes: [String] = []
        if !hasShaders {
            notes.append("未发现 shaders 目录")
        }
        if hasIris {
            notes.append("包含 iris 特性，可能需要 Iris")
        }
        if hasOptifine {
            notes.append("OptiFine 风格")
        }
        let profileName = parseProfileName(langText)
        return (hasShaders, profileName, features, notes.joined(separator: "；"))
    }

    /// 纯函数：读取语言文件中的 `profile.*` 展示名（取首条非空值，`profile.<n>=` 或 `profile=` 均可）。
    static func parseProfileName(_ langText: String) -> String {
        for rawLine in langText.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.hasPrefix("#"), line.hasPrefix("profile") else { continue }
            guard let equalsIndex = line.firstIndex(of: "=") else { continue }
            let key = line[..<equalsIndex].trimmingCharacters(in: .whitespaces)
            guard key.hasPrefix("profile") else { continue }
            let value = line[line.index(after: equalsIndex)...].trimmingCharacters(in: .whitespaces)
            if !value.isEmpty && !value.contains("%s") {
                return value
            }
        }
        return ""
    }

    /// 扫描光影包根目录（目录缺失/不可读返回明确 `FclError`）。
    static func scan(root: URL, fileManager: FileManager = .default) -> Result<ScanResult, FclError> {
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return .failure(FclError.make("SHADERPACKS_DIR_MISSING", "未找到光影包目录：\(root.path)"))
        }
        let children: [URL]
        do {
            children = try fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return .failure(FclError.make("SHADERPACKS_DIR_UNREADABLE", "无法读取光影包目录", underlying: error))
        }

        var result = ScanResult(rootPath: root.path)
        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true {
                result.directoryCount += 1
                let entry = scanDirectoryPack(child, fileManager: fileManager)
                if entry.hasShaders { result.validShaderCount += 1 }
                result.entries.append(entry)
            } else if child.pathExtension.lowercased() == "zip" {
                result.zipCount += 1
                let entry = scanZipPack(child)
                if entry.hasShaders { result.validShaderCount += 1 }
                result.entries.append(entry)
            }
        }
        result.emptyDirectory = result.entries.isEmpty
        return .success(result)
    }

    // MARK: - 私有

    private static func scanDirectoryPack(_ folder: URL, fileManager: FileManager) -> ScannedEntry {
        let name = folder.lastPathComponent
        let size = directoryByteSize(folder, fileManager: fileManager)
        let relativeNames = relativeEntryNames(in: folder, fileManager: fileManager)
        let propertiesText = readText(folder.appendingPathComponent("shaders.properties"))
        let zhLang = readText(shaderLangURL(folder, locale: "zh_cn"))
        let enLang = readText(shaderLangURL(folder, locale: "en_us"))
        let langText = zhLang.isEmpty ? enLang : zhLang
        let analysis = analyze(entryNames: relativeNames, propertiesText: propertiesText, langText: langText)
        let displayName = analysis.profileName.isEmpty ? name : analysis.profileName
        return ScannedEntry(
            fileName: name,
            displayName: displayName,
            fileSize: size,
            isDirectory: true,
            hasShaders: analysis.hasShaders,
            profileName: analysis.profileName,
            compatibilityNote: analysis.note,
            features: analysis.features
        )
    }

    private static func scanZipPack(_ zip: URL) -> ScannedEntry {
        let name = zip.lastPathComponent
        let size = Int64((try? zip.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        switch ArchiveService.listEntries(zip: zip) {
        case .failure(let error):
            let base = zip.deletingPathExtension().lastPathComponent
            return ScannedEntry(
                fileName: name,
                displayName: base,
                fileSize: size,
                isDirectory: false,
                hasShaders: false,
                profileName: "",
                compatibilityNote: "未发现 shaders 目录（zip 读取失败：\(error.reason)）",
                features: []
            )
        case .success(let names):
            let normalized = names.map { normalize($0) }
            var wanted: Set<String> = []
            let langCandidates = ["shaders/lang/zh_cn.lang", "shaders/lang/en_us.lang"]
            for candidate in langCandidates where normalized.contains(candidate) {
                wanted.insert(candidate)
            }
            for candidate in normalized where candidate.hasSuffix("shaders.properties") {
                wanted.insert(candidate)
            }
            var propertiesText = ""
            var zhLang = ""
            var enLang = ""
            if !wanted.isEmpty {
                if case .success(let entries) = ArchiveService.readEntries(zip: zip, names: wanted, maximumBytes: 256 * 1024) {
                    propertiesText = entries["shaders.properties"].flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    zhLang = entries["shaders/lang/zh_cn.lang"].flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    enLang = entries["shaders/lang/en_us.lang"].flatMap { String(data: $0, encoding: .utf8) } ?? ""
                }
            }
            let langText = zhLang.isEmpty ? enLang : zhLang
            let analysis = analyze(entryNames: normalized, propertiesText: propertiesText, langText: langText)
            let base = zip.deletingPathExtension().lastPathComponent
            let displayName = analysis.profileName.isEmpty ? base : analysis.profileName
            return ScannedEntry(
                fileName: name,
                displayName: displayName,
                fileSize: size,
                isDirectory: false,
                hasShaders: analysis.hasShaders,
                profileName: analysis.profileName,
                compatibilityNote: analysis.note,
                features: analysis.features
            )
        }
    }

    private static func relativeEntryNames(in folder: URL, fileManager: FileManager) -> [String] {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let prefix = folder.path.hasSuffix("/") ? folder.path : folder.path + "/"
        var names: [String] = []
        var count = 0
        while let url = enumerator.nextObject() as? URL {
            count += 1
            if count > 2000 { break }
            let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            guard isFile else { continue }
            let path = url.path
            guard path.hasPrefix(prefix) else { continue }
            names.append(String(path.dropFirst(prefix.count)))
        }
        return names
    }

    private static func shaderLangURL(_ folder: URL, locale: String) -> URL {
        folder.appendingPathComponent("shaders", isDirectory: true)
            .appendingPathComponent("lang", isDirectory: true)
            .appendingPathComponent("\(locale).lang")
    }

    private static func readText(_ url: URL) -> String {
        guard let data = AtomicFile.readIfExists(from: url), data.count <= 512 * 1024 else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func normalize(_ name: String) -> String {
        var value = name
        while value.hasPrefix("./") {
            value = String(value.dropFirst(2))
        }
        while value.hasPrefix("/") {
            value = String(value.dropFirst(1))
        }
        return value
    }

    private static func directoryByteSize(_ folder: URL, fileManager: FileManager) -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        while let url = enumerator.nextObject() as? URL {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }
}
