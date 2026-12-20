import Foundation
import Combine

/// 模组方案持久化（M-08）。
final class ModPresetStore: JSONStore<ModPreset> {
    init() {
        super.init(location: Paths.modPresetsIndex)
    }

    func list() -> [ModPreset] { items }

    func list(profileId: String) -> [ModPreset] {
        items.filter { $0.profileIdentifier == profileId }
    }

    func upsert(_ preset: ModPreset) throws {
        if let index = items.firstIndex(where: { $0.identifier == preset.identifier }) {
            items[index] = preset
        } else {
            items.append(preset)
        }
        try persist()
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}
