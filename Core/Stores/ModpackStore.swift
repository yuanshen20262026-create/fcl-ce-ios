import Foundation
import Combine

/// 整合包索引与安装状态仓库（P-01~P-05）。
final class ModpackStore: JSONStore<ModpackManifest> {
    init() {
        super.init(location: Paths.modpacksIndex)
    }

    func list() -> [ModpackManifest] { items }

    func upsert(_ pack: ModpackManifest) throws {
        if let index = items.firstIndex(where: { $0.identifier == pack.identifier }) {
            items[index] = pack
        } else {
            items.append(pack)
        }
        try persist()
    }

    /// 指纹反查（P-05）：按 fingerprint 找已安装整合包。
    func findByFingerprint(_ fingerprint: String) -> ModpackManifest? {
        items.first { $0.fingerprint == fingerprint }
    }

    func markInstalled(identifier: String, profileId: String) throws {
        guard let index = items.firstIndex(where: { $0.identifier == identifier }) else { return }
        items[index].installedProfileIdentifier = profileId
        try persist()
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}
