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

    /// 批量应用模组启停变更。
    /// 骨架：仅更新索引；T04 接入物理文件重命名（.disabled）与依赖求解。
    func apply(profileId: String, changes: [ModInfo]) throws {
        grouped[profileId] = changes
        try persist()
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

    private func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        grouped = (try? decoder.decode([String: [ModInfo]].self, from: data)) ?? [:]
    }

    private func persist() throws {
        let data = try encoder.encode(grouped)
        try AtomicFile.write(data, to: location)
    }
}
