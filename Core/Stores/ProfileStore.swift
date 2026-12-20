import Foundation
import Combine

/// 实例配置的 JSON 持久化仓库。
final class ProfileStore: ObservableObject {
    @Published private(set) var all: [LauncherProfile] = []

    private let location: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// 会话级列表快照缓存（V-15）：仅内存态，不落盘。
    private var sessionSnapshot: [LauncherProfile] = []

    init(location: URL = Paths.profilesIndex) {
        self.location = location
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.encoder = enc
        self.decoder = dec
        loadSilently()
        refreshSnapshot()
    }

    func list() -> [LauncherProfile] { all }

    /// 收藏置顶 + 标题排序的列表（V-01/V-11）。
    func sortedForDisplay() -> [LauncherProfile] {
        all.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    func save(_ profile: LauncherProfile) throws {
        guard profile.passesBasicValidation() else {
            throw FclError.make("PROFILE_INVALID", "实例字段不完整")
        }
        if let index = all.firstIndex(where: { $0.identifier == profile.identifier }) {
            all[index] = profile
        } else {
            all.append(profile)
        }
        try persist()
        refreshSnapshot()
    }

    func delete(identifier: String) throws {
        all.removeAll { $0.identifier == identifier }
        try persist()
        refreshSnapshot()
    }

    /// 切换收藏置顶。
    func toggleFavorite(identifier: String) throws {
        guard let index = all.firstIndex(where: { $0.identifier == identifier }) else { return }
        all[index].isFavorite.toggle()
        try persist()
        refreshSnapshot()
    }

    /// 标记最近启动时间。
    func markLaunched(identifier: String) throws {
        guard let index = all.firstIndex(where: { $0.identifier == identifier }) else { return }
        all[index].lastLaunchedAt = Date()
        try persist()
    }

    /// 读取会话快照（用于列表加载提速）。
    func cachedSnapshot() -> [LauncherProfile] { sessionSnapshot }

    private func refreshSnapshot() {
        sessionSnapshot = all
    }

    private func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        all = (try? decoder.decode([LauncherProfile].self, from: data)) ?? []
    }

    private func persist() throws {
        let data = try encoder.encode(all)
        try AtomicFile.write(data, to: location)
    }
}
