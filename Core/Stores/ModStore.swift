import Foundation
import Combine

/// 模组元数据索引；字典键为实例 identifier。
final class ModStore: ObservableObject {
    @Published private(set) var grouped: [String: [ModInfo]] = [:]

    private let location: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(location: URL = Paths.modsIndex) {
        self.location = location
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.encoder = enc
        self.decoder = dec
        loadSilently()
    }

    func list(profileId: String) -> [ModInfo] { grouped[profileId] ?? [] }

    /// 批量应用模组启停变更（含物理 .disabled 重命名，M-01）。
    func apply(profileId: String, changes: [ModInfo]) throws {
        grouped[profileId] = changes
        try persist()
        try syncPhysicalState(profileId: profileId, changes: changes)
    }

    func upsert(_ mod: ModInfo, profileId: String) throws {
        var current = grouped[profileId] ?? []
        if let index = current.firstIndex(where: { $0.identifier == mod.identifier }) {
            current[index] = mod
        } else {
            current.append(mod)
        }
        grouped[profileId] = current
        try persist()
    }

    func remove(identifier: String, profileId: String) throws {
        grouped[profileId]?.removeAll { $0.identifier == identifier }
        try persist()
    }

    func toggleFavorite(identifier: String, profileId: String) throws {
        guard let index = grouped[profileId]?.firstIndex(where: { $0.identifier == identifier }) else { return }
        grouped[profileId]?[index].isFavorite.toggle()
        try persist()
    }

    /// 扫描结果摘要（M-01/M-05，v0.3.1）。
    struct ScanReport: Equatable {
        var directoryPath: String = ""
        var fileCount: Int = 0
        var parsedCount: Int = 0
        var unparsedCount: Int = 0
        var addedCount: Int = 0
        var updatedCount: Int = 0
        var keptIndexCount: Int = 0
    }

    /// 扫描 `mods/` 目录下的 `.jar` / `.jar.disabled`（M-01/M-05，v0.3.1）：
    /// - 能解析清单（fabric/quilt/forge/neoforge/mcmod.info）则写入真实 id/版本/简介/必需依赖；
    /// - 无法解析时按文件名列出并标 `未解析`（不伪造元数据）；
    /// - 合并已有索引条目，避免刷新丢失历史数据。
    func scanDirectory(profileId: String) -> Result<ScanReport, FclError> {
        let folder = Paths.modsDirectory(profileId: profileId)
        let manager = FileManager.default
        guard manager.fileExists(atPath: folder.path) else {
            return .failure(FclError.make("MOD_DIR_MISSING", "未找到模组目录：\(folder.path)（可先创建实例或导入模组）"))
        }
        let contents: [URL]
        do {
            contents = try manager.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return .failure(FclError.make("MOD_DIR_UNREADABLE", "无法读取模组目录", underlying: error))
        }
        let jarFiles = contents.filter { url in
            let lower = url.lastPathComponent.lowercased()
            return url.pathExtension.lowercased() == "jar" || lower.hasSuffix(".jar.disabled")
        }.sorted { $0.lastPathComponent < $1.lastPathComponent }

        var report = ScanReport(directoryPath: folder.path, fileCount: jarFiles.count)
        var scanned: [ModInfo] = []

        for file in jarFiles {
            let lower = file.lastPathComponent.lowercased()
            let isActive = !lower.hasSuffix(".disabled")
            let baseName = lower.hasSuffix(".jar.disabled")
                ? String(file.lastPathComponent.dropLast(".disabled".count))
                : file.lastPathComponent
            let strippedName = baseName.lowercased().hasSuffix(".jar")
                ? String(baseName.dropLast(4))
                : baseName
            let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)

            switch ModManifestParser.parseJar(at: file) {
            case .success(let parsed):
                report.parsedCount += 1
                let identifier = parsed.modId.isEmpty ? "file:\(baseName)" : parsed.modId
                let displayName = parsed.name.isEmpty
                    ? (parsed.modId.isEmpty ? strippedName : parsed.modId)
                    : parsed.name
                scanned.append(ModInfo(
                    identifier: identifier,
                    fileName: baseName,
                    displayName: displayName,
                    versionLabel: parsed.version.isEmpty ? "未知" : parsed.version,
                    targetMinecraft: "",
                    loader: loaderFlavor(for: parsed),
                    requiredBy: parsed.requiredDependencies,
                    conflictingWith: [],
                    isActive: isActive,
                    fileSize: size,
                    summary: parsed.description,
                    sourceTag: "扫描·\(parsed.manifestKind)"
                ))
            case .failure:
                report.unparsedCount += 1
                scanned.append(ModInfo(
                    identifier: "file:\(baseName)",
                    fileName: baseName,
                    displayName: strippedName,
                    versionLabel: "未解析",
                    targetMinecraft: "",
                    loader: .plain,
                    requiredBy: [],
                    conflictingWith: [],
                    isActive: isActive,
                    fileSize: size,
                    summary: "未能解析 jar 内清单（fabric/quilt/forge/neoforge/mcmod.info 均缺失或损坏）",
                    sourceTag: "扫描·未解析"
                ))
            }
        }

        let current = grouped[profileId] ?? []
        var existingByIdentifier: [String: ModInfo] = [:]
        for mod in current { existingByIdentifier[mod.identifier] = mod }

        var next: [ModInfo] = []
        var seen = Set<String>()
        for var mod in scanned {
            guard !seen.contains(mod.identifier) else { continue }
            seen.insert(mod.identifier)
            if let old = existingByIdentifier[mod.identifier] {
                mod.displayNameLocalized = old.displayNameLocalized
                mod.emojiTag = old.emojiTag
                mod.isFavorite = old.isFavorite
                report.updatedCount += 1
            } else {
                report.addedCount += 1
            }
            next.append(mod)
        }
        // 保留索引中未被本次扫描覆盖的条目（例如历史导入但文件不在 mods/ 的数据）。
        for mod in current where !seen.contains(mod.identifier) {
            next.append(mod)
            report.keptIndexCount += 1
        }

        grouped[profileId] = next
        do {
            try persist()
        } catch {
            return .failure(FclError.make("MOD_INDEX_SAVE_FAILED", "写入模组索引失败", underlying: error))
        }
        return .success(report)
    }

    /// 清单/格式 → 加载器枚举映射（纯函数）。
    func loaderFlavor(for parsed: ModManifestParser.Parsed) -> LauncherProfile.LoaderFlavor {
        if parsed.loaders.contains("neoforge") { return .neoforge }
        if parsed.loaders.contains("quilt") { return .quilt }
        if parsed.loaders.contains("fabric") { return .fabric }
        if parsed.loaders.contains("forge") { return .forge }
        return .plain
    }

    /// 导出模组清单文本（M-09）。
    func exportManifest(profileId: String) -> String {
        let mods = list(profileId: profileId)
        let enabled = mods.filter { $0.isActive }.map { $0.preferredName }
        let disabled = mods.filter { !$0.isActive }.map { $0.preferredName }
        return "已启用：\n\(enabled.joined(separator: "\n"))\n\n已禁用：\n\(disabled.joined(separator: "\n"))"
    }

    /// 物理层：根据 isActive 切换 .jar / .jar.disabled 文件名（骨架，落盘到 mods 目录）。
    private func syncPhysicalState(profileId: String, changes: [ModInfo]) throws {
        let folder = Paths.modsDirectory(profileId: profileId)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        for mod in changes {
            let activeName = mod.fileName.hasSuffix(".disabled")
                ? String(mod.fileName.dropLast(".disabled".count))
                : mod.fileName
            let baseURL = folder.appendingPathComponent(activeName)
            let disabledURL = folder.appendingPathComponent(activeName + ".disabled")
            let from = mod.isActive ? disabledURL : baseURL
            let to = mod.isActive ? baseURL : disabledURL
            if FileManager.default.fileExists(atPath: from.path) && !FileManager.default.fileExists(atPath: to.path) {
                try FileManager.default.moveItem(at: from, to: to)
            }
        }
    }

    private func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        grouped = (try? decoder.decode([String: [ModInfo]].self, from: data)) ?? [:]
    }

    private func persist() throws {
        let data = try encoder.encode(grouped)
        try AtomicFile.write(data, to: location)
    }
}
