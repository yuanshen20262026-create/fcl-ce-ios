import Foundation
import Combine

/// 资源包扫描/索引仓库（R-01~R-03）。
/// v0.3.2：`scanDirectory()` 真实扫描 `resourcepacks/` 下的目录与 zip（经 `ResourcePackScanner`），
/// 合并索引保留既有条目的 identifier / isEnabled / isFavorite，不丢未在磁盘出现的索引条目。
final class ResourcePackStore: JSONStore<ResourcePack> {
    /// 一次扫描的合并报告。
    struct ScanReport: Equatable {
        var rootPath: String = ""
        var scannedCount: Int = 0
        var directoryCount: Int = 0
        var zipCount: Int = 0
        var parsedManifestCount: Int = 0
        var fallbackCount: Int = 0
        var addedCount: Int = 0
        var updatedCount: Int = 0
        var keptCount: Int = 0
        var emptyDirectory: Bool = false
    }

    init() {
        super.init(location: Paths.resourcePacksIndex)
    }

    func list() -> [ResourcePack] { items }

    /// 扫描资源包目录并与索引合并（保留 identifier / isEnabled 等既有字段）。
    func scanDirectory() -> Result<ScanReport, FclError> {
        switch ResourcePackScanner.scan(root: Paths.resourcePacksRoot) {
        case .failure(let error):
            return .failure(error)
        case .success(let result):
            var existingByFile: [String: ResourcePack] = [:]
            for item in items where existingByFile[item.fileName] == nil {
                existingByFile[item.fileName] = item
            }
            var report = ScanReport(
                rootPath: result.rootPath,
                scannedCount: result.entries.count,
                directoryCount: result.directoryCount,
                zipCount: result.zipCount,
                parsedManifestCount: result.parsedManifestCount,
                fallbackCount: result.fallbackCount,
                emptyDirectory: result.emptyDirectory
            )
            var merged: [ResourcePack] = []
            var seenFiles = Set<String>()
            for entry in result.entries {
                guard !seenFiles.contains(entry.fileName) else { continue }
                seenFiles.insert(entry.fileName)
                var pack: ResourcePack
                if let existing = existingByFile[entry.fileName] {
                    pack = existing
                    report.updatedCount += 1
                } else {
                    pack = ResourcePack(
                        identifier: UUID().uuidString,
                        fileName: entry.fileName,
                        displayName: entry.displayName,
                        fileSize: entry.fileSize
                    )
                    report.addedCount += 1
                }
                pack.fileName = entry.fileName
                pack.displayName = entry.displayName
                pack.fileSize = entry.fileSize
                pack.packFormat = entry.packFormat
                pack.packDescription = entry.packDescription.isEmpty ? nil : entry.packDescription
                pack.isDirectory = entry.isDirectory
                pack.iconNote = entry.iconNote.isEmpty ? nil : entry.iconNote
                pack.scanNote = entry.scanNote
                pack.sourceTag = "扫描"
                merged.append(pack)
            }
            for item in items where !seenFiles.contains(item.fileName) {
                var kept = item
                kept.sourceTag = "索引"
                merged.append(kept)
                report.keptCount += 1
            }
            items = merged.sorted { $0.displayName < $1.displayName }
            do {
                try persist()
            } catch {
                return .failure(FclError.make("RESOURCEPACK_INDEX_SAVE_FAILED", "写入资源包索引失败", underlying: error))
            }
            return .success(report)
        }
    }

    /// 扫描资源包目录，增量合并索引（兼容既有调用方；失败保持原索引不变）。
    @discardableResult
    func scan() -> [ResourcePack] {
        _ = scanDirectory()
        return items
    }

    func toggle(identifier: String) throws {
        guard let index = items.firstIndex(where: { $0.identifier == identifier }) else { return }
        items[index].isEnabled.toggle()
        try persist()
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}
