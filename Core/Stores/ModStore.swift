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
