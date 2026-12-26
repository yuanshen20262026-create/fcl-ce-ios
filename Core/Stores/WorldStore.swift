import Foundation
import Combine

/// 世界存档索引；字典键为实例 identifier。
final class WorldStore: ObservableObject {
    @Published private(set) var grouped: [String: [WorldInfo]] = [:]

    private let location: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(location: URL = Paths.worldsIndex) {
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

    func list(profileId: String) -> [WorldInfo] { grouped[profileId] ?? [] }

    /// 扫描结果摘要（W-01，v0.3.1）。
    struct ScanReport: Equatable {
        var savesPath: String = ""
        var scannedCount: Int = 0
        var addedCount: Int = 0
        var updatedCount: Int = 0
        var levelDatParsedCount: Int = 0
        var fallbackNameCount: Int = 0
        var keptIndexCount: Int = 0
    }

    /// 扫描 `saves/` 并与索引合并（W-01，v0.3.1）：
    /// - 扫描到的目录：按 folderName 合并旧条目（保留 identifier / 备份计数 / 待快照标记），来源标「扫描」；
    /// - 未扫描到但索引里存在的条目：保留并标「索引」，刷新不丢失既有索引数据；
    /// - 世界名/版本来自 level.dat（失败回退目录名并写 nameSource）。
    func scanDirectory(profileId: String) -> Result<ScanReport, FclError> {
        let root = Paths.savesDirectory(profileId: profileId)
        switch WorldScanner.scan(savesRoot: root) {
        case .failure(let error):
            return .failure(error)
        case .success(let outcome):
            let current = grouped[profileId] ?? []
            var existingByFolder: [String: WorldInfo] = [:]
            for world in current { existingByFolder[world.folderName] = world }

            var report = ScanReport(
                savesPath: outcome.savesPath,
                scannedCount: outcome.entries.count,
                levelDatParsedCount: outcome.levelDatParsed,
                fallbackNameCount: outcome.fallbackCount
            )
            var next: [WorldInfo] = []
            var seenFolders = Set<String>()

            for entry in outcome.entries {
                guard !seenFolders.contains(entry.folderName) else { continue }
                seenFolders.insert(entry.folderName)
                var world: WorldInfo
                if let old = existingByFolder[entry.folderName] {
                    world = old
                    report.updatedCount += 1
                } else {
                    world = WorldInfo(
                        identifier: UUID().uuidString,
                        worldName: entry.worldName,
                        folderName: entry.folderName,
                        minecraftVersion: entry.minecraftVersion,
                        lastOpenedAt: entry.lastModified,
                        byteSize: entry.byteSize
                    )
                    report.addedCount += 1
                }
                world.worldName = entry.worldName
                world.minecraftVersion = entry.minecraftVersion
                world.byteSize = entry.byteSize
                world.difficulty = entry.difficulty
                world.sourceTag = "扫描"
                world.nameSource = entry.nameSource
                next.append(world)
            }
            // 保留索引中未被本次扫描覆盖的条目（如目录已被外部删除或手工导入的索引条目）。
            for world in current where !seenFolders.contains(world.folderName) {
                var kept = world
                kept.sourceTag = "索引"
                next.append(kept)
                report.keptIndexCount += 1
            }
            grouped[profileId] = next
            do {
                try persist()
            } catch {
                return .failure(FclError.make("WORLD_INDEX_SAVE_FAILED", "写入世界索引失败", underlying: error))
            }
            return .success(report)
        }
    }

    /// 导入世界：zip 解包落 saves/，失败明确反馈（W-02/W-04）。
    func importWorld(from source: URL, profileId: String) -> Result<WorldInfo, FclError> {
        let saves = Paths.savesDirectory(profileId: profileId)
        let scratch = Paths.tempRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        switch ArchiveService.unpack(zip: source, to: scratch) {
        case .failure(let error):
            return .failure(FclError.make("WORLD_UNPACK_FAILED", "世界存档解包失败，请确认文件为有效 zip", underlying: error))
        case .success(let files):
            // 找到含 level.dat 的一级子目录作为世界根目录。
            let worldFolder = files.first(where: { $0.lastPathComponent == "level.dat" })?.deletingLastPathComponent()
            let finalName = worldFolder?.lastPathComponent ?? source.deletingPathExtension().lastPathComponent
            let target = saves.appendingPathComponent(finalName, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: saves, withIntermediateDirectories: true, attributes: nil)
                if let folder = worldFolder {
                    try AtomicFile.replaceDirectory(at: target, with: folder)
                }
                try? FileManager.default.removeItem(at: scratch)
            } catch {
                return .failure(FclError.make("WORLD_SAVE_FAILED", "写入世界目录失败", underlying: error))
            }
            let info = WorldInfo(
                identifier: UUID().uuidString,
                worldName: finalName,
                folderName: finalName,
                minecraftVersion: "未知",
                lastOpenedAt: Date(),
                byteSize: 0
            )
            var current = grouped[profileId] ?? []
            current.append(info)
            grouped[profileId] = current
            do { try persist() } catch {
                return .failure(FclError.make("WORLD_SAVE_FAILED", "写入世界索引失败", underlying: error))
            }
            return .success(info)
        }
    }

    /// 备份计数 +1（W-05）。
    func markBackedUp(identifier: String, profileId: String) throws {
        guard let index = grouped[profileId]?.firstIndex(where: { $0.identifier == identifier }) else { return }
        grouped[profileId]?[index].backupCount += 1
        try persist()
    }

    /// 快照待处理标记（W-06）。
    func setSnapshotPending(_ pending: Bool, identifier: String, profileId: String) throws {
        guard let index = grouped[profileId]?.firstIndex(where: { $0.identifier == identifier }) else { return }
        grouped[profileId]?[index].isSnapshotPending = pending
        try persist()
    }

    func remove(identifier: String, profileId: String) throws {
        grouped[profileId]?.removeAll { $0.identifier == identifier }
        try persist()
    }

    private func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        grouped = (try? decoder.decode([String: [WorldInfo]].self, from: data)) ?? [:]
    }

    private func persist() throws {
        let data = try encoder.encode(grouped)
        try AtomicFile.write(data, to: location)
    }
}
