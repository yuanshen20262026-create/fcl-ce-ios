import Foundation

/// assetIndex 的存在性/解析状态（只读扫描结果，不下载、不校验 SHA-1）。
enum AssetIndexStatus: Equatable {
    case noAssetIndexDeclared
    case indexFileMissing(indexID: String)
    case indexFilePresent(indexID: String, objectCount: Int?)
    case indexParseFailed(indexID: String, reason: String)

    /// 人类可读摘要。
    var summary: String {
        switch self {
        case .noAssetIndexDeclared:
            return "未声明 assetIndex"
        case .indexFileMissing(let indexID):
            return "缺失（\(indexID).json）"
        case .indexFilePresent(let indexID, let objectCount):
            if let objectCount = objectCount {
                return "存在（\(indexID)，\(objectCount) 个对象）"
            }
            return "存在（\(indexID)）"
        case .indexParseFailed(let indexID, let reason):
            return "解析失败（\(indexID)：\(reason)）"
        }
    }

    /// 是否已就绪（索引文件存在且可解析或至少存在计数）。
    var isPresent: Bool {
        switch self {
        case .indexFilePresent:
            return true
        case .noAssetIndexDeclared, .indexFileMissing, .indexParseFailed:
            return false
        }
    }
}

/// 单个已安装版本的只读扫描摘要。
struct InstalledVersionSummary: Equatable {
    var id: String
    var versionType: String? = nil
    var jsonPath: String
    var clientJarExists: Bool = false
    var expectedJarCount: Int = 0
    var presentJarCount: Int = 0
    var missingJarCount: Int = 0
    var librariesComplete: Bool = false
    var nativesCount: Int = 0
    var assetIndexStatus: AssetIndexStatus = .noAssetIndexDeclared
    var parseError: String? = nil
    var warnings: [String] = []

    /// 资源是否齐备：解析成功 + client jar 存在 + 依赖库无缺件 + assetIndex 存在。
    var isFullyReady: Bool {
        guard parseError == nil else { return false }
        return clientJarExists && librariesComplete && assetIndexStatus.isPresent
    }

    /// 单行摘要（供自检页逐版本展示）。
    func summaryLine() -> String {
        if let parseError = parseError {
            return "\(id)：解析失败 — \(parseError)"
        }
        let jarText = clientJarExists ? "有" : "缺"
        let libText = "依赖库 \(presentJarCount)/\(expectedJarCount)\(missingJarCount > 0 ? "（缺 \(missingJarCount)）" : "")"
        let readiness = isFullyReady ? "资源齐备" : "未齐备"
        return "\(id)：client.jar=\(jarText) · \(libText) · assetIndex=\(assetIndexStatus.summary) · natives=\(nativesCount) · \(readiness)"
    }
}

/// M5 沙盒只读扫描结果。
struct LocalScanResult: Equatable {
    var versionsDirectoryPath: String
    var versionsDirectoryExists: Bool
    var versions: [InstalledVersionSummary] = []
    var scanWarnings: [String] = []
    var scannedAt: Date = Date()

    /// 资源齐备的版本数。
    var readyVersionCount: Int {
        return versions.filter { $0.isFullyReady }.count
    }

    /// 一行统计摘要。
    func summary() -> String {
        return "版本数=\(versions.count) 资源齐备=\(readyVersionCount) 扫描告警=\(scanWarnings.count)（只读扫描，不下载、不校验 SHA-1、不启动游戏）"
    }

    /// 诚实提示：目录不存在属正常状态（非错误）。
    func honestNotice() -> String {
        if !versionsDirectoryExists {
            return "未发现 .minecraft/versions 目录：尚未部署真实版本，属正常状态（非错误）"
        }
        if versions.isEmpty {
            return "已发现 .minecraft/versions 目录，但没有可解析的版本（详见扫描告警）"
        }
        return "只读扫描完成：\(versions.count) 个版本目录，其中 \(readyVersionCount) 个资源齐备；未下载、未校验 SHA-1、未启动游戏"
    }
}

/// M5 真实沙盒只读扫描：读取 `Paths.applicationSupportRoot/.minecraft/versions/*/<id>.json`，
/// 复用既有 `VersionJsonLoader` / `ClasspathBuilder` / `AssetIndexLoader` / `MinecraftDirectoryLayout`。
/// 约束：只读（不创建目录、不写文件、不下载）、不抛错、不崩溃；所有失败进 `warnings` / `parseError`。
/// 扫描成功也不代表真机已验证（`minecraftChainStatus` 仍恒 `.codeReadyUnverified`）。
enum MinecraftLocalScanner {
    /// 扫描本地 `.minecraft/versions` 目录。
    /// - Parameters:
    ///   - layout: 沙盒目录布局（默认 `Paths.applicationSupportRoot/.minecraft`）。
    ///   - platform: 规则求值平台上下文（默认 `.iosBeta`）。
    ///   - fileManager: 文件管理器（默认 `.default`，可注入测试）。
    /// - Returns: 确定性排序（按版本目录名）的只读扫描结果。
    static func scan(
        layout: MinecraftDirectoryLayout = .defaultLayout,
        platform: PlatformContext = .iosBeta,
        fileManager: FileManager = .default
    ) -> LocalScanResult {
        let versionsDirectory = layout.versionsDirectory
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: versionsDirectory.path, isDirectory: &isDirectory)
        guard exists, isDirectory.boolValue else {
            return LocalScanResult(
                versionsDirectoryPath: versionsDirectory.path,
                versionsDirectoryExists: false,
                versions: [],
                scanWarnings: [],
                scannedAt: Date()
            )
        }

        var scanWarnings: [String] = []
        let subdirectories: [URL]
        do {
            subdirectories = try fileManager.contentsOfDirectory(
                at: versionsDirectory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            scanWarnings.append("读取 versions 目录失败：\(error.localizedDescription)")
            return LocalScanResult(
                versionsDirectoryPath: versionsDirectory.path,
                versionsDirectoryExists: true,
                versions: [],
                scanWarnings: scanWarnings,
                scannedAt: Date()
            )
        }

        var summaries: [InstalledVersionSummary] = []
        let sortedDirectories = subdirectories.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for directory in sortedDirectories {
            var directoryFlag: ObjCBool = false
            guard fileManager.fileExists(atPath: directory.path, isDirectory: &directoryFlag),
                  directoryFlag.boolValue else {
                continue
            }
            let versionID = directory.lastPathComponent
            let jsonURL = layout.versionJsonURL(versionID)
            guard fileManager.fileExists(atPath: jsonURL.path) else {
                scanWarnings.append("版本目录 \(versionID) 缺少 \(jsonURL.lastPathComponent)，已跳过")
                continue
            }
            summaries.append(scanVersion(
                id: versionID,
                layout: layout,
                platform: platform,
                fileManager: fileManager
            ))
        }

        return LocalScanResult(
            versionsDirectoryPath: versionsDirectory.path,
            versionsDirectoryExists: true,
            versions: summaries,
            scanWarnings: scanWarnings,
            scannedAt: Date()
        )
    }

    // MARK: - 单版本扫描

    private static func scanVersion(
        id: String,
        layout: MinecraftDirectoryLayout,
        platform: PlatformContext,
        fileManager: FileManager
    ) -> InstalledVersionSummary {
        let jsonURL = layout.versionJsonURL(id)
        var summary = InstalledVersionSummary(id: id, versionType: nil, jsonPath: jsonURL.path)

        let data: Data
        do {
            data = try Data(contentsOf: jsonURL)
        } catch {
            let message = "读取版本 JSON 失败：\(error.localizedDescription)"
            summary.parseError = message
            summary.warnings.append(message)
            return summary
        }

        switch VersionJsonLoader.load(from: data) {
        case .failure(let error):
            let message = "版本 JSON 解析失败：\(error.localizedDescription)"
            summary.parseError = message
            summary.warnings.append(message)
            return summary
        case .success(let manifest):
            summary.versionType = manifest.type
            let resolution = ClasspathBuilder.resolve(manifest: manifest, layout: layout, platform: platform)
            summary.warnings.append(contentsOf: resolution.warnings)
            summary.expectedJarCount = resolution.jars.count
            summary.nativesCount = resolution.natives.count

            let clientJarURL = layout.versionJarURL(manifest.id)
            summary.clientJarExists = fileManager.fileExists(atPath: clientJarURL.path)
            if !summary.clientJarExists {
                summary.warnings.append("缺少客户端 jar：\(clientJarURL.lastPathComponent)")
            }
            if manifest.id != id {
                summary.warnings.append("版本 JSON 的 id（\(manifest.id)）与目录名（\(id)）不一致")
            }

            var present = 0
            for entry in resolution.jars {
                if fileManager.fileExists(atPath: entry.localURL.path) {
                    present += 1
                } else {
                    summary.warnings.append("缺少依赖库 jar：\(entry.relativePath)")
                }
            }
            summary.presentJarCount = present
            summary.missingJarCount = resolution.jars.count - present
            summary.librariesComplete = summary.missingJarCount == 0
            summary.assetIndexStatus = assetIndexStatus(
                manifest: manifest,
                layout: layout,
                fileManager: fileManager
            )
            return summary
        }
    }

    // MARK: - assetIndex 状态（只读）

    private static func assetIndexStatus(
        manifest: MinecraftVersionManifest,
        layout: MinecraftDirectoryLayout,
        fileManager: FileManager
    ) -> AssetIndexStatus {
        guard let indexID = manifest.assetIndex?.id, !indexID.isEmpty else {
            return .noAssetIndexDeclared
        }
        let indexURL = layout.assetIndexJsonURL(indexID)
        guard fileManager.fileExists(atPath: indexURL.path) else {
            return .indexFileMissing(indexID: indexID)
        }
        let data: Data
        do {
            data = try Data(contentsOf: indexURL)
        } catch {
            return .indexParseFailed(
                indexID: indexID,
                reason: "读取 assetIndex 失败：\(error.localizedDescription)"
            )
        }
        switch AssetIndexLoader.load(from: data) {
        case .success(let index):
            return .indexFilePresent(indexID: indexID, objectCount: index.objects.count)
        case .failure(let error):
            return .indexParseFailed(indexID: indexID, reason: error.localizedDescription)
        }
    }
}
