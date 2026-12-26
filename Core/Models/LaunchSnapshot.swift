import Foundation

/// 稳定配置快照（L-08/M-08 还原点）。
/// v0.3.1：补齐回退所需的可选字段（渲染器 / 内存 / 运行时 / JIT / 调优预设），
/// 并用自定义 `Codable` 做宽容解码（旧 JSON 缺新字段甚至缺旧字段都能解码）。
struct LaunchSnapshot: Codable, Identifiable, Hashable {
    var identifier: String
    var profileIdentifier: String
    var capturedAt: Date = Date()
    var configurationBlob: Data = Data()
    var rendererTag: String = ""
    var note: String = ""

    // v0.3.1 增量字段（全部可选，保证旧快照 JSON 向后兼容）
    var renderer: String? = nil
    var heapMinimumMB: Int? = nil
    var heapMaximumMB: Int? = nil
    var runtimeTag: String? = nil
    var wantsJit: Bool? = nil
    var jvmTuningPreset: String? = nil

    var id: String { identifier }

    enum CodingKeys: String, CodingKey {
        case identifier
        case profileIdentifier
        case capturedAt
        case configurationBlob
        case rendererTag
        case note
        case renderer
        case heapMinimumMB
        case heapMaximumMB
        case runtimeTag
        case wantsJit
        case jvmTuningPreset
    }

    init(
        identifier: String,
        profileIdentifier: String,
        capturedAt: Date = Date(),
        configurationBlob: Data = Data(),
        rendererTag: String = "",
        note: String = "",
        renderer: String? = nil,
        heapMinimumMB: Int? = nil,
        heapMaximumMB: Int? = nil,
        runtimeTag: String? = nil,
        wantsJit: Bool? = nil,
        jvmTuningPreset: String? = nil
    ) {
        self.identifier = identifier
        self.profileIdentifier = profileIdentifier
        self.capturedAt = capturedAt
        self.configurationBlob = configurationBlob
        self.rendererTag = rendererTag
        self.note = note
        self.renderer = renderer
        self.heapMinimumMB = heapMinimumMB
        self.heapMaximumMB = heapMaximumMB
        self.runtimeTag = runtimeTag
        self.wantsJit = wantsJit
        self.jvmTuningPreset = jvmTuningPreset
    }

    /// 宽容解码：所有字段缺省均有兜底，旧版本快照 JSON 不会整条解码失败。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        identifier = try container.decodeIfPresent(String.self, forKey: .identifier) ?? UUID().uuidString
        profileIdentifier = try container.decodeIfPresent(String.self, forKey: .profileIdentifier) ?? ""
        capturedAt = try container.decodeIfPresent(Date.self, forKey: .capturedAt) ?? Date()
        configurationBlob = try container.decodeIfPresent(Data.self, forKey: .configurationBlob) ?? Data()
        rendererTag = try container.decodeIfPresent(String.self, forKey: .rendererTag) ?? ""
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        renderer = try container.decodeIfPresent(String.self, forKey: .renderer)
        heapMinimumMB = try container.decodeIfPresent(Int.self, forKey: .heapMinimumMB)
        heapMaximumMB = try container.decodeIfPresent(Int.self, forKey: .heapMaximumMB)
        runtimeTag = try container.decodeIfPresent(String.self, forKey: .runtimeTag)
        wantsJit = try container.decodeIfPresent(Bool.self, forKey: .wantsJit)
        jvmTuningPreset = try container.decodeIfPresent(String.self, forKey: .jvmTuningPreset)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(identifier, forKey: .identifier)
        try container.encode(profileIdentifier, forKey: .profileIdentifier)
        try container.encode(capturedAt, forKey: .capturedAt)
        try container.encode(configurationBlob, forKey: .configurationBlob)
        try container.encode(rendererTag, forKey: .rendererTag)
        try container.encode(note, forKey: .note)
        try container.encodeIfPresent(renderer, forKey: .renderer)
        try container.encodeIfPresent(heapMinimumMB, forKey: .heapMinimumMB)
        try container.encodeIfPresent(heapMaximumMB, forKey: .heapMaximumMB)
        try container.encodeIfPresent(runtimeTag, forKey: .runtimeTag)
        try container.encodeIfPresent(wantsJit, forKey: .wantsJit)
        try container.encodeIfPresent(jvmTuningPreset, forKey: .jvmTuningPreset)
    }
}
