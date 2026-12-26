import Foundation

/// 稳定配置回退（L-08，v0.3.1）：纯函数把快照字段合并回当前 `LaunchOptions`。
/// 设计要点：
/// - 优先写回快照里显式记录的字段（渲染器 / 内存 / 运行时 / JIT / 调优预设）；
/// - 兼容旧快照：显式字段全缺时，尝试把 `configurationBlob` 当完整 `AppConfiguration` 解码；
/// - 一律不静默：没有可回退内容时返回明确 `FclError`，由调用方展示中文原因。
enum SnapshotRollback {
    /// 回退结果：合并后的启动参数 + 实际写回的字段说明（供 UI 反馈与日志）。
    struct Applied: Equatable {
        var options: LaunchOptions
        var fieldLabels: [String]
    }

    /// 最小/最大堆允许范围（与设置页 Stepper 的量级保持宽容夹紧，避免坏数据把配置写死）。
    static let heapRange: ClosedRange<Int> = 256...65536

    /// 把快照内容应用到当前启动参数上（纯函数，确定性）。
    static func apply(snapshot: LaunchSnapshot, to current: LaunchOptions) -> Result<Applied, FclError> {
        var next = current
        var labels: [String] = []
        var invalidNotes: [String] = []

        // 1) 旧快照兼容：configurationBlob 能解出完整配置时，先用其 launchOptions 作为底。
        if !snapshot.configurationBlob.isEmpty,
           let decoded = decodeConfiguration(snapshot.configurationBlob) {
            next = decoded.launchOptions
            labels.append("完整配置快照")
        }

        // 2) 显式字段覆盖（v0.3.1 起写入）。
        if let rendererRaw = snapshot.renderer, !rendererRaw.isEmpty {
            if let renderer = LaunchOptions.RendererChoice(rawValue: rendererRaw) {
                next.renderer = renderer
                labels.append("渲染器=\(renderer.rawValue)")
            } else {
                invalidNotes.append("渲染器值无效（\(rendererRaw)）")
            }
        }
        if let minHeap = snapshot.heapMinimumMB {
            next.heapMinimumMB = clampHeap(minHeap)
            labels.append("起始堆=\(next.heapMinimumMB)MB")
        }
        if let maxHeap = snapshot.heapMaximumMB {
            next.heapMaximumMB = clampHeap(maxHeap)
            labels.append("最大堆=\(next.heapMaximumMB)MB")
        }
        if let tag = snapshot.runtimeTag, !tag.isEmpty {
            next.runtimeTag = tag
            labels.append("运行时=\(tag)")
        }
        if let jit = snapshot.wantsJit {
            next.wantsJit = jit
            labels.append("JIT=\(jit ? "开启" : "关闭")")
        }
        if let preset = snapshot.jvmTuningPreset, !preset.isEmpty {
            next.jvmTuningPreset = preset
            labels.append("调优预设=\(preset)")
        }

        // 3) 内存上下限自洽校正：最大堆不得小于起始堆。
        if next.heapMaximumMB < next.heapMinimumMB {
            next.heapMaximumMB = next.heapMinimumMB
            labels.append("最大堆校正=\(next.heapMaximumMB)MB")
        }

        guard !labels.isEmpty else {
            let reason: String
            if !invalidNotes.isEmpty {
                reason = "快照内容无效：\(invalidNotes.joined(separator: "；"))"
            } else {
                reason = "该快照未记录可回退的配置字段（可能来自旧版本），无法回退"
            }
            return .failure(FclError.make("SNAPSHOT_EMPTY", reason))
        }
        return .success(Applied(options: next, fieldLabels: labels))
    }

    /// 堆内存夹紧到合法范围。
    static func clampHeap(_ value: Int) -> Int {
        min(heapRange.upperBound, max(heapRange.lowerBound, value))
    }

    /// 解码快照里的完整配置副本（与 `ConfigStore` 相同的 ISO8601 日期策略）。
    private static func decodeConfiguration(_ data: Data) -> AppConfiguration? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(AppConfiguration.self, from: data)
    }
}
