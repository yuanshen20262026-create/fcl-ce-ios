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

    /// 导入蓝图：识别后缀；zip 则解包并移除容器（B-02/B-03/B-04）。
    func importBlueprint(from source: URL, profileId: String) -> Result<Blueprint, FclError> {
        let ext = source.pathExtension.lowercased()
        let format = Blueprint.format(from: ext)
        let targetFolder = Paths.blueprintsRoot

        do {
            try FileManager.default.createDirectory(at: targetFolder, withIntermediateDirectories: true, attributes: nil)
            let destinationName: String
            if ext == "zip" {
                let scratch = Paths.tempRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
                switch ArchiveService.unpack(zip: source, to: scratch) {
                case .failure(let error):
                    return .failure(FclError.make("BLUEPRINT_UNPACK_FAILED", "蓝图压缩包解包失败", underlying: error))
                case .success(let files):
                    let projection = files.first(where: {
                        let e = $0.pathExtension.lowercased()
                        return e == "litematic" || e == "schematic" || e == "schem" || e == "nbt"
                    })
                    guard let projection else {
                        try? FileManager.default.removeItem(at: scratch)
                        return .failure(FclError.make("BLUEPRINT_NO_PROJECTION", "压缩包内未找到有效投影文件"))
                    }
                    destinationName = projection.lastPathComponent
                    let target = targetFolder.appendingPathComponent(destinationName)
                    try AtomicFile.write(try Data(contentsOf: projection), to: target)
                    try? FileManager.default.removeItem(at: scratch)
                }
            } else {
                destinationName = source.lastPathComponent
                try AtomicFile.write(try Data(contentsOf: source), to: targetFolder.appendingPathComponent(destinationName))
            }

            let item = Blueprint(
                identifier: UUID().uuidString,
                displayName: source.deletingPathExtension().lastPathComponent,
                minecraftVersion: "未知",
                relativeLocation: destinationName,
                importedAt: Date(),
                formatTag: ext == "zip" ? "zip" : (format == "unknown" ? ext : format)
            )
            var current = grouped[profileId] ?? []
            current.append(item)
            grouped[profileId] = current
            try persist()
            return .success(item)
        } catch {
            return .failure(FclError.make("BLUEPRINT_SAVE_FAILED", "写入蓝图索引失败", underlying: error))
        }
    }

    func toggleFavorite(identifier: String, profileId: String) throws {
        guard let index = grouped[profileId]?.firstIndex(where: { $0.identifier == identifier }) else { return }
        grouped[profileId]?[index].isFavorite.toggle()
        try persist()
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
