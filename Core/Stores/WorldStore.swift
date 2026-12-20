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
