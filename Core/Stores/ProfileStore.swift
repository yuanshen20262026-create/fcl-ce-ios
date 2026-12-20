import Foundation
import Combine

/// 实例配置的 JSON 持久化仓库。
final class ProfileStore: ObservableObject {
    @Published private(set) var all: [LauncherProfile] = []

    private let location: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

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
    }

    func list() -> [LauncherProfile] { all }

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
    }

    func delete(identifier: String) throws {
        all.removeAll { $0.identifier == identifier }
        try persist()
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
