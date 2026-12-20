import Foundation

/// 世界备份 / 保留 N 份 / 还原 / 崩溃前快照（W-02/W-05/W-06）。
/// 复用已修好的 ArchiveService，不新写解压逻辑。
final class WorldBackupService {
    static let shared = WorldBackupService()

    /// 备份一个世界目录为 zip。
    func backup(worldFolder: URL, profileId: String, keep: Int = 5) -> Result<URL, FclError> {
        let folder = Paths.backupsRoot.appendingPathComponent(profileId, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
            let stamp = ISO8601DateFormatter().string(from: Date())
                .replacingOccurrences(of: ":", with: "-")
            let target = folder.appendingPathComponent("\(worldFolder.lastPathComponent)-\(stamp).zip")
            switch ArchiveService.pack(directory: worldFolder, to: target) {
            case .failure(let error):
                return .failure(error)
            case .success(let url):
                prune(folder: folder, keep: keep)
                return .success(url)
            }
        } catch {
            return .failure(FclError.make("BACKUP_FAILED", "备份目录创建失败", underlying: error))
        }
    }

    /// 列出某实例的备份。
    func listBackups(profileId: String) -> [URL] {
        let folder = Paths.backupsRoot.appendingPathComponent(profileId, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else {
            return []
        }
        return files.filter { $0.pathExtension.lowercased() == "zip" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// 从备份还原到 saves/，不覆盖同名（追加"-还原N"）。
    func restore(backup: URL, profileId: String) -> Result<URL, FclError> {
        let saves = Paths.savesDirectory(profileId: profileId)
        let scratch = Paths.tempRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        switch ArchiveService.unpack(zip: backup, to: scratch) {
        case .failure(let error):
            return .failure(FclError.make("RESTORE_UNPACK_FAILED", "备份解包失败", underlying: error))
        case .success(let files):
            guard let worldFolder = files.first(where: { $0.lastPathComponent == "level.dat" })?.deletingLastPathComponent() else {
                try? FileManager.default.removeItem(at: scratch)
                return .failure(FclError.make("RESTORE_NO_WORLD", "备份内未找到 level.dat"))
            }
            let baseName = worldFolder.lastPathComponent
            var target = saves.appendingPathComponent(baseName, isDirectory: true)
            var suffix = 1
            while FileManager.default.fileExists(atPath: target.path) {
                target = saves.appendingPathComponent("\(baseName)-还原\(suffix)", isDirectory: true)
                suffix += 1
            }
            do {
                try FileManager.default.createDirectory(at: saves, withIntermediateDirectories: true, attributes: nil)
                try AtomicFile.replaceDirectory(at: target, with: worldFolder)
                try? FileManager.default.removeItem(at: scratch)
                return .success(target)
            } catch {
                return .failure(FclError.make("RESTORE_FAILED", "还原落盘失败", underlying: error))
            }
        }
    }

    /// 崩溃前快照打标（W-06）；真正的清标在下次启动成功后由调用方处理。
    func markSnapshotPending(profileId: String, worldId: String, store: WorldStore) {
        try? store.setSnapshotPending(true, identifier: worldId, profileId: profileId)
    }

    /// 保留最近 keep 份，删除更旧的。
    private func prune(folder: URL, keep: Int) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.creationDateKey]
        ) else { return }
        let sorted = files.sorted { lhs, rhs in
            let left = (try? lhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let right = (try? rhs.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return left > right
        }
        for old in sorted.dropFirst(max(0, keep)) {
            try? FileManager.default.removeItem(at: old)
        }
    }
}
