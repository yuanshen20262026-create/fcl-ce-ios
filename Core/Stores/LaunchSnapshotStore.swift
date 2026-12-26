import Foundation
import Combine

/// 稳定配置快照保存/回退（L-08）。
final class LaunchSnapshotStore: JSONStore<LaunchSnapshot> {
    init() {
        super.init(location: Paths.snapshotsIndex)
    }

    func list() -> [LaunchSnapshot] { items }

    func list(profileId: String) -> [LaunchSnapshot] {
        items.filter { $0.profileIdentifier == profileId }
            .sorted { $0.capturedAt > $1.capturedAt }
    }

    /// 生成快照（v0.3.1：带上回退所需的启动参数字段，便于崩溃页真正写回配置）。
    func capture(
        profileId: String,
        configuration: Data,
        rendererTag: String,
        note: String = "",
        options: LaunchOptions? = nil
    ) throws -> LaunchSnapshot {
        let resolvedRenderer: String?
        if let options = options {
            resolvedRenderer = options.renderer.rawValue
        } else {
            resolvedRenderer = rendererTag.isEmpty ? nil : rendererTag
        }
        let snapshot = LaunchSnapshot(
            identifier: UUID().uuidString,
            profileIdentifier: profileId,
            capturedAt: Date(),
            configurationBlob: configuration,
            rendererTag: rendererTag,
            note: note,
            renderer: resolvedRenderer,
            heapMinimumMB: options?.heapMinimumMB,
            heapMaximumMB: options?.heapMaximumMB,
            runtimeTag: options?.runtimeTag,
            wantsJit: options?.wantsJit,
            jvmTuningPreset: options?.jvmTuningPreset
        )
        items.append(snapshot)
        // 每个实例最多保留 10 份。
        let sameProfile = items.filter { $0.profileIdentifier == profileId }
        if sameProfile.count > 10 {
            let toRemove = Set(sameProfile.dropFirst(10).map { $0.identifier })
            items.removeAll { toRemove.contains($0.identifier) }
        }
        try persist()
        return snapshot
    }

    func snapshot(id: String) -> LaunchSnapshot? {
        items.first { $0.identifier == id }
    }

    func remove(identifier: String) throws {
        items.removeAll { $0.identifier == identifier }
        try persist()
    }
}
