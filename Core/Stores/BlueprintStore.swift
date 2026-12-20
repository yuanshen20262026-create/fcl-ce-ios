import Foundation
import Combine

/// 蓝图索引；字典键为实例 identifier。
final class BlueprintStore: ObservableObject {
    @Published private(set) var grouped: [String: [Blueprint]] = [:]

    private let location: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(location: URL = Paths.blueprintsIndex) {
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

    func list(profileId: String) -> [Blueprint] { grouped[profileId] ?? [] }

    /// 骨架：仅登记元数据。T04 实现校验并解压到 blueprints/ 目录。
    func importBlueprint(from source: URL, profileId: String) -> Result<Blueprint, FclError> {
        let item = Blueprint(
            identifier: UUID().uuidString,
            displayName: source.deletingPathExtension().lastPathComponent,
            minecraftVersion: "未知",
            relativeLocation: source.lastPathComponent,
            importedAt: Date()
        )
        var current = grouped[profileId] ?? []
        current.append(item)
        grouped[profileId] = current
        do {
            try persist()
        } catch {
            return .failure(FclError.make("BLUEPRINT_SAVE_FAILED", "写入蓝图索引失败", underlying: error))
        }
        return .success(item)
    }

    func remove(identifier: String, profileId: String) throws {
        grouped[profileId]?.removeAll { $0.identifier == identifier }
        try persist()
    }

    private func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        grouped = (try? decoder.decode([String: [Blueprint]].self, from: data)) ?? [:]
    }

    private func persist() throws {
        let data = try encoder.encode(grouped)
        try AtomicFile.write(data, to: location)
    }
}
