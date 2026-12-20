import Foundation
import Combine

/// 触控布局仓库：JSON 原子写入 + 分享码。
/// 分享码编码后续由 LayoutShareCodec 统一（Batch D）；此处保留兼容入口。
final class LayoutStore: ObservableObject {
    @Published private(set) var layouts: [TouchLayout] = []

    private let location: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(location: URL = Paths.layoutsIndex) {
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

    func list() -> [TouchLayout] { layouts }

    /// 排序后的布局（T-02）。
    func sortedLayouts() -> [TouchLayout] {
        layouts.sorted { $0.layoutName.localizedStandardCompare($1.layoutName) == .orderedAscending }
    }

    func save(_ layout: TouchLayout) throws {
        if let index = layouts.firstIndex(where: { $0.identifier == layout.identifier }) {
            layouts[index] = layout
        } else {
            layouts.append(layout)
        }
        try persist()
    }

    func duplicate(identifier: String) throws -> TouchLayout? {
        guard let source = layouts.first(where: { $0.identifier == identifier }) else { return nil }
        var copy = source
        copy.identifier = UUID().uuidString
        copy.layoutName = source.layoutName + " 副本"
        try save(copy)
        return copy
    }

    func delete(identifier: String) throws {
        layouts.removeAll { $0.identifier == identifier }
        try persist()
    }

    /// 分享码：布局 JSON 的 Base64 编码（兼容旧入口）。
    func shareCode(for layout: TouchLayout) -> String {
        guard let data = try? encoder.encode(layout) else { return "" }
        return data.base64EncodedString()
    }

    func parse(shareCode: String) throws -> TouchLayout {
        guard let data = Data(base64Encoded: shareCode) else {
            throw FclError.make("LAYOUT_CODE_INVALID", "分享码不是合法的 Base64 数据")
        }
        do {
            return try decoder.decode(TouchLayout.self, from: data)
        } catch {
            throw FclError.make("LAYOUT_CODE_BROKEN", "分享码内容无法解析", underlying: error)
        }
    }

    private func loadSilently() {
        guard let data = AtomicFile.readIfExists(from: location) else { return }
        layouts = (try? decoder.decode([TouchLayout].self, from: data)) ?? []
    }

    private func persist() throws {
        let data = try encoder.encode(layouts)
        try AtomicFile.write(data, to: location)
    }
}
