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

    /// 骨架：仅登记元数据。T04 实现解压 .zip 到 saves/<folderName> 并读取 level.dat。
    func importWorld(from source: URL, profileId: String) -> Result<WorldInfo, FclError> {
        let info = WorldInfo(
            identifier: UUID().uuidString,
            worldName: source.deletingPathExtension().lastPathComponent,
            folderName: UUID().uuidString,
            minecraftVersion: "未知",
            lastOpenedAt: Date(),
            byteSize: 0
        )
        var current = grouped[profileId] ?? []
        current.append(info)
        grouped[profileId] = current
        do {
            try persist()
        } catch {
            return .failure(FclError.make("WORLD_SAVE_FAILED", "写入世界索引失败", underlying: error))
        }
        return .success(info)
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
